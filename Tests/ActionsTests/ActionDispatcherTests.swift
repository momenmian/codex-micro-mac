import Foundation
import Testing

@testable import CodexMicroPanel

/// Dispatcher rules (T027): precondition no-ops with feedback, unambiguous targeting,
/// no auto-approve, workflow fallbacks.
@Suite("ActionDispatcher")
@MainActor
struct ActionDispatcherTests {
    private func makeWorld(
        threads: [AgentThread] = [],
        presets: [WorkflowPreset] = []
    ) async -> (AppState, FixtureBridge, ActionDispatcher) {
        let appState = AppState()
        let bridge = FixtureBridge()
        await bridge.emit(.thread(.snapshot(threads)))
        appState.apply(.snapshot(threads))
        let dispatcher = ActionDispatcher(
            appState: appState,
            bridge: bridge,
            reasoningLevel: { "high" },
            presetLookup: { id in presets.first { $0.id == id } }
        )
        return (appState, bridge, dispatcher)
    }

    private func thread(_ id: String, _ state: ThreadState, approval: Bool = false) -> AgentThread {
        var result = AgentThread(
            id: id, displayName: id, cwd: nil, state: state,
            lastStateChange: Date(), pendingApproval: nil, origin: .external)
        if approval {
            result.pendingApproval = PendingApproval(
                requestID: .number(7), kind: .execCommand, summary: "Run: x", threadID: id
            )
        }
        return result
    }

    @Test("Approve with nothing pending: no-op feedback, no RPC sent")
    func approveNothing() async {
        let (appState, bridge, dispatcher) = await makeWorld(threads: [thread("r", .running)])
        let outcome = await dispatcher.perform(.approve, target: nil)
        #expect(outcome == .nothingToDo("Nothing to approve"))
        #expect(appState.actionFeedback == "Nothing to approve")
        #expect(await bridge.calls.isEmpty)
    }

    @Test("Approve with a single waiting thread auto-targets it")
    func approveSingle() async {
        let (_, bridge, dispatcher) = await makeWorld(threads: [
            thread("w", .waiting(.approval(.execCommand)), approval: true),
            thread("r", .running),
        ])
        let outcome = await dispatcher.perform(.approve, target: nil)
        #expect(outcome == .performed)
        #expect(await bridge.calls == [.respond(threadID: "w", decision: .approve)])
    }

    @Test("Two waiting threads without focus: ambiguous, nothing sent (SC-007)")
    func approveAmbiguous() async {
        let (appState, bridge, dispatcher) = await makeWorld(threads: [
            thread("w1", .waiting(.approval(.execCommand)), approval: true),
            thread("w2", .waiting(.approval(.applyPatch)), approval: true),
        ])
        let outcome = await dispatcher.perform(.approve, target: nil)
        #expect(outcome == .nothingToDo("Several threads are waiting — click one first"))
        #expect(await bridge.calls.isEmpty)

        // Focusing one disambiguates.
        appState.focusedThreadID = "w2"
        let focused = await dispatcher.perform(.reject, target: nil)
        #expect(focused == .performed)
        #expect(await bridge.calls == [.respond(threadID: "w2", decision: .reject)])
    }

    @Test("Stop requires a running target")
    func stop() async {
        let (appState, bridge, dispatcher) = await makeWorld(threads: [
            thread("done", .complete),
            thread("run", .running),
        ])
        #expect(await dispatcher.perform(.stopThread, target: nil) == .nothingToDo("Select a thread to stop"))
        appState.focusedThreadID = "done"
        #expect(await dispatcher.perform(.stopThread, target: nil) == .nothingToDo("done isn't running"))
        appState.focusedThreadID = "run"
        #expect(await dispatcher.perform(.stopThread, target: nil) == .performed)
        #expect(await bridge.calls == [.stop(threadID: "run")])
    }

    @Test("Workflow preset: focused thread gets the instruction, else a new task starts")
    func workflow() async {
        let preset = WorkflowPreset(id: UUID(), name: "Debug", instruction: "Debug the failing test", builtIn: true)
        let (appState, bridge, dispatcher) = await makeWorld(
            threads: [thread("run", .running)],
            presets: [preset]
        )
        appState.focusedThreadID = "run"
        #expect(await dispatcher.perform(.workflow(presetID: preset.id), target: nil) == .performed)
        #expect(await bridge.calls == [.sendInstruction(threadID: "run", instruction: "Debug the failing test")])

        appState.focusedThreadID = nil
        #expect(await dispatcher.perform(.workflow(presetID: preset.id), target: nil) == .performed)
        #expect(await bridge.calls.last == .startTask(prompt: "Debug the failing test", reasoningEffort: "high"))
    }

    @Test("New task submission trims input and passes the reasoning level")
    func newTask() async {
        let (_, bridge, dispatcher) = await makeWorld()
        #expect(await dispatcher.submitNewTask(prompt: "   ") == .nothingToDo("Type a task first"))
        #expect(await dispatcher.submitNewTask(prompt: "  build the feature ") == .performed)
        #expect(await bridge.calls == [.startTask(prompt: "build the feature", reasoningEffort: "high")])
    }
}
