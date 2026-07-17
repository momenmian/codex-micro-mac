import Foundation
import Observation

/// The reasoning-effort dial's state (FR-007): levels come from model/list at connect,
/// fall back to the last known set while disconnected, and the selection applies to
/// subsequently started tasks.
@MainActor
@Observable
final class ReasoningLevelStore {
    static let fallbackLevels = ["low", "medium", "high"]

    private let preferences: Preferences
    private(set) var available: [String]
    var selected: String {
        didSet { preferences.reasoningLevel = selected }
    }

    init(preferences: Preferences) {
        self.preferences = preferences
        let known = preferences.reasoningLevelsAvailable
        let levels = known.isEmpty ? Self.fallbackLevels : known
        let stored = preferences.reasoningLevel
        available = levels
        if let stored, levels.contains(stored) {
            selected = stored
        } else {
            selected = levels[levels.count / 2]
        }
    }

    /// Refresh from model/list after (re)connect; keeps the selection when possible.
    func refresh(from bridge: any CodexBridging) async {
        guard let levels = try? await bridge.availableReasoningLevels(), !levels.isEmpty else { return }
        available = levels
        preferences.reasoningLevelsAvailable = levels
        if !levels.contains(selected) {
            selected = levels[levels.count / 2]
        }
    }

    /// Dial stepping (keyboard parity: the dial is adjustable without a pointer).
    func step(_ delta: Int) {
        guard let index = available.firstIndex(of: selected) else { return }
        let next = min(max(index + delta, 0), available.count - 1)
        selected = available[next]
    }

    /// Knob click: advance to the next level, wrapping like turning the dial.
    func cycle() {
        guard let index = available.firstIndex(of: selected), !available.isEmpty else { return }
        selected = available[(index + 1) % available.count]
    }
}
