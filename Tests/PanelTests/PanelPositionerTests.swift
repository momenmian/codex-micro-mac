import Foundation
import Testing

@testable import CodexMicroPanel

/// Pure-geometry positioning rules against recorded screen layouts (T040):
/// snapping, clamping, notch/menu-bar avoidance, summon selection, relocation.
@Suite("PanelPositioner")
struct PanelPositionerTests {
    private let positioner = PanelPositioner(snapMargin: 16, snapThreshold: 48)

    /// A 16" MacBook Pro-ish display: menu bar + notch excluded from visibleFrame.
    private let builtIn = DisplayLayout(
        id: 1,
        frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
        visibleFrame: CGRect(x: 0, y: 0, width: 1728, height: 1079),  // 38 pt menu bar/notch
        isActive: true
    )
    /// External display to the right.
    private let external = DisplayLayout(
        id: 2,
        frame: CGRect(x: 1728, y: 0, width: 2560, height: 1440),
        visibleFrame: CGRect(x: 1728, y: 0, width: 2560, height: 1415),
        isActive: false
    )
    private let panelSize = CGSize(width: 312, height: 200)

    @Test("Snaps to edges when released nearby, with the resting margin")
    func snapping() {
        let nearLeft = CGRect(origin: CGPoint(x: 20, y: 400), size: panelSize)
        #expect(abs(positioner.targetFrame(for: nearLeft, on: builtIn).origin.x - 16) < 0.5)

        let nearRight = CGRect(origin: CGPoint(x: 1386, y: 400), size: panelSize)
        #expect(abs(positioner.targetFrame(for: nearRight, on: builtIn).maxX - 1712) < 0.5)

        let nearBottom = CGRect(origin: CGPoint(x: 600, y: 10), size: panelSize)
        #expect(abs(positioner.targetFrame(for: nearBottom, on: builtIn).origin.y - 16) < 0.5)

        let center = CGRect(origin: CGPoint(x: 700, y: 450), size: panelSize)
        #expect(positioner.targetFrame(for: center, on: builtIn) == center)  // No snap mid-screen.
    }

    @Test("Clamps fully on-screen; never under the menu bar/notch")
    func clamping() {
        let offTop = CGRect(origin: CGPoint(x: 700, y: 1200), size: panelSize)
        let clamped = positioner.targetFrame(for: offTop, on: builtIn)
        #expect(clamped.maxY <= builtIn.visibleFrame.maxY)

        let offLeft = CGRect(origin: CGPoint(x: -200, y: 400), size: panelSize)
        #expect(positioner.targetFrame(for: offLeft, on: builtIn).minX >= builtIn.visibleFrame.minX)
    }

    @Test("Summons onto the active display")
    func summonSelection() {
        #expect(positioner.summonDisplay(in: [builtIn, external])?.id == 1)
        var activeExternal = external
        activeExternal = DisplayLayout(
            id: 2, frame: external.frame, visibleFrame: external.visibleFrame, isActive: true)
        var inactiveBuiltIn = builtIn
        inactiveBuiltIn = DisplayLayout(
            id: 1, frame: builtIn.frame, visibleFrame: builtIn.visibleFrame, isActive: false)
        #expect(positioner.summonDisplay(in: [inactiveBuiltIn, activeExternal])?.id == 2)
        #expect(positioner.summonDisplay(in: []) == nil)
    }

    @Test("Restores to the same display when possible")
    func restoreSameDisplay() {
        let persisted = CGRect(origin: CGPoint(x: 2000, y: 300), size: panelSize)
        let restored = positioner.restoredFrame(persisted: persisted, displayID: 2, in: [builtIn, external])
        #expect(restored == persisted)
    }

    @Test("Disconnected display: relocates to the active display's default corner")
    func relocation() {
        let persisted = CGRect(origin: CGPoint(x: 2000, y: 300), size: panelSize)  // Was on external.
        let restored = positioner.restoredFrame(persisted: persisted, displayID: 2, in: [builtIn])
        let expected = positioner.defaultFrame(size: panelSize, on: builtIn)
        #expect(restored == expected)
        #expect(builtIn.visibleFrame.contains(restored ?? .zero))
    }

    @Test("Summon carries the relative corner offset across displays")
    func summonAcrossDisplays() {
        // Panel resting at external's lower-right corner; summon while built-in is active.
        let onExternal = positioner.defaultFrame(size: panelSize, on: external)
        let summoned = positioner.summonFrame(current: onExternal, in: [builtIn, external])
        #expect(summoned == positioner.defaultFrame(size: panelSize, on: builtIn))
    }

    @Test("Empty layout yields nil, never a crash")
    func emptyLayout() {
        #expect(positioner.restoredFrame(persisted: .zero, displayID: nil, in: []) == nil)
        #expect(positioner.summonFrame(current: .zero, in: []) == nil)
    }
}
