import Foundation
import Testing

@testable import CodexMicroPanel

/// Preset store rules and reasoning level persistence (T034).
@Suite("WorkflowPresets")
@MainActor
struct WorkflowPresetsTests {
    private func makePreferences() -> Preferences {
        let suite = "test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return Preferences(defaults: defaults)
    }

    @Test("Built-ins ship by default: debug, refactor, review")
    func builtIns() {
        let store = WorkflowPresetsStore(preferences: makePreferences())
        #expect(store.presets.map(\.name) == ["Debug", "Refactor", "Review"])
        #expect(store.presets.allSatisfy { $0.builtIn })
    }

    @Test("Edits persist; invalid presets are rejected")
    func editing() {
        let preferences = makePreferences()
        let store = WorkflowPresetsStore(preferences: preferences)
        var debug = store.presets[0]
        debug.instruction = "My custom debug flow"
        #expect(store.save(debug))
        // A fresh store from the same preferences sees the edit.
        #expect(WorkflowPresetsStore(preferences: preferences).presets[0].instruction == "My custom debug flow")

        var invalid = debug
        invalid.name = ""
        #expect(!store.save(invalid))
    }

    @Test("Custom presets can be added and deleted; built-ins can't be deleted")
    func addDelete() {
        let store = WorkflowPresetsStore(preferences: makePreferences())
        let custom = WorkflowPreset(id: UUID(), name: "Mine", instruction: "Do it", builtIn: false)
        #expect(store.save(custom))
        #expect(store.presets.count == 4)
        store.delete(id: custom.id)
        #expect(store.presets.count == 3)
        store.delete(id: store.presets[0].id)  // built-in
        #expect(store.presets.count == 3)
    }

    @Test("Reset restores the factory set")
    func reset() {
        let store = WorkflowPresetsStore(preferences: makePreferences())
        _ = store.save(WorkflowPreset(id: UUID(), name: "Mine", instruction: "Do it", builtIn: false))
        var debug = store.presets[0]
        debug.name = "Renamed"
        _ = store.save(debug)
        store.resetToDefaults()
        #expect(store.presets == WorkflowPresetsStore.builtIns)
    }

    @Test("Reasoning store: persists selection, steps within bounds, falls back")
    func reasoning() async {
        let preferences = makePreferences()
        let store = ReasoningLevelStore(preferences: preferences)
        #expect(store.available == ReasoningLevelStore.fallbackLevels)
        #expect(store.selected == "medium")

        store.step(1)
        #expect(store.selected == "high")
        store.step(5)
        #expect(store.selected == "high")  // Clamped at the top.

        // Refresh from a bridge updates the available set and persists it.
        let bridge = FixtureBridge()
        await store.refresh(from: bridge)
        #expect(store.available == ["low", "medium", "high"])
        // A fresh store restores the persisted selection.
        #expect(ReasoningLevelStore(preferences: preferences).selected == "high")
    }
}
