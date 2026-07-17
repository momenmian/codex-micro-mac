import Foundation
import Testing

@testable import CodexMicroPanel

/// Full approval flow over the recorded transcript (T026): server-initiated request →
/// waiting + PendingApproval → user decision → response on the wire → state advances.
@Suite("ApprovalFlow")
struct ApprovalFlowTests {
    @Test("Approval request flows to waiting, decision flows back, turn completes")
    func endToEnd() async throws {
        let transport = try ScriptedTransport.load(fixture: "approval_flow")
        let client = AppServerClient(transport: transport)
        let machine = ThreadStateMachine()
        _ = try await client.handshake(clientName: "test", clientVersion: "0")

        var decidedApproval: PendingApproval?
        var completedAfterDecision = false
        for await push in client.pushes {
            await machine.apply(push)
            if case .request = push,
                let approval = await machine.thread(id: "th_2")?.pendingApproval,
                decidedApproval == nil
            {
                // User presses approve (never auto-responded before this point).
                #expect(await machine.thread(id: "th_2")?.state == .waiting(.approval(.execCommand)))
                try await client.respond(to: approval.requestID, result: WireParsing.approvalResponse(.approve))
                await machine.clearApproval(threadID: "th_2")
                decidedApproval = approval
            }
            if case .notification("turn/completed", _) = push {
                completedAfterDecision = await machine.thread(id: "th_2")?.state == .complete
            }
        }

        let approval = try #require(decidedApproval)
        #expect(approval.summary == "Run: swift test")
        // The wire saw our response, tied to the server's request id.
        let response = transport.sent.last(where: \.isResponse)
        #expect(response?.id == .number(501))
        // The transcript's turn/completed landed normally after the decision…
        #expect(completedAfterDecision)
        #expect(await machine.thread(id: "th_2")?.pendingApproval == nil)
        // …and the transcript ending (connection close) correctly leaves stale, not a
        // remembered color (FR-015).
        #expect(await machine.thread(id: "th_2")?.state == .stale)
    }

    @Test("Vanished thread: respond throws undeliverable (contract rule)")
    func undeliverable() async throws {
        let bridge = FixtureBridge()
        await bridge.emit(.thread(.snapshot([])))
        let orphan = PendingApproval(requestID: .number(9), kind: .execCommand, summary: "x", threadID: "gone")
        await #expect(throws: BridgeError.undeliverable) {
            try await bridge.respond(approval: orphan, decision: .approve)
        }
    }
}
