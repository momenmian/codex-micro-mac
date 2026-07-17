import Foundation

@testable import CodexMicroPanel

/// Replays a recorded fixture transcript (contracts/codex-app-server.md) against the
/// production client: server pushes flow in order, client sends must match the next
/// expectation and receive the scripted response. The stream finishes at end of
/// script, so every fixture-driven test terminates deterministically.
final class ScriptedTransport: JSONRPCTransport, @unchecked Sendable {
    enum Line {
        case push(Data)
        case expect(method: String, respond: JSONValue?, error: (code: Int, message: String)?)
    }

    let incoming: AsyncStream<Data>

    private let continuation: AsyncStream<Data>.Continuation
    private let lock = NSLock()
    private var script: [Line]
    private var index = 0
    private(set) var sent: [RPCMessage] = []

    init(lines: [Line]) {
        script = lines
        (incoming, continuation) = AsyncStream.makeStream()
        deliverPushes()
    }

    static func load(fixture name: String) throws -> ScriptedTransport {
        guard let url = Bundle.module.url(forResource: name, withExtension: "jsonl", subdirectory: "Fixtures") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let content = try String(contentsOf: url, encoding: .utf8)
        var lines: [Line] = []
        for rawLine in content.split(separator: "\n") where !rawLine.isEmpty {
            let json = try JSONValue(parsing: Data(rawLine.utf8))
            switch json["dir"]?.stringValue {
            case "s2c":
                guard let message = json["msg"] else { continue }
                lines.append(.push(try message.encoded()))
            case "c2s":
                guard let method = json["expect"]?.stringValue else { continue }
                var error: (Int, String)?
                if let errorValue = json["error"] {
                    error = (errorValue["code"]?.intValue ?? 0, errorValue["message"]?.stringValue ?? "")
                }
                lines.append(.expect(method: method, respond: json["respond"], error: error))
            default:
                continue
            }
        }
        return ScriptedTransport(lines: lines)
    }

    func send(_ data: Data) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let message = try? RPCMessage.parse(data) else { return }
        sent.append(message)

        guard index < script.count, case .expect(let method, let respond, let error) = script[index] else {
            return  // Unexpected extra send: recorded, ignored.
        }
        let matches = message.method == method || (method == "@response" && message.isResponse)
        guard matches else { return }
        index += 1

        if let id = message.id {
            if let error {
                yieldMessage([
                    "jsonrpc": "2.0", "id": id.json,
                    "error": .object(["code": .number(Double(error.0)), "message": .string(error.1)]),
                ])
            } else if let respond {
                yieldMessage(["jsonrpc": "2.0", "id": id.json, "result": respond])
            }
        }
        deliverPushesLocked()
    }

    func terminate() {
        continuation.finish()
    }

    private func deliverPushes() {
        lock.lock()
        defer { lock.unlock() }
        deliverPushesLocked()
    }

    private func deliverPushesLocked() {
        while index < script.count, case .push(let data) = script[index] {
            continuation.yield(data)
            index += 1
        }
        if index >= script.count {
            continuation.finish()  // End of transcript = connection close.
        }
    }

    private func yieldMessage(_ value: JSONValue) {
        if let data = try? value.encoded() {
            continuation.yield(data)
        }
    }
}
