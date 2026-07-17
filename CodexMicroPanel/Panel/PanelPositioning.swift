import Foundation

/// Pure-geometry description of one display, so positioning logic is testable
/// without NSScreen (multi-display, notch, disconnected-display fixtures).
struct DisplayLayout: Equatable, Sendable {
    /// Stable identifier (CGDirectDisplayID on real screens).
    let id: UInt32
    /// Full display bounds in global coordinates.
    let frame: CGRect
    /// Bounds minus menu bar / notch / Dock.
    let visibleFrame: CGRect
    /// Display containing the pointer or focused window.
    let isActive: Bool
}

/// Panel placement rules (contracts/internal-boundaries.md).
protocol PanelPositioning: Sendable {
    /// Snapping + on-screen clamping for a proposed panel origin.
    func targetFrame(for proposed: CGRect, on display: DisplayLayout) -> CGRect
    /// Which display the panel should summon onto.
    func summonDisplay(in layout: [DisplayLayout]) -> DisplayLayout?
    /// Where a persisted frame should be restored, relocating if its display is gone.
    func restoredFrame(persisted: CGRect, displayID: UInt32?, in layout: [DisplayLayout]) -> CGRect?
}
