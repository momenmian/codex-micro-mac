import Foundation

/// The single funnel for every user command — pointer, shortcut, and menu all land
/// here, guaranteeing keyboard parity (Constitution III) and SC-007's "never deliver
/// to the wrong thread" targeting rules.
@MainActor
final class ActionDispatcher: ActionDispatching {
    private let appState: AppState
    private let bridge: any CodexBridging
    private let reasoningLevel: () -> String?
    private let presetLookup: (UUID) -> WorkflowPreset?

    /// UI hooks (panel visibility, new-task input, focus-in-Codex).
    var onTogglePanel: () -> Void = {}
    var onRequestNewTask: () -> Void = {}
    var onFocusThread: (AgentThread) -> Void = { _ in }

    init(
        appState: AppState,
        bridge: any CodexBridging,
        reasoningLevel: @escaping () -> String? = { nil },
        presetLookup: @escaping (UUID) -> WorkflowPreset? = { _ in nil }
    ) {
        self.appState = appState
        self.bridge = bridge
        self.reasoningLevel = reasoningLevel
        self.presetLookup = presetLookup
    }

    @discardableResult
    func perform(_ action: ControlAction, target: AgentThread.ID?) async -> ActionOutcome {
        let outcome = await execute(action, target: target)
        if case .nothingToDo(let message) = outcome {
            appState.flashFeedback(message)
        } else if case .failed(let message) = outcome {
            appState.flashFeedback(message)
        }
        return outcome
    }

    private func execute(_ action: ControlAction, target: AgentThread.ID?) async -> ActionOutcome {
        switch action {
        case .togglePanel:
            onTogglePanel()
            return .performed

        case .toggleMode:
            appState.panelMode = appState.panelMode == .compact ? .expanded : .compact
            return .performed

        case .newTask:
            onRequestNewTask()
            return .performed

        case .approve:
            return await respondToApproval(.approve, target: target)

        case .reject:
            return await respondToApproval(.reject, target: target)

        case .stopThread:
            guard let thread = appState.target(explicit: target) else {
                return .nothingToDo("Select a thread to stop")
            }
            guard thread.state == .running || thread.pendingApproval != nil else {
                return .nothingToDo("\(thread.displayName) isn't running")
            }
            do {
                try await bridge.stop(threadID: thread.id)
                return .performed
            } catch {
                return .failed("Couldn't stop \(thread.displayName)")
            }

        case .focusThread:
            guard let thread = appState.target(explicit: target) else {
                return .nothingToDo("Select a thread first")
            }
            onFocusThread(thread)
            return .performed

        case .workflow(let presetID):
            guard let preset = presetLookup(presetID) else {
                return .failed("Workflow preset not found")
            }
            do {
                if let focused = appState.target(explicit: target) {
                    try await bridge.sendInstruction(threadID: focused.id, instruction: preset.instruction)
                } else {
                    // No focused thread: a preset starts a new thread (spec FR-008 resolution).
                    _ = try await bridge.startTask(
                        prompt: preset.instruction,
                        reasoningEffort: reasoningLevel(),
                        cwd: nil
                    )
                }
                return .performed
            } catch BridgeError.undeliverable {
                return .failed("That thread is gone — refreshing")
            } catch {
                return .failed("Couldn't run \(preset.name)")
            }
        }
    }

    /// Starts a new agent task from the panel's prompt input.
    func submitNewTask(prompt: String) async -> ActionOutcome {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .nothingToDo("Type a task first") }
        do {
            _ = try await bridge.startTask(prompt: trimmed, reasoningEffort: reasoningLevel(), cwd: nil)
            return .performed
        } catch {
            appState.flashFeedback("Couldn't start the task")
            return .failed("Couldn't start the task")
        }
    }

    private func respondToApproval(_ decision: ApprovalDecision, target: AgentThread.ID?) async -> ActionOutcome {
        guard let thread = appState.approvalTarget(explicit: target),
            let approval = thread.pendingApproval
        else {
            let waitingCount = appState.orderedThreads.filter { $0.pendingApproval != nil }.count
            return waitingCount > 1
                ? .nothingToDo("Several threads are waiting — click one first")
                : .nothingToDo("Nothing to approve")
        }
        do {
            try await bridge.respond(approval: approval, decision: decision)
            return .performed
        } catch BridgeError.undeliverable {
            return .failed("That request is gone — refreshing")
        } catch {
            return .failed("Couldn't deliver the decision")
        }
    }
}
