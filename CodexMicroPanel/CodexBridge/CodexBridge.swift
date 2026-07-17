import Foundation

/// Production CodexBridging: composes binary discovery, the app-server client,
/// the thread state machine, and the sessions watcher; owns reconnect backoff.
actor CodexBridge: CodexBridging {
    nonisolated let connectionStates: AsyncStream<CodexConnection>
    nonisolated let threadEvents: AsyncStream<ThreadEvent>

    private let connectionContinuation: AsyncStream<CodexConnection>.Continuation
    private let threadContinuation: AsyncStream<ThreadEvent>.Continuation
    private let machine = ThreadStateMachine()
    private let clientName = "CodexMicroPanel"
    private let clientVersion = "0.1.0"

    private var codexPathOverride: String?
    private var client: AppServerClient?
    private var watcher: SessionsWatcher?
    private var running = false
    private var stalenessTask: Task<Void, Never>?
    private var lastConnection: CodexConnection = .disconnected

    init(codexPathOverride: String? = nil) {
        self.codexPathOverride = codexPathOverride
        (connectionStates, connectionContinuation) = AsyncStream.makeStream()
        (threadEvents, threadContinuation) = AsyncStream.makeStream()
    }

    func updateCodexPath(_ path: String?) {
        codexPathOverride = path
    }

    func start() async {
        guard !running else { return }
        running = true
        Task { await self.forwardMachineEvents() }
        startSessionsWatcher()
        Task { await self.connectLoop() }
    }

    // MARK: - Connection lifecycle

    private func connectLoop() async {
        var attempt = 0
        while running {
            guard let binary = BinaryDiscovery.standard(override: codexPathOverride).locate() else {
                publish(.notInstalled)
                try? await Task.sleep(for: .seconds(30))
                continue
            }
            do {
                try await runConnection(binary: binary)
                attempt = 0  // Connection had been established; restart backoff fresh.
            } catch {
                publish(classify(error))
            }
            guard running else { return }
            await machine.markAllStale()
            if case .connected = lastConnection { publish(.disconnected) }
            attempt += 1
            let delay = min(30.0, pow(2.0, Double(min(attempt, 5))))
            try? await Task.sleep(for: .seconds(delay))
        }
    }

    /// Connects once and pumps pushes until the connection closes. The spawned
    /// process is always torn down on exit — error paths must not leak children.
    private func runConnection(binary: URL) async throws {
        let transport = try ProcessTransport(executable: binary, arguments: ["app-server"])
        let client = AppServerClient(transport: transport)
        self.client = client

        do {
            let info = try await client.handshake(clientName: clientName, clientVersion: clientVersion)
            publish(.connected(info))
            try await reconcileThreads()

            for await push in client.pushes {
                if case .closed = push { break }
                await machine.apply(push)
                await manageStalenessTicker()
            }
        } catch {
            await client.close()
            self.client = nil
            throw error
        }
        await client.close()
        self.client = nil
    }

    private func classify(_ error: any Error) -> CodexConnection {
        if let transport = error as? TransportError, case .spawnFailed(let reason) = transport {
            return .incompatible(reason: "Could not launch Codex: \(reason)")
        }
        if let rpc = error as? RPCError {
            let text = rpc.message.lowercased()
            if text.contains("login") || text.contains("auth") || text.contains("sign") {
                return .signInRequired
            }
            return .incompatible(reason: rpc.message)
        }
        return .disconnected
    }

    private func publish(_ state: CodexConnection) {
        guard state != lastConnection else { return }
        lastConnection = state
        connectionContinuation.yield(state)
    }

    // MARK: - Event plumbing

    private func forwardMachineEvents() async {
        for await event in machine.events {
            threadContinuation.yield(event)
        }
    }

    private func startSessionsWatcher() {
        guard watcher == nil, let watcher = SessionsWatcher() else { return }
        self.watcher = watcher
        Task {
            for await _ in watcher.changes {
                try? await self.reconcileThreads()
            }
        }
    }

    /// Re-baseline from thread/list (connect, wake, external session activity).
    func reconcileThreads() async throws {
        guard let client else { return }
        let result = try await client.request("thread/list", params: nil)
        await machine.baseline(WireParsing.relevantThreads(WireParsing.parseThreadList(result, now: Date())))
        await manageStalenessTicker()
    }

    /// Ticker runs only while running threads exist (Constitution IV: no idle wake-ups).
    private func manageStalenessTicker() async {
        let anyRunning = await machine.hasRunningThreads
        if anyRunning, stalenessTask == nil {
            stalenessTask = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(5))
                    let keepAlive = await self.machine.checkStaleness()
                    if !keepAlive { break }
                }
                self.clearStalenessTask()
            }
        } else if !anyRunning {
            stalenessTask?.cancel()
            stalenessTask = nil
        }
    }

    private func clearStalenessTask() {
        stalenessTask = nil
    }

    // MARK: - CodexBridging control surface

    func listThreads() async throws -> [AgentThread] {
        guard let client else { throw BridgeError.notConnected }
        let result = try await client.request("thread/list", params: nil)
        return WireParsing.relevantThreads(WireParsing.parseThreadList(result, now: Date()))
    }

    func startTask(prompt: String, reasoningEffort: String?, cwd: String?) async throws -> String {
        guard let client else { throw BridgeError.notConnected }
        var startParams: [String: JSONValue] = [:]
        if let cwd { startParams["cwd"] = .string(cwd) }
        let started = try await client.request("thread/start", params: .object(startParams))
        guard let threadID = started["thread"]?["id"]?.stringValue ?? started["threadId"]?.stringValue else {
            throw BridgeError.protocolError("thread/start returned no thread id")
        }
        await machine.notePanelThread(threadID)
        var turnParams: [String: JSONValue] = [
            "threadId": .string(threadID),
            "input": WireParsing.turnInput(prompt),
        ]
        if let reasoningEffort { turnParams["reasoningEffort"] = .string(reasoningEffort) }
        _ = try await client.request("turn/start", params: .object(turnParams))
        return threadID
    }

    func sendInstruction(threadID: String, instruction: String) async throws {
        guard let client else { throw BridgeError.notConnected }
        _ = try? await client.request("thread/resume", params: ["threadId": .string(threadID)])
        do {
            _ = try await client.request(
                "turn/start",
                params: ["threadId": .string(threadID), "input": WireParsing.turnInput(instruction)]
            )
        } catch let error as RPCError {
            throw error.isOverloaded ? BridgeError.notConnected : BridgeError.undeliverable
        }
    }

    func stop(threadID: String) async throws {
        guard let client else { throw BridgeError.notConnected }
        do {
            _ = try await client.request("turn/interrupt", params: ["threadId": .string(threadID)])
        } catch is RPCError {
            throw BridgeError.undeliverable
        }
    }

    func respond(approval: PendingApproval, decision: ApprovalDecision) async throws {
        guard let client else { throw BridgeError.notConnected }
        guard await machine.thread(id: approval.threadID)?.pendingApproval == approval else {
            throw BridgeError.undeliverable
        }
        do {
            try await client.respond(to: approval.requestID, result: WireParsing.approvalResponse(decision))
        } catch {
            throw BridgeError.undeliverable
        }
        await machine.clearApproval(threadID: approval.threadID)
    }

    func availableReasoningLevels() async throws -> [String] {
        guard let client else { throw BridgeError.notConnected }
        let result = try await client.request("model/list", params: nil)
        return WireParsing.parseReasoningLevels(result)
    }
}
