import Foundation

/// Maps server pushes to canonical thread states and emits ThreadEvents.
/// Rules (data-model.md): a stale tile never shows its last known state; unknown
/// wire statuses are ignored rather than guessed; final state always wins.
actor ThreadStateMachine {
    /// Running threads with no events for this long become .stale (data-model.md).
    static let defaultStaleThreshold: TimeInterval = 10

    nonisolated let events: AsyncStream<ThreadEvent>

    private let continuation: AsyncStream<ThreadEvent>.Continuation
    private let staleThreshold: TimeInterval
    private var threads: [String: AgentThread] = [:]
    private var panelOriginIDs: Set<String> = []

    init(staleThreshold: TimeInterval = ThreadStateMachine.defaultStaleThreshold) {
        self.staleThreshold = staleThreshold
        (events, continuation) = AsyncStream.makeStream()
    }

    var hasRunningThreads: Bool {
        threads.values.contains { $0.state == .running }
    }

    func thread(id: String) -> AgentThread? {
        threads[id]
    }

    /// Full re-baseline after connect/reconcile; consumers drop cached state.
    func baseline(_ list: [AgentThread], now: Date = Date()) {
        var rebased: [String: AgentThread] = [:]
        for var thread in list {
            if panelOriginIDs.contains(thread.id) { thread.origin = .panel }
            // Keep richer local knowledge (pending approvals) across reconciles.
            if let existing = threads[thread.id], existing.pendingApproval != nil {
                thread.pendingApproval = existing.pendingApproval
                thread.state = existing.state
                thread.lastStateChange = existing.lastStateChange
            }
            rebased[thread.id] = thread
        }
        threads = rebased
        continuation.yield(.snapshot(Array(rebased.values)))
    }

    /// Threads started from the panel keep .panel origin across reconciles.
    func notePanelThread(_ id: String) {
        panelOriginIDs.insert(id)
        if var thread = threads[id] {
            thread.origin = .panel
            threads[id] = thread
            continuation.yield(.upsert(thread))
        }
    }

    func apply(_ push: ServerPush, now: Date = Date()) {
        switch push {
        case .notification(let method, let params):
            applyNotification(method: method, params: params, now: now)
        case .request(let id, let method, let params):
            if let approval = WireParsing.parseApproval(id: id, method: method, params: params) {
                setApproval(approval, now: now)
            }
        case .closed:
            markAllStale(now: now)
        }
    }

    private func applyNotification(method: String, params: JSONValue?, now: Date) {
        switch method {
        case "thread/started":
            if let parsed = WireParsing.parseThread(params?["thread"] ?? params ?? .null, now: now) {
                upsert(parsed, now: now)
            }
        case "turn/started":
            if let id = WireParsing.threadID(in: params) {
                setState(id, .running, now: now)
            }
        case "turn/completed":
            guard let id = WireParsing.threadID(in: params) else { return }
            let status = params?["status"]?.stringValue ?? params?["turn"]?["status"]?.stringValue
            let errorMessage =
                params?["error"]?["message"]?.stringValue
                ?? params?["turn"]?["error"]?["message"]?.stringValue
            if let errorMessage {
                setState(id, .error(message: errorMessage), now: now)
            } else if let status, let mapped = WireParsing.parseStatus(status) {
                setState(id, mapped, now: now)
            } else {
                setState(id, .complete, now: now)
            }
        case "thread/status/changed":
            // Live protocol carries status as {"type": ...}; older shapes as a string.
            guard let id = WireParsing.threadID(in: params),
                let status = params?["status"]?.stringValue ?? params?["status"]?["type"]?.stringValue,
                let mapped = WireParsing.parseStatus(status)
            else { return }
            setState(id, mapped, now: now)
        case "item/agentMessage/delta", "item/started", "item/completed":
            // Activity signal: keeps a running thread's freshness for stale detection.
            if let id = WireParsing.threadID(in: params), var thread = threads[id] {
                thread.lastStateChange = now
                threads[id] = thread
            }
        default:
            break  // Forward compatibility: ignore unknown notifications.
        }
    }

    private func setApproval(_ approval: PendingApproval, now: Date) {
        var thread = threads[approval.threadID] ?? skeleton(id: approval.threadID, now: now)
        thread.pendingApproval = approval
        thread.state = .waiting(.approval(approval.kind))
        thread.lastStateChange = now
        threads[thread.id] = thread
        continuation.yield(.upsert(thread))
    }

    /// The user answered (or the turn moved on): drop the approval optimistically;
    /// subsequent server events correct the state if needed.
    func clearApproval(threadID: String, now: Date = Date()) {
        guard var thread = threads[threadID] else { return }
        thread.pendingApproval = nil
        thread.state = .running
        thread.lastStateChange = now
        threads[threadID] = thread
        continuation.yield(.upsert(thread))
    }

    /// Connection gap: every thread's real state is unknown (FR-015).
    func markAllStale(now: Date = Date()) {
        for (id, var thread) in threads where thread.state != .stale {
            thread.state = .stale
            thread.lastStateChange = now
            threads[id] = thread
            continuation.yield(.upsert(thread))
        }
    }

    /// Event-gap detection; called by the orchestrator's ticker while threads run.
    /// Returns true while running threads remain (ticker keep-alive).
    @discardableResult
    func checkStaleness(now: Date = Date()) -> Bool {
        for (id, var thread) in threads where thread.state == .running {
            if now.timeIntervalSince(thread.lastStateChange) > staleThreshold {
                thread.state = .stale
                thread.lastStateChange = now
                threads[id] = thread
                continuation.yield(.upsert(thread))
            }
        }
        return hasRunningThreads
    }

    private func setState(_ id: String, _ state: ThreadState, now: Date) {
        var thread = threads[id] ?? skeleton(id: id, now: now)
        guard thread.state != state else {
            thread.lastStateChange = now
            threads[id] = thread
            return
        }
        thread.state = state
        thread.lastStateChange = now
        if case .waiting = state {
        } else {
            thread.pendingApproval = nil
        }
        threads[id] = thread
        continuation.yield(.upsert(thread))
    }

    private func upsert(_ parsed: AgentThread, now: Date) {
        var thread = parsed
        if panelOriginIDs.contains(thread.id) { thread.origin = .panel }
        if let existing = threads[thread.id] {
            thread.pendingApproval = existing.pendingApproval
            if thread.state != existing.state { thread.lastStateChange = now }
        }
        threads[thread.id] = thread
        continuation.yield(.upsert(thread))
    }

    private func skeleton(id: String, now: Date) -> AgentThread {
        AgentThread(
            id: id,
            displayName: String(id.prefix(8)),
            cwd: nil,
            state: .stale,
            lastStateChange: now,
            pendingApproval: nil,
            origin: panelOriginIDs.contains(id) ? .panel : .external
        )
    }
}
