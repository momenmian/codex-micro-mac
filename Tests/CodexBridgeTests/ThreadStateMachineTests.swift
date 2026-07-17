import Foundation
import Testing

@testable import CodexMicroPanel

/// Canonical state machine rules (T014): fixture-shaped pushes in, correct
/// ThreadStates out; stale rules; final-state-wins; re-baseline behavior.
@Suite("ThreadStateMachine")
struct ThreadStateMachineTests {
    private func makeMachine() -> ThreadStateMachine {
        ThreadStateMachine(staleThreshold: 10)
    }

    @Test("Happy run: started → running → complete")
    func happyRun() async throws {
        let machine = makeMachine()
        await machine.apply(.notification(method: "turn/started", params: ["threadId": "th_1"]))
        #expect(await machine.thread(id: "th_1")?.state == .running)
        await machine.apply(
            .notification(
                method: "turn/completed",
                params: ["threadId": "th_1", "status": "completed"]
            ))
        #expect(await machine.thread(id: "th_1")?.state == .complete)
    }

    @Test("Error turn carries the server's message")
    func errorTurn() async throws {
        let machine = makeMachine()
        await machine.apply(.notification(method: "turn/started", params: ["threadId": "th_3"]))
        await machine.apply(
            .notification(
                method: "turn/completed",
                params: ["threadId": "th_3", "status": "failed", "error": ["message": "Model stream aborted"]]
            ))
        #expect(await machine.thread(id: "th_3")?.state == .error(message: "Model stream aborted"))
    }

    @Test("Disconnect mid-turn: threads go stale, never keep last color")
    func disconnectMidTurn() async throws {
        let machine = makeMachine()
        await machine.apply(.notification(method: "turn/started", params: ["threadId": "th_4"]))
        await machine.apply(.closed)
        #expect(await machine.thread(id: "th_4")?.state == .stale)
    }

    @Test("Event gap beyond threshold marks running threads stale")
    func eventGapStaleness() async throws {
        let machine = makeMachine()
        let start = Date(timeIntervalSince1970: 1_000)
        await machine.apply(.notification(method: "turn/started", params: ["threadId": "th_9"]), now: start)
        // 5 s later: still fresh.
        await machine.checkStaleness(now: start.addingTimeInterval(5))
        #expect(await machine.thread(id: "th_9")?.state == .running)
        // 11 s later: stale.
        await machine.checkStaleness(now: start.addingTimeInterval(11))
        #expect(await machine.thread(id: "th_9")?.state == .stale)
    }

    @Test("Activity deltas keep a running thread fresh")
    func activityKeepsFresh() async throws {
        let machine = makeMachine()
        let start = Date(timeIntervalSince1970: 1_000)
        await machine.apply(.notification(method: "turn/started", params: ["threadId": "th_9"]), now: start)
        await machine.apply(
            .notification(method: "item/agentMessage/delta", params: ["threadId": "th_9"]),
            now: start.addingTimeInterval(8)
        )
        await machine.checkStaleness(now: start.addingTimeInterval(15))
        #expect(await machine.thread(id: "th_9")?.state == .running)
    }

    @Test("Rapid state flapping: the final state wins")
    func flapping() async throws {
        let machine = makeMachine()
        for _ in 0..<10 {
            await machine.apply(.notification(method: "turn/started", params: ["threadId": "th_f"]))
            await machine.apply(
                .notification(
                    method: "turn/completed", params: ["threadId": "th_f", "status": "completed"]
                ))
        }
        await machine.apply(.notification(method: "turn/started", params: ["threadId": "th_f"]))
        #expect(await machine.thread(id: "th_f")?.state == .running)
    }

    @Test("Approval request → waiting with pending approval; clear resumes")
    func approvalLifecycle() async throws {
        let machine = makeMachine()
        await machine.apply(
            .request(
                id: .number(501),
                method: "execCommandApproval",
                params: ["threadId": "th_2", "command": "swift test"]
            ))
        let thread = try #require(await machine.thread(id: "th_2"))
        #expect(thread.state == .waiting(.approval(.execCommand)))
        #expect(thread.pendingApproval?.summary == "Run: swift test")
        await machine.clearApproval(threadID: "th_2")
        #expect(await machine.thread(id: "th_2")?.state == .running)
        #expect(await machine.thread(id: "th_2")?.pendingApproval == nil)
    }

    @Test("Wake reconcile: baseline replaces states from thread/list")
    func wakeReconcile() async throws {
        let machine = makeMachine()
        let first = WireParsing.parseThreadList(
            [
                "threads": [
                    ["id": "th_5", "name": "webapp", "status": "running"],
                    ["id": "th_6", "name": "cli", "status": "running"],
                ]
            ],
            now: Date()
        )
        await machine.baseline(first)
        #expect(await machine.hasRunningThreads)

        let second = WireParsing.parseThreadList(
            [
                "threads": [
                    ["id": "th_5", "name": "webapp", "status": "completed"],
                    ["id": "th_6", "name": "cli", "status": "error"],
                ]
            ],
            now: Date()
        )
        await machine.baseline(second)
        #expect(await machine.thread(id: "th_5")?.state == .complete)
        #expect(await machine.thread(id: "th_6")?.state == .error(message: "Agent reported an error"))
        #expect(await machine.hasRunningThreads == false)
    }

    @Test("External discovery: unknown wire status parses, panel origin sticks")
    func externalDiscovery() async throws {
        let machine = makeMachine()
        await machine.notePanelThread("th_7")
        let list = WireParsing.parseThreadList(
            [
                "threads": [
                    ["id": "th_7", "name": "panel-owned", "status": "running"],
                    ["id": "th_8", "title": "desktop-app-session", "status": "waitingForApproval"],
                    ["id": "th_x", "name": "future-state", "status": "some-future-status"],
                ]
            ],
            now: Date()
        )
        await machine.baseline(list)
        #expect(await machine.thread(id: "th_7")?.origin == .panel)
        #expect(await machine.thread(id: "th_8")?.origin == .external)
        #expect(await machine.thread(id: "th_8")?.state == .waiting(.approval(.execCommand)))
        // Unknown status must show as stale — never a guessed color (FR-015).
        #expect(await machine.thread(id: "th_x")?.state == .stale)
    }

    @Test("Unknown notifications are ignored (forward compatibility)")
    func unknownNotification() async throws {
        let machine = makeMachine()
        await machine.apply(.notification(method: "some/future/thing", params: ["threadId": "th_1"]))
        #expect(await machine.thread(id: "th_1") == nil)
    }
}
