import AppKit
import SwiftUI

@main
enum CodexMicroPanelApp {
    static func main() {
        #if DEBUG
        // Headless snapshot mode (design iteration): render the panel to a PNG and exit.
        if let path = ProcessInfo.processInfo.environment["CMP_SNAPSHOT"] {
            MainActor.assumeIsolated { PanelSnapshot.render(to: path) }
            return
        }
        #endif
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)  // Menu bar resident, no Dock icon (FR-016).
        app.run()
    }
}

#if DEBUG
/// Renders RootPanelView with the demo scenario into a PNG (no Screen Recording
/// permission needed). Used only for design verification during development.
@MainActor
enum PanelSnapshot {
    static func render(to path: String) {
        let suite = "snapshot-\(UUID().uuidString)"
        let preferences = Preferences(defaults: UserDefaults(suiteName: suite)!)
        let appState = AppState()
        appState.applyPreview(connection: .connected(ServerInfo(userAgent: "snapshot", codexHome: "")))
        let now = Date()
        func thread(_ id: String, _ name: String, _ state: ThreadState) -> AgentThread {
            AgentThread(
                id: id, displayName: name, cwd: nil, state: state,
                lastStateChange: now, pendingApproval: nil, origin: .external)
        }
        var waiting = thread("t3", "api-server", .waiting(.approval(.execCommand)))
        waiting.pendingApproval = PendingApproval(
            requestID: .number(99), kind: .execCommand, summary: "Run: swift test", threadID: "t3")
        appState.apply(
            .snapshot([
                thread("t1", "webapp", .running),
                thread("t2", "cli-tool", .complete),
                waiting,
                thread("t4", "docs-site", .error(message: "Build failed")),
            ]))
        appState.focusedThreadID = "t1"

        let bridge = FixtureBridge()
        let dispatcher = ActionDispatcher(appState: appState, bridge: bridge)
        let view = RootPanelView(
            appState: appState,
            dispatcher: dispatcher,
            presetsStore: WorkflowPresetsStore(preferences: preferences),
            reasoningStore: ReasoningLevelStore(preferences: preferences)
        )
        .padding(30)
        .background(Color.black)  // Match the product page canvas for comparison.

        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage,
            let tiff = image.tiffRepresentation,
            let rep = NSBitmapImageRep(data: tiff),
            let png = rep.representation(using: .png, properties: [:])
        else {
            FileHandle.standardError.write(Data("snapshot render failed\n".utf8))
            exit(1)
        }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            print("snapshot written: \(path)")
        } catch {
            FileHandle.standardError.write(Data("snapshot write failed: \(error)\n".utf8))
            exit(1)
        }
    }
}
#endif

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var preferences: Preferences?
    private var appState: AppState?
    private var bridge: (any CodexBridging)?
    private var panelController: PanelController?
    private var statusItemController: StatusItemController?
    private var settingsController: SettingsWindowController?
    private var hotKeyCenter: HotKeyCenter?
    private var dispatcher: ActionDispatcher?
    private var presetsStore: WorkflowPresetsStore?
    private var reasoningStore: ReasoningLevelStore?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let preferences = Preferences()
        let appState = AppState()
        let bridge = Self.makeBridge(preferences: preferences)

        appState.bind(to: bridge)
        Task { await bridge.start() }

        let presetsStore = WorkflowPresetsStore(preferences: preferences)
        let reasoningStore = ReasoningLevelStore(preferences: preferences)
        let hotKeyCenter = HotKeyCenter()

        let dispatcher = ActionDispatcher(
            appState: appState,
            bridge: bridge,
            reasoningLevel: { [weak reasoningStore] in reasoningStore?.selected },
            presetLookup: { [weak presetsStore] id in presetsStore?.preset(id: id) }
        )
        let panelController = PanelController(
            appState: appState,
            preferences: preferences,
            dispatcher: dispatcher,
            presetsStore: presetsStore,
            reasoningStore: reasoningStore
        )
        dispatcher.onTogglePanel = { [weak panelController] in panelController?.toggle() }
        dispatcher.onFocusThread = { [weak appState] thread in
            guard let appState else { return }
            FocusThread.open(thread, appState: appState)
        }

        let settingsController = SettingsWindowController { [weak preferences, weak presetsStore] in
            guard let preferences, let presetsStore else { return AnyView(EmptyView()) }
            return AnyView(
                SettingsView(
                    hotKeyCenter: hotKeyCenter,
                    presetsStore: presetsStore,
                    preferences: preferences
                ))
        }

        let statusItemController = StatusItemController(
            appState: appState,
            togglePanel: { [weak panelController] in panelController?.toggle() },
            openSettings: { [weak settingsController] in settingsController?.show() }
        )

        ShortcutMap.registerAll(center: hotKeyCenter) { action in
            Task { await dispatcher.perform(action, target: nil) }
        }

        observeConnection(appState: appState, bridge: bridge, reasoningStore: reasoningStore)
        observeWake()
        panelController.show()

        self.preferences = preferences
        self.appState = appState
        self.bridge = bridge
        self.panelController = panelController
        self.statusItemController = statusItemController
        self.settingsController = settingsController
        self.hotKeyCenter = hotKeyCenter
        self.dispatcher = dispatcher
        self.presetsStore = presetsStore
        self.reasoningStore = reasoningStore
    }

    /// Refresh reasoning levels from model/list every time the connection comes up.
    @MainActor
    private func observeConnection(
        appState: AppState,
        bridge: any CodexBridging,
        reasoningStore: ReasoningLevelStore
    ) {
        withObservationTracking {
            if case .connected = appState.connection {
                Task { await reasoningStore.refresh(from: bridge) }
            }
        } onChange: { [weak self, weak appState, weak reasoningStore] in
            Task { @MainActor in
                guard let self, let appState, let reasoningStore, let bridge = self.bridge else { return }
                self.observeConnection(appState: appState, bridge: bridge, reasoningStore: reasoningStore)
            }
        }
    }

    /// Wake from sleep: re-baseline all thread states before trusting anything cached
    /// (FR-015, fixture `wake_reconcile` behavior end-to-end).
    private func observeWake() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let codexBridge = self?.bridge as? CodexBridge else { return }
                try? await codexBridge.reconcileThreads()
            }
        }
    }

    @MainActor
    private static func makeBridge(preferences: Preferences) -> any CodexBridging {
        if ProcessInfo.processInfo.environment["CMP_FIXTURE"] == "1" {
            return FixtureBridge(script: FixtureBridge.demoScript)
        }
        return CodexBridge(codexPathOverride: preferences.codexPathOverride)
    }
}

extension FixtureBridge {
    /// Demo scenario for running the panel without a Codex install (CMP_FIXTURE=1).
    static var demoScript: [Step] {
        let now = Date()
        func thread(_ id: String, _ name: String, _ state: ThreadState) -> AgentThread {
            AgentThread(
                id: id, displayName: name, cwd: nil, state: state,
                lastStateChange: now, pendingApproval: nil, origin: .external)
        }
        var waiting = thread("t3", "api-server", .waiting(.approval(.execCommand)))
        waiting.pendingApproval = PendingApproval(
            requestID: .number(99), kind: .execCommand,
            summary: "Run: swift test", threadID: "t3"
        )
        return [
            Step(.connection(.connected(ServerInfo(userAgent: "fixture", codexHome: "~/.codex")))),
            Step(
                .thread(
                    .snapshot([
                        thread("t1", "webapp", .running),
                        thread("t2", "cli-tool", .complete),
                    ]))),
            Step(after: .seconds(2), .thread(.upsert(waiting))),
            Step(after: .seconds(4), .thread(.upsert(thread("t4", "docs-site", .error(message: "Build failed"))))),
        ]
    }
}
