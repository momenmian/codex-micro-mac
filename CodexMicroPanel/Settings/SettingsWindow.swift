import AppKit
import SwiftUI

/// Settings: shortcut remapping (immediate effect + persistence + factory reset),
/// workflow preset editing, and general options (FR-009, FR-008, US5 launch-at-login).
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let makeContent: () -> AnyView

    init(makeContent: @escaping () -> AnyView) {
        self.makeContent = makeContent
    }

    func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 460, height: 520),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "Codex Micro Panel Settings"
            window.contentView = NSHostingView(rootView: makeContent())
            window.isReleasedWhenClosed = false
            window.center()
            window.delegate = self
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()  // Accessory apps must activate to give the window key status.
    }
}

struct SettingsView: View {
    let hotKeyCenter: HotKeyCenter
    let presetsStore: WorkflowPresetsStore
    let preferences: Preferences

    var body: some View {
        Form {
            Section("Keyboard Shortcuts") {
                ForEach(ShortcutName.allCases, id: \.self) { name in
                    LabeledContent(name.title) {
                        ShortcutRecorderField(name: name, center: hotKeyCenter)
                    }
                }
                Button("Reset All to Defaults") {
                    ShortcutMap.resetAllToDefaults(center: hotKeyCenter)
                }
            }

            Section("Workflow Presets") {
                PresetEditorList(store: presetsStore)
            }

            Section("General") {
                LaunchAtLoginToggle()
                LabeledContent("Codex path") {
                    TextField(
                        "auto-detect",
                        text: Binding(
                            get: { preferences.codexPathOverride ?? "" },
                            set: { preferences.codexPathOverride = $0.isEmpty ? nil : $0 }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 520)
    }
}

/// Click → capture the next key press as the new combo; Esc cancels (FR-009).
struct ShortcutRecorderField: View {
    let name: ShortcutName
    let center: HotKeyCenter

    @State private var recording = false
    @State private var displayed: String = ""
    @State private var monitor: Any?

    var body: some View {
        Button {
            recording ? stopRecording() : startRecording()
        } label: {
            Text(recording ? "Press keys…" : currentDisplay)
                .font(.callout.monospaced())
                .frame(minWidth: 90)
        }
        .accessibilityLabel("\(name.title) shortcut, currently \(currentDisplay)")
        .onDisappear { stopRecording() }
    }

    private var currentDisplay: String {
        displayed.isEmpty ? (center.combo(for: name.rawValue)?.display ?? "—") : displayed
    }

    private func startRecording() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            defer { stopRecording() }
            if event.keyCode == 53 { return nil }  // Esc cancels.
            guard let combo = KeyCombo(event: event) else { return nil }
            center.setOverride(combo, for: name.rawValue, defaultCombo: name.defaultCombo)
            displayed = combo.display
            return nil
        }
    }

    private func stopRecording() {
        recording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

private struct PresetEditorList: View {
    let store: WorkflowPresetsStore
    @State private var drafts: [UUID: WorkflowPreset] = [:]

    var body: some View {
        ForEach(store.presets) { preset in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    TextField("Name", text: binding(for: preset).name)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 140)
                    Spacer()
                    if !preset.builtIn {
                        Button(role: .destructive) {
                            store.delete(id: preset.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .accessibilityLabel("Delete \(preset.name)")
                    }
                }
                TextField("Instruction sent to Codex", text: binding(for: preset).instruction, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)
                    .font(.caption)
            }
            .padding(.vertical, 2)
        }
        HStack {
            Button("Add Preset") {
                _ = store.save(
                    WorkflowPreset(
                        id: UUID(), name: "New Preset", instruction: "Describe what Codex should do", builtIn: false))
            }
            Spacer()
            Button("Restore Built-ins") { store.resetToDefaults() }
        }
    }

    private func binding(for preset: WorkflowPreset) -> (name: Binding<String>, instruction: Binding<String>) {
        let name = Binding<String>(
            get: { store.preset(id: preset.id)?.name ?? "" },
            set: { newValue in
                var updated = store.preset(id: preset.id) ?? preset
                updated.name = newValue
                store.save(updated)
            }
        )
        let instruction = Binding<String>(
            get: { store.preset(id: preset.id)?.instruction ?? "" },
            set: { newValue in
                var updated = store.preset(id: preset.id) ?? preset
                updated.instruction = newValue
                store.save(updated)
            }
        )
        return (name, instruction)
    }
}

/// SMAppService launch-at-login toggle (FR-016). Requires a real .app bundle;
/// disabled with an explanation when running unbundled (swift run).
private struct LaunchAtLoginToggle: View {
    @State private var enabled = LaunchAtLogin.isEnabled

    var body: some View {
        if LaunchAtLogin.isSupported {
            Toggle("Launch at login", isOn: $enabled)
                .onChange(of: enabled) { _, newValue in
                    LaunchAtLogin.set(newValue)
                    enabled = LaunchAtLogin.isEnabled
                }
        } else {
            LabeledContent("Launch at login") {
                Text("Available when running the bundled app")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
