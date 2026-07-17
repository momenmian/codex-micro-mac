import AppKit
import SwiftUI

/// Designed states for every way Codex can be unreachable (FR-014):
/// never a blank or frozen panel. Rendered on the device's light plate.
struct DisconnectedView: View {
    let connection: CodexConnection

    var body: some View {
        VStack(spacing: 8) {
            switch connection {
            case .connected:
                EmptyView()
            case .disconnected:
                ProgressView()
                    .controlSize(.small)
                Text("Reconnecting to Codex…")
                    .font(.caption)
                    .foregroundStyle(.black.opacity(0.55))
            case .notInstalled:
                Image(systemName: "arrow.down.circle")
                    .font(.title2)
                    .foregroundStyle(.black.opacity(0.45))
                Text("Codex CLI isn't installed")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.black.opacity(0.85))
                Text(installHint)
                    .font(.caption)
                    .foregroundStyle(.black.opacity(0.55))
                    .multilineTextAlignment(.center)
                Button("Get Codex") {
                    NSWorkspace.shared.open(URL(string: "https://developers.openai.com/codex")!)
                }
                .controlSize(.small)
            case .signInRequired:
                Image(systemName: "person.crop.circle.badge.exclamationmark")
                    .font(.title2)
                    .foregroundStyle(HardwarePalette.attention)
                Text("Sign in to Codex")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.black.opacity(0.85))
                Text(
                    "Run “codex login” in Terminal or sign in from the Codex (ChatGPT) app, then this panel connects automatically."
                )
                .font(.caption)
                .foregroundStyle(.black.opacity(0.55))
                .multilineTextAlignment(.center)
            case .incompatible(let reason):
                Image(systemName: "exclamationmark.triangle")
                    .font(.title2)
                    .foregroundStyle(HardwarePalette.attention)
                Text("Can't read agent status")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.black.opacity(0.85))
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.black.opacity(0.55))
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(DeviceChrome.plate)
        )
        .accessibilityElement(children: .combine)
    }

    /// The panel drives the `codex` CLI; having the desktop app alone isn't enough.
    private var installHint: String {
        if FocusThread.installedCodexApp() != nil {
            return
                "You have the Codex (ChatGPT) desktop app — this panel also needs the codex CLI: npm i -g @openai/codex (or brew install codex), then codex login."
        }
        return
            "This panel monitors and controls the OpenAI Codex agent running on your Mac. Install the codex CLI and sign in once."
    }
}
