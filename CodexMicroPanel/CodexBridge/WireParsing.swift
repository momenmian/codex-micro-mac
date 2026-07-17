import Foundation

/// Lenient mapping from wire shapes to domain types. Centralized here so that if the
/// live `codex app-server` shapes differ from contracts/codex-app-server.md, this is
/// the one file to adjust (research R1 risk).
enum WireParsing {
    /// Field-name tolerance: different protocol versions name ids differently.
    static func threadID(in params: JSONValue?) -> String? {
        guard let params else { return nil }
        for key in ["threadId", "thread_id", "conversationId", "sessionId"] {
            if let value = params[key]?.stringValue { return value }
        }
        return params["thread"]?["id"]?.stringValue
    }

    static func parseThread(_ json: JSONValue, now: Date) -> AgentThread? {
        guard let id = json["id"]?.stringValue ?? json["threadId"]?.stringValue else { return nil }
        let cwd = json["cwd"]?.stringValue
        let preview = json["preview"]?.stringValue.map { String($0.prefix(28)) }
        let name =
            json["name"]?.stringValue
            ?? json["title"]?.stringValue
            ?? preview
            ?? cwd.map { ($0 as NSString).lastPathComponent }
            ?? String(id.prefix(8))
        // Live protocol (codex-cli 0.145): status is an object {"type": "notLoaded"};
        // older shapes used a plain string. Unknown → stale, never a guessed color.
        let statusString = json["status"]?.stringValue ?? json["status"]?["type"]?.stringValue
        let state = statusString.flatMap(parseStatus) ?? .stale
        // recencyAt/updatedAt are epoch seconds on the live protocol.
        let lastChange =
            (json["recencyAt"]?.intValue ?? json["updatedAt"]?.intValue)
            .map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? now
        return AgentThread(
            id: id,
            displayName: name,
            cwd: cwd,
            state: state,
            lastStateChange: lastChange,
            pendingApproval: nil,
            origin: .external
        )
    }

    static func parseThreadList(_ result: JSONValue, now: Date) -> [AgentThread] {
        // Live protocol wraps the page in "data"; older shapes used threads/items.
        let items =
            result["data"]?.arrayValue
            ?? result["threads"]?.arrayValue
            ?? result["items"]?.arrayValue
            ?? []
        return items.compactMap { parseThread($0, now: now) }
    }

    /// thread/list returns full history; the panel shows what a desk pad would:
    /// threads with a live status, plus anything touched recently.
    static func relevantThreads(
        _ all: [AgentThread],
        now: Date = Date(),
        recencyWindow: TimeInterval = 6 * 3600,
        limit: Int = 12
    ) -> [AgentThread] {
        let cutoff = now.addingTimeInterval(-recencyWindow)
        let relevant = all.filter { $0.state != .stale || $0.lastStateChange > cutoff }
        return Array(relevant.sorted { $0.lastStateChange > $1.lastStateChange }.prefix(limit))
    }

    /// Wire status strings → canonical ThreadState. Unknown strings return nil so a
    /// protocol drift shows as stale/no-change, never as a wrong color (FR-015).
    static func parseStatus(_ status: String) -> ThreadState? {
        switch status.lowercased() {
        case "running", "inprogress", "in_progress", "active", "generating":
            .running
        case "waitingforapproval", "waiting_for_approval", "needsapproval", "pendingapproval":
            .waiting(.approval(.execCommand))
        case "waitingforinput", "needsinput", "waiting", "paused":
            .waiting(.feedback)
        case "completed", "complete", "idle", "done", "finished":
            .complete
        case "error", "failed", "errored":
            .error(message: "Agent reported an error")
        default:
            nil
        }
    }

    /// Server-initiated approval requests (contract: exec command / apply patch).
    static func parseApproval(id: JSONRPCID, method: String, params: JSONValue?) -> PendingApproval? {
        let kind: ApprovalKind
        switch method {
        case let name where name.localizedCaseInsensitiveContains("execcommand"),
            let name where name.localizedCaseInsensitiveContains("execapproval"):
            kind = .execCommand
        case let name where name.localizedCaseInsensitiveContains("applypatch"),
            let name where name.localizedCaseInsensitiveContains("patchapproval"):
            kind = .applyPatch
        default:
            return nil
        }
        guard let threadID = threadID(in: params) else { return nil }
        let summary: String
        switch kind {
        case .execCommand:
            let command =
                params?["command"]?.stringValue
                ?? params?["command"]?.arrayValue?.compactMap(\.stringValue).joined(separator: " ")
                ?? "a shell command"
            summary = "Run: \(command)"
        case .applyPatch:
            let files = params?["changes"]?.arrayValue?.count ?? params?["files"]?.arrayValue?.count
            summary = files.map { "Apply changes to \($0) file(s)" } ?? "Apply proposed changes"
        }
        return PendingApproval(requestID: id, kind: kind, summary: summary, threadID: threadID)
    }

    /// turn/start requires input items (live protocol rejects a bare prompt field:
    /// "Invalid request: missing field `input`").
    static func turnInput(_ text: String) -> JSONValue {
        .array([.object(["type": .string("text"), "text": .string(text)])])
    }

    static func approvalResponse(_ decision: ApprovalDecision) -> JSONValue {
        switch decision {
        case .approve: ["decision": "approved"]
        case .reject: ["decision": "denied"]
        }
    }

    /// model/list → distinct reasoning effort levels of the default model, order
    /// preserved. Live protocol: data[].supportedReasoningEfforts[].reasoningEffort.
    static func parseReasoningLevels(_ result: JSONValue) -> [String] {
        let models = result["data"]?.arrayValue ?? result["models"]?.arrayValue ?? []
        // Prefer the default model's levels; union everything as fallback.
        let ordered = models.sorted { ($0["isDefault"]?.boolValue ?? false) && !($1["isDefault"]?.boolValue ?? false) }
        var seen = Set<String>()
        var levels: [String] = []
        for model in ordered {
            let efforts =
                model["supportedReasoningEfforts"]?.arrayValue
                ?? model["reasoningEfforts"]?.arrayValue
                ?? []
            for effort in efforts {
                let level =
                    effort.stringValue
                    ?? effort["reasoningEffort"]?.stringValue
                    ?? effort["effort"]?.stringValue
                    ?? effort["id"]?.stringValue
                if let level, seen.insert(level).inserted {
                    levels.append(level)
                }
            }
            if !levels.isEmpty { break }  // Default model's levels are authoritative.
        }
        return levels
    }
}
