import AppKit
import SwiftUI

/// Non-activating always-on-top panel (research R3): visible over full-screen apps
/// and every Space, never steals focus from the frontmost app (FR-001, FR-013).
final class FloatingPanel: NSPanel {
    var onEscape: (() -> Void)?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 312, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .utilityWindow
    }

    // Key (for explicit text input only), never main — the host app keeps its focus ring.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

/// Owns the panel window: summon/dismiss, drag snapping, frame + mode persistence,
/// multi-display placement, and display-reconfiguration relocation (FR-011, FR-012).
@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private let panel = FloatingPanel()
    private let preferences: Preferences
    private let positioner = PanelPositioner()
    private let appState: AppState
    private var snapTask: Task<Void, Never>?
    private var hostingController: NSHostingController<AnyView>?

    init(
        appState: AppState,
        preferences: Preferences,
        dispatcher: ActionDispatcher,
        presetsStore: WorkflowPresetsStore,
        reasoningStore: ReasoningLevelStore
    ) {
        self.preferences = preferences
        self.appState = appState
        super.init()

        let root = RootPanelView(
            appState: appState,
            dispatcher: dispatcher,
            presetsStore: presetsStore,
            reasoningStore: reasoningStore
        )
        // fixedSize() pins the content to its exact ideal size; the controller's
        // sizeThatFits(in:) is the one reliable measurement for borderless panels.
        let hostingController = NSHostingController(rootView: AnyView(root.fixedSize()))
        hostingController.sizingOptions = [.preferredContentSize]
        self.hostingController = hostingController
        panel.contentView = hostingController.view
        panel.delegate = self
        panel.onEscape = { [weak self] in self?.hide() }

        appState.panelMode = preferences.panelMode
        observeModeChanges()
        sizeToFit()
        restoreFrame()
        // Re-fit once SwiftUI has done its first real layout pass, then re-clamp.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            self?.sizeToFit()
            self?.restoreFrame()
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    var isVisible: Bool { panel.isVisible }

    func toggle() {
        isVisible ? hide() : show()
    }

    /// Summon on the display where the user is working (FR-011); ≤500 ms budget —
    /// the panel is pre-built, so this is a frame move + order-front.
    func show() {
        sizeToFit()
        if let frame = positioner.summonFrame(current: panel.frame, in: currentLayout()) {
            panel.setFrame(frame, display: false)
        }
        panel.orderFrontRegardless()  // No app activation — focus stays where it is.
    }

    /// The window must always show the whole device: size follows content, never a
    /// persisted frame (only the position is remembered).
    private func sizeToFit() {
        guard let hostingController else { return }
        let size = hostingController.sizeThatFits(in: NSSize(width: 4000, height: 4000))
        guard size.width > 1, size.height > 1, panel.frame.size != size else { return }
        var frame = panel.frame
        frame.origin.y += frame.height - size.height  // Grow downward-up: keep the top edge.
        frame.size = size
        panel.setFrame(frame, display: true)
    }

    func hide() {
        panel.orderOut(nil)
    }

    // MARK: - Geometry plumbing

    /// NSScreen → pure DisplayLayout (the positioner never touches AppKit).
    private func currentLayout() -> [DisplayLayout] {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.map { screen in
            DisplayLayout(
                id: (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0,
                frame: screen.frame,
                visibleFrame: screen.visibleFrame,
                isActive: NSMouseInRect(mouse, screen.frame, false)
            )
        }
    }

    private func restoreFrame() {
        // Only the persisted ORIGIN matters — size always comes from the content,
        // so a saved frame from an older layout can never clip the device.
        let size = panel.frame.size
        if let persisted = preferences.panelFrame,
            let restored = positioner.restoredFrame(
                persisted: CGRect(origin: persisted.origin, size: size),
                displayID: preferences.panelDisplayID,
                in: currentLayout()
            )
        {
            panel.setFrame(restored, display: false)
        } else if let layout = positioner.summonDisplay(in: currentLayout()) {
            panel.setFrame(positioner.defaultFrame(size: size, on: layout), display: false)
        }
    }

    /// Drag ended (debounced): snap near edges, persist position + display.
    nonisolated func windowDidMove(_ notification: Notification) {
        MainActor.assumeIsolated {
            snapTask?.cancel()
            snapTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                self?.snapAndPersist()
            }
        }
    }

    private func snapAndPersist() {
        let layout = currentLayout()
        if let display = layout.first(where: { $0.visibleFrame.intersects(panel.frame) })
            ?? positioner.summonDisplay(in: layout)
        {
            let snapped = positioner.targetFrame(for: panel.frame, on: display)
            if snapped != panel.frame {
                panel.setFrame(snapped, display: true, animate: true)
            }
            preferences.panelFrame = snapped
            preferences.panelDisplayID = display.id
        }
    }

    /// A display was disconnected/rearranged: keep the panel visible somewhere (FR-011).
    @objc private func screensChanged() {
        let layout = currentLayout()
        let stillVisible = layout.contains { $0.visibleFrame.intersects(panel.frame) }
        guard !stillVisible,
            let relocated = positioner.restoredFrame(
                persisted: panel.frame,
                displayID: preferences.panelDisplayID,
                in: layout
            )
        else { return }
        panel.setFrame(relocated, display: true)
        preferences.panelFrame = relocated
    }

    /// Persist compact/expanded across restarts (FR-012, SC-006) and refit the
    /// window whenever the content swaps size — mode change OR connection change
    /// (connecting view → full device face).
    private func observeModeChanges() {
        withObservationTracking {
            preferences.panelMode = appState.panelMode
            _ = appState.connection
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeModeChanges()
                try? await Task.sleep(for: .milliseconds(80))  // Let SwiftUI lay out first.
                self?.sizeToFit()
            }
        }
    }
}
