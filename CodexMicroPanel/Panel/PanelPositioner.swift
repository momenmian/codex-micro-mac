import Foundation

/// Pure panel geometry (contracts/internal-boundaries.md): edge snapping, on-screen
/// clamping, summon-display selection, and restore-with-relocation. No AppKit — fully
/// unit-testable against recorded screen layouts (T040/T041).
struct PanelPositioner: PanelPositioning {
    /// Resting inset from a snapped edge.
    let snapMargin: CGFloat
    /// How close to an edge a drag must end to snap.
    let snapThreshold: CGFloat

    init(snapMargin: CGFloat = 16, snapThreshold: CGFloat = 48) {
        self.snapMargin = snapMargin
        self.snapThreshold = snapThreshold
    }

    func targetFrame(for proposed: CGRect, on display: DisplayLayout) -> CGRect {
        let visible = display.visibleFrame
        var frame = proposed

        // Clamp fully on-screen first (never under the menu bar/notch: visibleFrame
        // already excludes them).
        frame.origin.x = min(max(frame.origin.x, visible.minX), visible.maxX - frame.width)
        frame.origin.y = min(max(frame.origin.y, visible.minY), visible.maxY - frame.height)

        // Snap to whichever edges the frame rests near.
        if frame.minX - visible.minX < snapThreshold {
            frame.origin.x = visible.minX + snapMargin
        } else if visible.maxX - frame.maxX < snapThreshold {
            frame.origin.x = visible.maxX - frame.width - snapMargin
        }
        if frame.minY - visible.minY < snapThreshold {
            frame.origin.y = visible.minY + snapMargin
        } else if visible.maxY - frame.maxY < snapThreshold {
            frame.origin.y = visible.maxY - frame.height - snapMargin
        }
        return frame
    }

    func summonDisplay(in layout: [DisplayLayout]) -> DisplayLayout? {
        layout.first(where: \.isActive) ?? layout.first
    }

    func restoredFrame(persisted: CGRect, displayID: UInt32?, in layout: [DisplayLayout]) -> CGRect? {
        guard !layout.isEmpty else { return nil }

        // Original display still present and the frame still visible there: keep it.
        if let home = layout.first(where: { $0.id == displayID }),
            home.visibleFrame.intersects(persisted)
        {
            return targetFrame(for: persisted, on: home)
        }
        // Any display showing the frame: clamp onto it.
        if let host = layout.first(where: { $0.visibleFrame.intersects(persisted) }) {
            return targetFrame(for: persisted, on: host)
        }
        // Display gone: relocate to the default corner (lower-right) of the active display.
        guard let target = summonDisplay(in: layout) else { return nil }
        return defaultFrame(size: persisted.size, on: target)
    }

    /// Default resting spot: lower-right corner (mirrors a desk pad's natural place).
    func defaultFrame(size: CGSize, on display: DisplayLayout) -> CGRect {
        let visible = display.visibleFrame
        return CGRect(
            x: visible.maxX - size.width - snapMargin,
            y: visible.minY + snapMargin,
            width: size.width,
            height: size.height
        )
    }

    /// Summon placement (FR-006/FR-011): keep the user's position when it's on the
    /// active display; otherwise carry the same relative offset to the active display.
    func summonFrame(current: CGRect, in layout: [DisplayLayout]) -> CGRect? {
        guard let active = summonDisplay(in: layout) else { return nil }
        if active.visibleFrame.intersects(current) {
            return targetFrame(for: current, on: active)
        }
        if let host = layout.first(where: { $0.visibleFrame.intersects(current) }) {
            // Preserve the offset from the lower-right corner across displays.
            let offset = CGPoint(
                x: host.visibleFrame.maxX - current.maxX,
                y: current.minY - host.visibleFrame.minY
            )
            let proposed = CGRect(
                x: active.visibleFrame.maxX - offset.x - current.width,
                y: active.visibleFrame.minY + offset.y,
                width: current.width,
                height: current.height
            )
            return targetFrame(for: proposed, on: active)
        }
        return defaultFrame(size: current.size, on: active)
    }
}
