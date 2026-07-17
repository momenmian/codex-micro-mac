import AppKit
import Observation

/// Menu bar residence (FR-016). The icon mirrors aggregate agent status using the
/// same StateStyle language as the tiles (color + distinct symbol, never color alone),
/// and the menu carries a per-thread status summary.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let appState: AppState
    private let togglePanel: () -> Void
    private let openSettings: () -> Void

    init(appState: AppState, togglePanel: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.appState = appState
        self.togglePanel = togglePanel
        self.openSettings = openSettings
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        let menu = NSMenu()
        menu.addItem(threadSummarySection)
        menu.addItem(.separator())
        let toggleItem = NSMenuItem(title: "Show/Hide Panel", action: #selector(toggleAction), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(settingsAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(
                title: "Quit Codex Micro Panel",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"))
        menu.delegate = self
        statusItem.menu = menu

        observeAggregate()
    }

    /// Placeholder item replaced with live thread rows when the menu opens (FR-016).
    private let threadSummarySection = NSMenuItem(title: "No agent threads", action: nil, keyEquivalent: "")

    @objc private func toggleAction() {
        togglePanel()
    }

    @objc private func settingsAction() {
        openSettings()
    }

    /// Rebuild the thread summary rows each time the menu opens.
    func menuNeedsUpdate(_ menu: NSMenu) {
        // Remove previous summary rows (everything before the first separator).
        while let first = menu.items.first, !first.isSeparatorItem {
            menu.removeItem(first)
        }
        let threads = appState.orderedThreads
        if threads.isEmpty {
            let empty = NSMenuItem(title: "No agent threads", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.insertItem(empty, at: 0)
            return
        }
        for (index, thread) in threads.prefix(8).enumerated() {
            let rowStyle = style(for: thread.state)
            let item = NSMenuItem(
                title: "\(thread.displayName) — \(rowStyle.label)",
                action: nil,
                keyEquivalent: ""
            )
            item.isEnabled = false
            item.image = NSImage(systemSymbolName: rowStyle.systemSymbol, accessibilityDescription: rowStyle.label)
            menu.insertItem(item, at: index)
        }
    }

    private func observeAggregate() {
        withObservationTracking {
            render(severity: appState.aggregate)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeAggregate()
            }
        }
    }

    private func render(severity: AggregateSeverity) {
        let severityStyle = style(for: severity)
        let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            .applying(.init(paletteColors: [NSColor(severityStyle.color)]))
        let image = NSImage(
            systemSymbolName: severityStyle.systemSymbol,
            accessibilityDescription: severityStyle.label
        )?.withSymbolConfiguration(configuration)
        // Colored (non-template) so attention states read at a glance (research R5).
        image?.isTemplate = severity == .idle
        statusItem.button?.image = image
        statusItem.button?.toolTip = "Codex Micro Panel — \(severityStyle.label)"
    }
}
