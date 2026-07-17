import SwiftUI

/// Compact mode (FR-012): a slim slice of the device — a white capsule with one
/// glowing switch dot per thread, expandable with one click.
struct CompactStripView: View {
    let appState: AppState
    var onExpand: () -> Void = {}

    private static let maxIndicators = 8

    var body: some View {
        HStack(spacing: 8) {
            if appState.orderedThreads.isEmpty {
                Image(systemName: "square.grid.3x3")
                    .font(.caption)
                    .foregroundStyle(.black.opacity(0.35))
                    .accessibilityLabel("No agent threads")
            } else {
                ForEach(appState.orderedThreads.prefix(Self.maxIndicators)) { thread in
                    let dotStyle = style(for: thread.state)
                    Circle()
                        .fill(dotStyle.isLit ? dotStyle.color : DeviceChrome.stemIdle.opacity(0.4))
                        .frame(width: 11, height: 11)
                        .shadow(color: dotStyle.color.opacity(dotStyle.isLit ? 0.7 : 0), radius: 4)
                        .symbolEffect(.pulse, options: .repeating, isActive: dotStyle.motion == .pulse)
                        .help("\(thread.displayName) — \(dotStyle.label)")
                        .accessibilityLabel("\(thread.displayName), \(dotStyle.label)")
                }
                if appState.orderedThreads.count > Self.maxIndicators {
                    Text("+\(appState.orderedThreads.count - Self.maxIndicators)")
                        .font(.caption2)
                        .foregroundStyle(.black.opacity(0.45))
                }
            }
            Button(action: onExpand) {
                Image(systemName: "chevron.up.circle")
                    .font(.caption)
                    .foregroundStyle(.black.opacity(0.45))
            }
            .buttonStyle(.plain)
            .help("Expand panel")
            .accessibilityLabel("Expand panel")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            Capsule()
                .fill(DeviceChrome.shell)
                .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
        )
    }
}
