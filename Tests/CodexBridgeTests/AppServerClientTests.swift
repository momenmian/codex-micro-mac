import Foundation
import Testing

@testable import CodexMicroPanel

/// JSON-RPC framing, handshake, correlation, and push routing (T015),
/// driven by the recorded fixture transcripts.
@Suite("AppServerClient")
struct AppServerClientTests {
    @Test("Handshake performs initialize → initialized and reads server info")
    func handshake() async throws {
        let transport = try ScriptedTransport.load(fixture: "happy_run")
        let client = AppServerClient(transport: transport)
        let info = try await client.handshake(clientName: "test", clientVersion: "0")
        #expect(info.userAgent == "codex/0.99-test")
        #expect(info.codexHome == "/Users/test/.codex")
        #expect(transport.sent.first?.method == "initialize")
        #expect(transport.sent.dropFirst().first?.method == "initialized")
    }

    @Test("Request/response correlation resolves thread/list")
    func requestResponse() async throws {
        let transport = try ScriptedTransport.load(fixture: "happy_run")
        let client = AppServerClient(transport: transport)
        _ = try await client.handshake(clientName: "test", clientVersion: "0")
        let result = try await client.request("thread/list", params: nil)
        let threads = WireParsing.parseThreadList(result, now: Date())
        #expect(threads.count == 1)
        #expect(threads.first?.id == "th_1")
        #expect(threads.first?.displayName == "webapp")
    }

    @Test("Notifications and stream end route as pushes, closed last")
    func pushRouting() async throws {
        let transport = try ScriptedTransport.load(fixture: "happy_run")
        let client = AppServerClient(transport: transport)
        _ = try await client.handshake(clientName: "test", clientVersion: "0")
        _ = try await client.request("thread/list", params: nil)

        var methods: [String] = []
        var sawClosed = false
        for await push in client.pushes {
            switch push {
            case .notification(let method, _): methods.append(method)
            case .request: break
            case .closed: sawClosed = true
            }
        }
        #expect(methods == ["turn/started", "item/agentMessage/delta", "turn/completed"])
        #expect(sawClosed)
    }

    @Test("Server-initiated approval request surfaces with id for the response")
    func serverRequest() async throws {
        let transport = try ScriptedTransport.load(fixture: "approval_flow")
        let client = AppServerClient(transport: transport)
        _ = try await client.handshake(clientName: "test", clientVersion: "0")

        var approval: PendingApproval?
        for await push in client.pushes {
            if case .request(let id, let method, let params) = push {
                approval = WireParsing.parseApproval(id: id, method: method, params: params)
                try await client.respond(to: id, result: WireParsing.approvalResponse(.approve))
            }
        }
        let found = try #require(approval)
        #expect(found.kind == .execCommand)
        #expect(found.threadID == "th_2")
        #expect(found.summary == "Run: swift test")
        let response = transport.sent.last
        #expect(response?.isResponse == true)
    }

    @Test("Overloaded server (-32001) surfaces as retryable RPCError")
    func overload() async throws {
        let transport = try ScriptedTransport.load(fixture: "overload_-32001")
        let client = AppServerClient(transport: transport)
        _ = try await client.handshake(clientName: "test", clientVersion: "0")
        do {
            _ = try await client.request("thread/list", params: nil)
            Issue.record("expected overload error")
        } catch let error as RPCError {
            #expect(error.isOverloaded)
        }
    }

    @Test("Requests after close fail with notConnected, never hang")
    func closedClient() async throws {
        let transport = try ScriptedTransport.load(fixture: "disconnect_midturn")
        let client = AppServerClient(transport: transport)
        _ = try await client.handshake(clientName: "test", clientVersion: "0")
        for await push in client.pushes {
            _ = push  // Drain until the transcript ends (mid-turn disconnect).
        }
        await #expect(throws: BridgeError.notConnected) {
            _ = try await client.request("thread/list", params: nil)
        }
    }
}
