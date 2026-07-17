import Foundation

/// Everything the server pushes at us that isn't a response to our own request.
enum ServerPush: Sendable {
    case notification(method: String, params: JSONValue?)
    case request(id: JSONRPCID, method: String, params: JSONValue?)
    case closed
}

/// JSON-RPC 2.0 client over a transport: request/response correlation,
/// server-initiated request surfacing, clean close semantics.
actor AppServerClient {
    nonisolated let pushes: AsyncStream<ServerPush>

    private let transport: any JSONRPCTransport
    private let pushContinuation: AsyncStream<ServerPush>.Continuation
    private var pending: [JSONRPCID: CheckedContinuation<JSONValue, any Error>] = [:]
    private var nextID = 0
    private var closed = false
    private var readTask: Task<Void, Never>?

    init(transport: any JSONRPCTransport) {
        self.transport = transport
        (pushes, pushContinuation) = AsyncStream.makeStream()
        Task { await self.startReading() }
    }

    private func startReading() {
        guard readTask == nil else { return }
        readTask = Task {
            for await raw in transport.incoming {
                self.route(raw)
            }
            self.handleClose()
        }
    }

    private func route(_ raw: Data) {
        guard let message = try? RPCMessage.parse(raw) else { return }
        if message.isResponse, let id = message.id {
            guard let continuation = pending.removeValue(forKey: id) else { return }
            if let error = message.error {
                continuation.resume(throwing: error)
            } else {
                continuation.resume(returning: message.result ?? .null)
            }
        } else if message.isServerRequest, let id = message.id, let method = message.method {
            pushContinuation.yield(.request(id: id, method: method, params: message.params))
        } else if message.isNotification, let method = message.method {
            pushContinuation.yield(.notification(method: method, params: message.params))
        }
    }

    private func handleClose() {
        guard !closed else { return }
        closed = true
        for continuation in pending.values {
            continuation.resume(throwing: BridgeError.notConnected)
        }
        pending.removeAll()
        pushContinuation.yield(.closed)
        pushContinuation.finish()
    }

    /// Required first exchange: initialize → initialized (contract).
    func handshake(clientName: String, clientVersion: String) async throws -> ServerInfo {
        let result = try await request(
            "initialize",
            params: ["clientInfo": ["name": .string(clientName), "version": .string(clientVersion)]]
        )
        try notify("initialized", params: nil)
        return ServerInfo(
            userAgent: result["userAgent"]?.stringValue ?? "codex app-server",
            codexHome: result["codexHome"]?.stringValue ?? ""
        )
    }

    func request(_ method: String, params: JSONValue?) async throws -> JSONValue {
        guard !closed else { throw BridgeError.notConnected }
        nextID += 1
        let id = JSONRPCID.number(nextID)
        let data = try WireEncoder.request(id: id, method: method, params: params)
        return try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            do {
                try transport.send(data)
            } catch {
                pending.removeValue(forKey: id)
                continuation.resume(throwing: BridgeError.notConnected)
            }
        }
    }

    func notify(_ method: String, params: JSONValue?) throws {
        try transport.send(WireEncoder.notification(method: method, params: params))
    }

    /// Answer a server-initiated request (approvals).
    func respond(to id: JSONRPCID, result: JSONValue) throws {
        try transport.send(WireEncoder.response(id: id, result: result))
    }

    func close() {
        transport.terminate()
        handleClose()
    }
}
