import SwiftUI

/// The single source of truth for how a ThreadState looks, everywhere.
/// Tiles, the compact strip, and the menu bar icon MUST consume this mapping;
/// defining a second state→visual mapping anywhere is a review-blocking violation
/// (Constitution III). Every state differs by symbol or motion, never color alone.
///
/// Colors follow the Codex Micro hardware's Agent Key language
/// (openai.com/supply/co-lab/work-louder): white idle, green unread/done,
/// blue thinking, peach needs-you, red error.
enum HardwarePalette {
    static let idle = Color(red: 1.0, green: 1.0, blue: 1.0)
    static let unread = Color(red: 0.68, green: 0.91, blue: 0.64)  // done / unread chat
    static let thinking = Color(red: 0.63, green: 0.78, blue: 0.96)
    static let attention = Color(red: 0.96, green: 0.80, blue: 0.68)  // approval / question
    static let error = Color(red: 0.93, green: 0.52, blue: 0.51)
    /// Panel chrome (matches the co-lab page's near-black canvas).
    static let panelBackground = Color(red: 0.05, green: 0.05, blue: 0.06)
    static let keycapWhite = Color(red: 0.96, green: 0.96, blue: 0.95)
}

struct StateStyle: Equatable {
    enum Motion: Equatable {
        case none
        case pulse
    }

    let color: Color
    let systemSymbol: String
    let motion: Motion
    /// VoiceOver / tooltip wording.
    let label: String
    /// Keycap glow intensity: idle/unknown keys sit dim, live states light up.
    let isLit: Bool
}

func style(for state: ThreadState) -> StateStyle {
    switch state {
    case .running:
        StateStyle(
            color: HardwarePalette.thinking, systemSymbol: "circle.hexagongrid.circle",
            motion: .none, label: "Thinking", isLit: true)
    case .waiting(.approval):
        StateStyle(
            color: HardwarePalette.attention, systemSymbol: "hand.raised.circle.fill",
            motion: .pulse, label: "Needs approval", isLit: true)
    case .waiting(.feedback):
        StateStyle(
            color: HardwarePalette.attention, systemSymbol: "questionmark.circle.fill",
            motion: .pulse, label: "Has a question", isLit: true)
    case .complete:
        StateStyle(
            color: HardwarePalette.unread, systemSymbol: "checkmark.circle.fill",
            motion: .none, label: "Done — unread", isLit: true)
    case .error:
        StateStyle(
            color: HardwarePalette.error, systemSymbol: "exclamationmark.triangle.fill",
            motion: .pulse, label: "Error", isLit: true)
    case .stale:
        StateStyle(
            color: HardwarePalette.idle, systemSymbol: "circle.dotted",
            motion: .none, label: "Status unknown", isLit: false)
    }
}

/// Menu bar aggregate uses the same language (color + distinct symbol shape).
func style(for severity: AggregateSeverity) -> StateStyle {
    switch severity {
    case .disconnected:
        StateStyle(
            color: .gray, systemSymbol: "bolt.slash.circle",
            motion: .none, label: "Codex disconnected", isLit: false)
    case .error:
        StateStyle(
            color: HardwarePalette.error, systemSymbol: "exclamationmark.triangle.fill",
            motion: .pulse, label: "Agent error", isLit: true)
    case .waiting:
        StateStyle(
            color: HardwarePalette.attention, systemSymbol: "hand.raised.circle.fill",
            motion: .pulse, label: "Agent needs you", isLit: true)
    case .running:
        StateStyle(
            color: HardwarePalette.thinking, systemSymbol: "circle.hexagongrid.circle",
            motion: .none, label: "Agents thinking", isLit: true)
    case .idle:
        StateStyle(
            color: HardwarePalette.idle, systemSymbol: "square.grid.3x3",
            motion: .none, label: "Idle", isLit: false)
    }
}
