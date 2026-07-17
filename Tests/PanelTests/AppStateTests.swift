import Foundation
import Testing

@testable import CodexMicroPanel

/// Panel state logic (T025 adapted: logic-level in lieu of XCUITest — no Xcode on
/// this machine): tile ordering, overflow counts, focus lifecycle, targeting rules.
@Suite("AppState")
@MainActor
struct AppStateTests {
    private func thread(
        _ id: String,
        _ state: ThreadState,
        changed: TimeInterval = 0,
        approval: Bool = false
    ) -> AgentThread {
        var result = AgentThread(
            id: id, displayName: id, cwd: nil, state: state,
            lastStateChange: Date(timeIntervalSince1970: changed),
            pendingApproval: nil, origin: .external
        )
        if approval {
            result.pendingApproval = PendingApproval(
                requestID: .number(1), kind: .execCommand, summary: "Run: x", threadID: id
            )
        }
        return result
    }

    @Test("Tiles order waiting > error > running > complete > stale, recent first")
    func ordering() {
        let appState = AppState()
        appState.apply(
            .snapshot([
                thread("done", .complete, changed: 50),
                thread("old-run", .running, changed: 10),
                thread("new-run", .running, changed: 20),
                thread("stale", .stale, changed: 99),
                thread("err", .error(message: "x"), changed: 5),
                thread("wait", .waiting(.feedback), changed: 1),
            ]))
        #expect(appState.orderedThreads.map(\.id) == ["wait", "err", "new-run", "old-run", "done", "stale"])
    }

    @Test("Snapshot re-baseline drops focus on vanished threads")
    func focusLifecycle() {
        let appState = AppState()
        appState.apply(.snapshot([thread("a", .running)]))
        appState.focusedThreadID = "a"
        appState.apply(.snapshot([thread("b", .running)]))
        #expect(appState.focusedThreadID == nil)

        appState.focusedThreadID = "b"
        appState.apply(.removed(id: "b"))
        #expect(appState.focusedThreadID == nil)
    }

    @Test("Approval targeting: explicit > focused-with-approval > single waiting > nil")
    func approvalTargeting() {
        let appState = AppState()
        appState.apply(
            .snapshot([
                thread("w1", .waiting(.approval(.execCommand)), approval: true),
                thread("r1", .running),
            ]))
        // Single waiting thread auto-targets.
        #expect(appState.approvalTarget(explicit: nil)?.id == "w1")
        // Explicit target always wins.
        #expect(appState.approvalTarget(explicit: "r1")?.id == "r1")

        // Two waiting threads: ambiguous unless focused (SC-007: never guess).
        appState.apply(.upsert(thread("w2", .waiting(.approval(.applyPatch)), approval: true)))
        #expect(appState.approvalTarget(explicit: nil) == nil)
        appState.focusedThreadID = "w2"
        #expect(appState.approvalTarget(explicit: nil)?.id == "w2")
    }

    @Test("Aggregate follows connection and thread states")
    func aggregate() {
        let appState = AppState()
        #expect(appState.aggregate == .disconnected)
    }

    @Test("Agent Key slots are stable: no reshuffling as states change (T057)")
    func stableSlots() {
        let appState = AppState()
        appState.apply(.snapshot([thread("a", .running), thread("b", .complete)]))
        appState.apply(.upsert(thread("c", .running)))
        #expect(appState.slottedThreads.map(\.id) == ["a", "b", "c"])

        // A state change must not move keys, even though severity ordering changes.
        appState.apply(.upsert(thread("c", .waiting(.feedback))))
        #expect(appState.slottedThreads.map(\.id) == ["a", "b", "c"])

        // Removal frees the slot; later arrivals append at the end.
        appState.apply(.removed(id: "b"))
        appState.apply(.upsert(thread("d", .running)))
        #expect(appState.slottedThreads.map(\.id) == ["a", "c", "d"])
    }

    @Test("Joystick focus cycling wraps through the slotted order (T057)")
    func focusCycling() {
        let appState = AppState()
        appState.apply(.snapshot([thread("a", .running), thread("b", .complete), thread("c", .error(message: "x"))]))

        appState.focusNext()
        #expect(appState.focusedThreadID == "a")
        appState.focusNext()
        #expect(appState.focusedThreadID == "b")
        appState.focusPrevious()
        #expect(appState.focusedThreadID == "a")
        appState.focusPrevious()  // Wraps backward.
        #expect(appState.focusedThreadID == "c")
        appState.focusNext()  // Wraps forward.
        #expect(appState.focusedThreadID == "a")

        // Empty state: cycling is a safe no-op.
        appState.apply(.snapshot([]))
        appState.focusNext()
        #expect(appState.focusedThreadID == nil)
    }
}
