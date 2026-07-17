import Foundation
import Testing

@testable import CodexMicroPanel

/// Preferences round-trips (T011).
@Suite("Preferences", .serialized)
@MainActor
struct PreferencesTests {
    private func makePreferences() -> (Preferences, UserDefaults) {
        let suite = "test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (Preferences(defaults: defaults), defaults)
    }

    @Test("Schema version is stamped on first run")
    func schemaStamp() {
        let (_, defaults) = makePreferences()
        #expect(defaults.integer(forKey: "preferencesSchemaVersion") == Preferences.schemaVersion)
    }

    @Test("Panel frame, display and mode round-trip")
    func panelPersistence() {
        let (preferences, _) = makePreferences()
        #expect(preferences.panelFrame == nil)
        #expect(preferences.panelMode == .expanded)
        let frame = CGRect(x: 100, y: 200, width: 312, height: 240)
        preferences.panelFrame = frame
        preferences.panelDisplayID = 42
        preferences.panelMode = .compact
        #expect(preferences.panelFrame == frame)
        #expect(preferences.panelDisplayID == 42)
        #expect(preferences.panelMode == .compact)
    }

    @Test("Workflow presets round-trip as Codable")
    func presetsPersistence() {
        let (preferences, _) = makePreferences()
        #expect(preferences.workflowPresets == nil)
        let presets = [
            WorkflowPreset(id: UUID(), name: "Debug", instruction: "Debug the failing test", builtIn: true),
            WorkflowPreset(id: UUID(), name: "Mine", instruction: "Do my thing", builtIn: false),
        ]
        preferences.workflowPresets = presets
        #expect(preferences.workflowPresets == presets)
    }

    @Test("Preset validation: name 1–40 chars, non-empty instruction")
    func presetValidation() {
        let valid = WorkflowPreset(id: UUID(), name: "Debug", instruction: "x", builtIn: false)
        #expect(valid.isValid)
        #expect(!WorkflowPreset(id: UUID(), name: "", instruction: "x", builtIn: false).isValid)
        #expect(
            !WorkflowPreset(id: UUID(), name: String(repeating: "a", count: 41), instruction: "x", builtIn: false)
                .isValid)
        #expect(!WorkflowPreset(id: UUID(), name: "ok", instruction: "   ", builtIn: false).isValid)
    }

    @Test("Reasoning level and codex path override round-trip")
    func miscPersistence() {
        let (preferences, _) = makePreferences()
        preferences.reasoningLevel = "high"
        preferences.reasoningLevelsAvailable = ["low", "medium", "high"]
        preferences.codexPathOverride = "/custom/codex"
        #expect(preferences.reasoningLevel == "high")
        #expect(preferences.reasoningLevelsAvailable == ["low", "medium", "high"])
        #expect(preferences.codexPathOverride == "/custom/codex")
    }
}
