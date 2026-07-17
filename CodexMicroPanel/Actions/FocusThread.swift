import AppKit

/// Opens/reveals a thread in local Codex (T031). There is no documented URL scheme
/// for deep-linking a thread yet, so the mechanism is: bring the Codex desktop app
/// forward if installed — currently shipped under the name "ChatGPT" (the older,
/// non-Codex app is "ChatGPT Classic" and is deliberately skipped) — and put
/// `codex resume <id>` on the clipboard as the universal fallback.
@MainActor
enum FocusThread {
    static func open(_ thread: AgentThread, appState: AppState) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("codex resume \(thread.id)", forType: .string)

        if let codexApp = installedCodexApp() {
            NSWorkspace.shared.openApplication(at: codexApp, configuration: .init())
            appState.flashFeedback("Opened Codex — “codex resume” is on your clipboard")
        } else {
            appState.flashFeedback("Copied “codex resume \(thread.displayName)” — paste in Terminal")
        }
    }

    /// The Codex-capable desktop app, wherever it lives. "ChatGPT Classic" is not it.
    static func installedCodexApp() -> URL? {
        let roots = ["/Applications", "\(NSHomeDirectory())/Applications"]
        let names = ["Codex.app", "ChatGPT.app"]
        for root in roots {
            for name in names {
                let path = "\(root)/\(name)"
                if FileManager.default.fileExists(atPath: path) {
                    return URL(fileURLWithPath: path)
                }
            }
        }
        return nil
    }
}
