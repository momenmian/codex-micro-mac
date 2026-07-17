import Foundation

/// JSON-RPC 2.0 envelope (lenient decode; unknown fields ignored).
struct RPCMessage: Sendable {
    var id: JSONRPCID?
    var method: String?
    var params: JSONValue?
    var result: JSONValue?
    var error: RPCError?

    var isServerRequest: Bool { id != nil && method != nil }
    var isNotification: Bool { id == nil && method != nil }
    var isResponse: Bool { id != nil && method == nil }

    static func parse(_ data: Data) throws -> RPCMessage {
        let json = try JSONValue(parsing: data)
        var message = RPCMessage()
        message.id = json["id"].flatMap(JSONRPCID.init(json:))
        message.method = json["method"]?.stringValue
        message.params = json["params"]
        message.result = json["result"]
        if let errorValue = json["error"] {
            message.error = RPCError(
                code: errorValue["code"]?.intValue ?? 0,
                message: errorValue["message"]?.stringValue ?? "unknown error"
            )
        }
        return message
    }
}

struct RPCError: Error, Sendable, Equatable {
    let code: Int
    let message: String

    /// JSON-RPC error for an overloaded server; retry with backoff (contract rule).
    static let overloadedCode = -32001
    var isOverloaded: Bool { code == Self.overloadedCode }
}

extension JSONRPCID {
    init?(json: JSONValue) {
        switch json {
        case .number(let value): self = .number(Int(value))
        case .string(let value): self = .string(value)
        default: return nil
        }
    }

    var json: JSONValue {
        switch self {
        case .number(let value): .number(Double(value))
        case .string(let value): .string(value)
        }
    }
}

enum WireEncoder {
    static func request(id: JSONRPCID, method: String, params: JSONValue?) throws -> Data {
        var fields: [String: JSONValue] = ["jsonrpc": "2.0", "id": id.json, "method": .string(method)]
        // The live app-server rejects requests without params (-32600), so every
        // request carries at least an empty object.
        fields["params"] = params ?? .object([:])
        return try JSONValue.object(fields).encoded()
    }

    static func notification(method: String, params: JSONValue?) throws -> Data {
        var fields: [String: JSONValue] = ["jsonrpc": "2.0", "method": .string(method)]
        fields["params"] = params
        return try JSONValue.object(fields).encoded()
    }

    static func response(id: JSONRPCID, result: JSONValue) throws -> Data {
        try JSONValue.object(["jsonrpc": "2.0", "id": id.json, "result": result]).encoded()
    }
}
