import Foundation

/// The only seam to Codex. Production: CodexBridge (app-server over stdio).
/// Tests / demo: FixtureBridge (scripted replay).
///
/// Contract (contracts/internal-boundaries.md):
/// - threadEvents must emit within 2 s of the underlying Codex event.
/// - After any connection gap, a `.snapshot` re-baseline must precede further upserts.
/// - respond(approval:) for a vanished thread must throw BridgeError.undeliverable.
/// - No implementation may auto-respond to approvals.
protocol CodexBridging: Sendable {
    var connectionStates: AsyncStream<CodexConnection> { get }
    var threadEvents: AsyncStream<ThreadEvent> { get }

    /// Begin connecting/monitoring. Safe to call once at startup.
    func start() async

    func listThreads() async throws -> [AgentThread]
    /// Starts a new agent thread; returns its id.
    func startTask(prompt: String, reasoningEffort: String?, cwd: String?) async throws -> String
    /// Sends a workflow-preset instruction to an existing thread.
    func sendInstruction(threadID: String, instruction: String) async throws
    func stop(threadID: String) async throws
    func respond(approval: PendingApproval, decision: ApprovalDecision) async throws
    func availableReasoningLevels() async throws -> [String]
}
