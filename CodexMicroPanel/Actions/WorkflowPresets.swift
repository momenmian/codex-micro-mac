import Foundation
import Observation

/// Editable workflow presets (FR-008): debug/refactor/review ship built-in — the
/// software joystick directions — plus user-defined ones. Reset restores the factory
/// set. Persisted via Preferences as Codable.
@MainActor
@Observable
final class WorkflowPresetsStore {
    // Stable ids so edits to built-ins survive persistence round-trips.
    static let builtIns: [WorkflowPreset] = [
        WorkflowPreset(
            id: UUID(uuidString: "9B7E2D01-0000-4000-8000-000000000001")!,
            name: "Debug",
            instruction: "Investigate the most recent failure or error in this project and fix it.",
            builtIn: true
        ),
        WorkflowPreset(
            id: UUID(uuidString: "9B7E2D01-0000-4000-8000-000000000002")!,
            name: "Refactor",
            instruction:
                "Refactor the code you most recently touched for clarity and simplicity, keeping behavior identical.",
            builtIn: true
        ),
        WorkflowPreset(
            id: UUID(uuidString: "9B7E2D01-0000-4000-8000-000000000003")!,
            name: "Review",
            instruction: "Review the current diff for correctness bugs and risky changes; report findings.",
            builtIn: true
        ),
    ]

    private let preferences: Preferences
    private(set) var presets: [WorkflowPreset]

    init(preferences: Preferences) {
        self.preferences = preferences
        presets = preferences.workflowPresets ?? Self.builtIns
    }

    func preset(id: UUID) -> WorkflowPreset? {
        presets.first { $0.id == id }
    }

    /// Adds or updates; invalid presets are rejected (data-model validation).
    @discardableResult
    func save(_ preset: WorkflowPreset) -> Bool {
        guard preset.isValid else { return false }
        if let index = presets.firstIndex(where: { $0.id == preset.id }) {
            presets[index] = preset
        } else {
            presets.append(preset)
        }
        persist()
        return true
    }

    /// Built-ins can be edited but not removed; reset brings them back anyway.
    func delete(id: UUID) {
        presets.removeAll { $0.id == id && !$0.builtIn }
        persist()
    }

    func resetToDefaults() {
        presets = Self.builtIns
        persist()
    }

    private func persist() {
        preferences.workflowPresets = presets
    }
}
