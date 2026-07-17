import AppKit
import Testing

@testable import CodexMicroPanel

/// FR-013 regression guard (T045 adapted: window-config assertions in lieu of XCUITest —
/// no Xcode on this machine). These properties are exactly what prevents focus stealing
/// and guarantees all-Spaces/full-screen visibility; changing any of them is a bug.
@Suite("FloatingPanel configuration")
@MainActor
struct FocusStealTests {
    @Test("Panel is non-activating, never main, key only if needed")
    func focusConfiguration() {
        _ = NSApplication.shared  // Window creation needs the app object in headless runs.
        let panel = FloatingPanel()
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.canBecomeMain == false)
        #expect(panel.canBecomeKey == true)  // Explicit text input only.
        #expect(panel.becomesKeyOnlyIfNeeded == true)
        #expect(panel.hidesOnDeactivate == false)
    }

    @Test("Panel floats above windows but below system dialogs, on every Space")
    func layeringConfiguration() {
        _ = NSApplication.shared
        let panel = FloatingPanel()
        #expect(panel.level == .statusBar)
        // .statusBar stays under system alert/dialog levels (FR-013: never blocks them).
        #expect(panel.level.rawValue < NSWindow.Level.screenSaver.rawValue)
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(panel.isFloatingPanel)
        #expect(panel.isMovableByWindowBackground)
    }
}
