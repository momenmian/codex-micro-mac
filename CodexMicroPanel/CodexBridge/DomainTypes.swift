import Foundation

/// Kind of action Codex is asking the user to approve.
enum ApprovalKind: String, Sendable, Equatable, Codable {
    case execCommand
    case applyPatch
}

/// Why a thread is waiting for the user.
enum WaitingReason: Sendable, Equatable {
    case approval(ApprovalKind)
    case feedback
}

/// Canonical thread state. The ONLY visual mapping for these lives in StateStyle.
enum ThreadState: Sendable, Equatable {
    case running
    case waiting(WaitingReason)
    case complete
    case error(message: String)
    /// Source can't confirm the real state (event gap, connection loss, post-wake).
    /// A stale tile must never render as its last known state.
    case stale
}

extension ThreadState {
    /// Tile ordering severity: waiting > error > running > complete > stale.
    var tileRank: Int {
        switch self {
        case .waiting: 0
        case .error: 1
        case .running: 2
        case .complete: 3
        case .stale: 4
        }
    }

    /// States that must be noticeable in peripheral vision (FR-004).
    var needsAttention: Bool {
        switch self {
        case .waiting, .error: true
        case .running, .complete, .stale: false
        }
    }
}

/// JSON-RPC 2.0 id — number or string.
enum JSONRPCID: Sendable, Hashable {
    case number(Int)
    case string(String)
}

/// A server-initiated approval request awaiting the user's decision.
struct PendingApproval: Sendable, Equatable {
    let requestID: JSONRPCID
    let kind: ApprovalKind
    let summary: String
    let threadID: String
}

enum ApprovalDecision: String, Sendable {
    case approve
    case reject
}

/// One locally known Codex agent thread.
struct AgentThread: Identifiable, Sendable, Equatable {
    enum Origin: Sendable, Equatable {
        case panel
        case external
    }

    let id: String
    var displayName: String
    var cwd: String?
    var state: ThreadState
    var lastStateChange: Date
    var pendingApproval: PendingApproval?
    var origin: Origin
}

struct ServerInfo: Sendable, Equatable {
    var userAgent: String
    var codexHome: String
}

/// Link status to the local Codex installation (drives FR-014 designed states).
enum CodexConnection: Sendable, Equatable {
    case connected(ServerInfo)
    case disconnected
    case notInstalled
    case signInRequired
    case incompatible(reason: String)
}

/// Stream elements emitted by a CodexBridging implementation.
enum ThreadEvent: Sendable {
    /// Full re-baseline; consumers drop cached thread state.
    case snapshot([AgentThread])
    case upsert(AgentThread)
    case removed(id: String)
}

/// Menu bar aggregate severity: error > waiting > running > idle; disconnected overrides.
enum AggregateSeverity: Sendable, Equatable {
    case disconnected
    case error
    case waiting
    case running
    case idle

    static func derive(connection: CodexConnection, threads: [AgentThread]) -> AggregateSeverity {
        guard case .connected = connection else { return .disconnected }
        var seen = (error: false, waiting: false, running: false)
        for thread in threads {
            switch thread.state {
            case .error: seen.error = true
            case .waiting: seen.waiting = true
            case .running: seen.running = true
            case .complete, .stale: break
            }
        }
        if seen.error { return .error }
        if seen.waiting { return .waiting }
        if seen.running { return .running }
        return .idle
    }
}

enum BridgeError: Error, Equatable {
    /// The target thread vanished before the command could land.
    case undeliverable
    case notConnected
    case protocolError(String)
}
