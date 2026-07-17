import Foundation

/// Every user-triggerable command. Static registry; only mappings persist.
enum ControlAction: Hashable, Sendable {
    case approve
    case reject
    case newTask
    case stopThread
    case focusThread
    case togglePanel
    case toggleMode
    case workflow(presetID: UUID)

    /// Actions that need a resolvable target thread to do anything.
    var requiresTarget: Bool {
        switch self {
        case .approve, .reject, .stopThread, .focusThread: true
        case .newTask, .togglePanel, .toggleMode, .workflow: false
        }
    }
}

/// Outcome reported back for immediate (≤100 ms) UI feedback.
enum ActionOutcome: Sendable, Equatable {
    case performed
    /// Precondition unmet — e.g. "nothing to approve". Never sends a spurious RPC.
    case nothingToDo(String)
    case failed(String)
}

/// Single funnel for every user command (pointer, shortcut, menu).
/// Both input paths call the same dispatcher, guaranteeing keyboard parity
/// (Constitution III).
@MainActor
protocol ActionDispatching {
    @discardableResult
    func perform(_ action: ControlAction, target: AgentThread.ID?) async -> ActionOutcome
}
