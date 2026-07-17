import Foundation
import Observation

/// Root observable state consumed by every UI surface.
@MainActor
@Observable
final class AppState {
    private(set) var connection: CodexConnection = .disconnected
    private(set) var threadsByID: [String: AgentThread] = [:]

    /// Tile the user last selected; approve/reject/stop target it first.
    var focusedThreadID: String?
    var panelMode: PanelMode = .expanded

    /// Transient user-facing feedback (≤100 ms response rule, Constitution III).
    private(set) var actionFeedback: String?

    private var bindTask: Task<Void, Never>?
    private var connectionTask: Task<Void, Never>?
    private var feedbackTask: Task<Void, Never>?

    /// Tiles ordered per data-model.md: waiting > error > running > complete > stale,
    /// then most recent state change first. Governs the compact strip and menu bar.
    var orderedThreads: [AgentThread] {
        threadsByID.values.sorted {
            if $0.state.tileRank != $1.state.tileRank { return $0.state.tileRank < $1.state.tileRank }
            return $0.lastStateChange > $1.lastStateChange
        }
    }

    /// Stable Agent Key slots (device grid): a thread keeps its key position for its
    /// lifetime, like the hardware — no reshuffling as states change.
    private(set) var slotOrder: [AgentThread.ID] = []

    var slottedThreads: [AgentThread] {
        slotOrder.compactMap { threadsByID[$0] }
    }

    /// Joystick: cycle the focused thread through the slotted order.
    func focusNext() { cycleFocus(by: 1) }
    func focusPrevious() { cycleFocus(by: -1) }

    private func cycleFocus(by delta: Int) {
        let slotted = slottedThreads
        guard !slotted.isEmpty else { return }
        guard let focusedThreadID, let index = slotted.firstIndex(where: { $0.id == focusedThreadID }) else {
            self.focusedThreadID = delta > 0 ? slotted.first?.id : slotted.last?.id
            return
        }
        let next = (index + delta + slotted.count) % slotted.count
        self.focusedThreadID = slotted[next].id
    }

    /// New threads take the next free key in arrival order; keys never reshuffle.
    private func reconcileSlots(arrivals: [AgentThread.ID]) {
        slotOrder.removeAll { threadsByID[$0] == nil }
        let known = Set(slotOrder)
        for id in arrivals where !known.contains(id) && threadsByID[id] != nil {
            slotOrder.append(id)
        }
    }

    var aggregate: AggregateSeverity {
        AggregateSeverity.derive(connection: connection, threads: Array(threadsByID.values))
    }

    /// Focused-thread targeting: an explicit target wins; else the focused tile if it
    /// has a pending approval; else the single waiting thread; else nil (SC-007: never
    /// deliver to an ambiguous target).
    func approvalTarget(explicit: AgentThread.ID?) -> AgentThread? {
        if let explicit { return threadsByID[explicit] }
        if let focusedThreadID, let focused = threadsByID[focusedThreadID], focused.pendingApproval != nil {
            return focused
        }
        let waiting = threadsByID.values.filter { $0.pendingApproval != nil }
        return waiting.count == 1 ? waiting.first : nil
    }

    /// Generic target resolution for stop/focus: explicit, else focused tile.
    func target(explicit: AgentThread.ID?) -> AgentThread? {
        if let explicit { return threadsByID[explicit] }
        return focusedThreadID.flatMap { threadsByID[$0] }
    }

    func bind(to bridge: any CodexBridging) {
        bindTask?.cancel()
        connectionTask?.cancel()
        connectionTask = Task { [weak self] in
            for await state in bridge.connectionStates {
                self?.connection = state
            }
        }
        bindTask = Task { [weak self] in
            for await event in bridge.threadEvents {
                self?.apply(event)
            }
        }
    }

    #if DEBUG
    /// Snapshot/preview only: force a connection state without a bridge.
    func applyPreview(connection: CodexConnection) {
        self.connection = connection
    }
    #endif

    func flashFeedback(_ message: String) {
        actionFeedback = message
        feedbackTask?.cancel()
        feedbackTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.actionFeedback = nil
        }
    }

    func apply(_ event: ThreadEvent) {
        switch event {
        case .snapshot(let threads):
            threadsByID = Dictionary(uniqueKeysWithValues: threads.map { ($0.id, $0) })
            if let focusedThreadID, threadsByID[focusedThreadID] == nil {
                self.focusedThreadID = nil
            }
        case .upsert(let thread):
            threadsByID[thread.id] = thread
        case .removed(let id):
            threadsByID.removeValue(forKey: id)
            if focusedThreadID == id { focusedThreadID = nil }
        }
        switch event {
        case .snapshot(let threads):
            reconcileSlots(arrivals: threads.map(\.id))
        case .upsert(let thread):
            reconcileSlots(arrivals: [thread.id])
        case .removed:
            reconcileSlots(arrivals: [])
        }
    }
}
