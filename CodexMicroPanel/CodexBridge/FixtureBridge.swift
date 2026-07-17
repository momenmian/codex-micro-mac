import Foundation

/// Scripted CodexBridging for tests and demo runs: replays domain events with
/// controllable timing and records control calls for assertions.
/// Never auto-responds to approvals (contract rule).
actor FixtureBridge: CodexBridging {
    struct Step: Sendable {
        let delay: Duration
        let event: Event

        init(after delay: Duration = .zero, _ event: Event) {
            self.delay = delay
            self.event = event
        }
    }

    enum Event: Sendable {
        case connection(CodexConnection)
        case thread(ThreadEvent)
    }

    /// Control calls recorded for test assertions.
    enum Call: Sendable, Equatable {
        case listThreads
        case startTask(prompt: String, reasoningEffort: String?)
        case sendInstruction(threadID: String, instruction: String)
        case stop(threadID: String)
        case respond(threadID: String, decision: ApprovalDecision)
    }

    nonisolated let connectionStates: AsyncStream<CodexConnection>
    nonisolated let threadEvents: AsyncStream<ThreadEvent>

    private let connectionContinuation: AsyncStream<CodexConnection>.Continuation
    private let threadContinuation: AsyncStream<ThreadEvent>.Continuation
    private let script: [Step]
    private var knownThreadIDs: Set<String> = []
    private(set) var calls: [Call] = []
    private var started = false

    init(script: [Step] = []) {
        self.script = script
        (connectionStates, connectionContinuation) = AsyncStream.makeStream()
        (threadEvents, threadContinuation) = AsyncStream.makeStream()
    }

    func start() async {
        guard !started else { return }
        started = true
        for step in script {
            if step.delay > .zero {
                try? await Task.sleep(for: step.delay)
            }
            emit(step.event)
        }
    }

    /// Push an event outside the initial script (for interactive tests).
    func emit(_ event: Event) {
        switch event {
        case .connection(let state):
            connectionContinuation.yield(state)
        case .thread(let threadEvent):
            track(threadEvent)
            threadContinuation.yield(threadEvent)
        }
    }

    private func track(_ event: ThreadEvent) {
        switch event {
        case .snapshot(let threads): knownThreadIDs = Set(threads.map(\.id))
        case .upsert(let thread): knownThreadIDs.insert(thread.id)
        case .removed(let id): knownThreadIDs.remove(id)
        }
    }

    func listThreads() async throws -> [AgentThread] {
        calls.append(.listThreads)
        return []
    }

    func startTask(prompt: String, reasoningEffort: String?, cwd: String?) async throws -> String {
        calls.append(.startTask(prompt: prompt, reasoningEffort: reasoningEffort))
        let id = "fixture-\(knownThreadIDs.count + 1)"
        knownThreadIDs.insert(id)
        return id
    }

    func sendInstruction(threadID: String, instruction: String) async throws {
        guard knownThreadIDs.contains(threadID) else { throw BridgeError.undeliverable }
        calls.append(.sendInstruction(threadID: threadID, instruction: instruction))
    }

    func stop(threadID: String) async throws {
        guard knownThreadIDs.contains(threadID) else { throw BridgeError.undeliverable }
        calls.append(.stop(threadID: threadID))
    }

    func respond(approval: PendingApproval, decision: ApprovalDecision) async throws {
        guard knownThreadIDs.contains(approval.threadID) else { throw BridgeError.undeliverable }
        calls.append(.respond(threadID: approval.threadID, decision: decision))
    }

    func availableReasoningLevels() async throws -> [String] {
        ["low", "medium", "high"]
    }
}
