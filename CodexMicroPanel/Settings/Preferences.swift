import Foundation

/// A named, user-editable instruction template (data-model.md: WorkflowPreset).
struct WorkflowPreset: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var instruction: String
    var builtIn: Bool

    var isValid: Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedInstruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        return (1...40).contains(trimmedName.count) && !trimmedInstruction.isEmpty
    }
}

enum PanelMode: String, Codable, Sendable {
    case compact
    case expanded
}

/// UserDefaults-backed preferences, schema-versioned (data-model.md: Preferences).
@MainActor
final class Preferences {
    static let schemaVersion = 1

    private let defaults: UserDefaults
    private enum Key {
        static let schemaVersion = "preferencesSchemaVersion"
        static let panelFrame = "panelFrame"
        static let panelDisplayID = "panelDisplayID"
        static let panelMode = "panelMode"
        static let workflowPresets = "workflowPresets"
        static let reasoningLevel = "reasoningLevel"
        static let reasoningLevelsAvailable = "reasoningLevelsAvailable"
        static let codexPathOverride = "codexPathOverride"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        migrateIfNeeded()
    }

    private func migrateIfNeeded() {
        let stored = defaults.integer(forKey: Key.schemaVersion)
        guard stored < Self.schemaVersion else { return }
        // v0 → v1: nothing to migrate; stamp the version.
        defaults.set(Self.schemaVersion, forKey: Key.schemaVersion)
    }

    var panelFrame: CGRect? {
        get {
            guard let string = defaults.string(forKey: Key.panelFrame) else { return nil }
            let rect = NSRectFromString(string)
            return rect == .zero ? nil : rect
        }
        set {
            if let newValue {
                defaults.set(NSStringFromRect(newValue), forKey: Key.panelFrame)
            } else {
                defaults.removeObject(forKey: Key.panelFrame)
            }
        }
    }

    var panelDisplayID: UInt32? {
        get {
            let value = defaults.integer(forKey: Key.panelDisplayID)
            return value == 0 ? nil : UInt32(value)
        }
        set { defaults.set(newValue.map(Int.init) ?? 0, forKey: Key.panelDisplayID) }
    }

    var panelMode: PanelMode {
        get { defaults.string(forKey: Key.panelMode).flatMap(PanelMode.init(rawValue:)) ?? .expanded }
        set { defaults.set(newValue.rawValue, forKey: Key.panelMode) }
    }

    var workflowPresets: [WorkflowPreset]? {
        get {
            guard let data = defaults.data(forKey: Key.workflowPresets) else { return nil }
            return try? JSONDecoder().decode([WorkflowPreset].self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Key.workflowPresets)
            } else {
                defaults.removeObject(forKey: Key.workflowPresets)
            }
        }
    }

    var reasoningLevel: String? {
        get { defaults.string(forKey: Key.reasoningLevel) }
        set { defaults.set(newValue, forKey: Key.reasoningLevel) }
    }

    /// Last known levels from model/list, kept as fallback while disconnected.
    var reasoningLevelsAvailable: [String] {
        get { defaults.stringArray(forKey: Key.reasoningLevelsAvailable) ?? [] }
        set { defaults.set(newValue, forKey: Key.reasoningLevelsAvailable) }
    }

    var codexPathOverride: String? {
        get { defaults.string(forKey: Key.codexPathOverride) }
        set { defaults.set(newValue, forKey: Key.codexPathOverride) }
    }
}
