import AppKit
import Carbon.HIToolbox

/// A global keyboard shortcut: Carbon key code + Carbon modifier mask.
/// Carbon RegisterEventHotKey works while other apps have focus without
/// Accessibility/Input-Monitoring permissions (research R4).
struct KeyCombo: Codable, Equatable, Sendable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    var display: String {
        var parts = ""
        if carbonModifiers & UInt32(controlKey) != 0 { parts += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { parts += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { parts += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { parts += "⌘" }
        return parts + (KeyCombo.keyNames[keyCode] ?? "?")
    }

    init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    init?(event: NSEvent) {
        var carbon: UInt32 = 0
        let flags = event.modifierFlags
        if flags.contains(.control) { carbon |= UInt32(controlKey) }
        if flags.contains(.option) { carbon |= UInt32(optionKey) }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey) }
        if flags.contains(.command) { carbon |= UInt32(cmdKey) }
        guard carbon != 0 else { return nil }  // Bare keys can't be global shortcuts.
        self.init(keyCode: UInt32(event.keyCode), carbonModifiers: carbon)
    }

    static let keyNames: [UInt32: String] = [
        UInt32(kVK_ANSI_A): "A", UInt32(kVK_ANSI_B): "B", UInt32(kVK_ANSI_C): "C",
        UInt32(kVK_ANSI_D): "D", UInt32(kVK_ANSI_E): "E", UInt32(kVK_ANSI_F): "F",
        UInt32(kVK_ANSI_G): "G", UInt32(kVK_ANSI_H): "H", UInt32(kVK_ANSI_I): "I",
        UInt32(kVK_ANSI_J): "J", UInt32(kVK_ANSI_K): "K", UInt32(kVK_ANSI_L): "L",
        UInt32(kVK_ANSI_M): "M", UInt32(kVK_ANSI_N): "N", UInt32(kVK_ANSI_O): "O",
        UInt32(kVK_ANSI_P): "P", UInt32(kVK_ANSI_Q): "Q", UInt32(kVK_ANSI_R): "R",
        UInt32(kVK_ANSI_S): "S", UInt32(kVK_ANSI_T): "T", UInt32(kVK_ANSI_U): "U",
        UInt32(kVK_ANSI_V): "V", UInt32(kVK_ANSI_W): "W", UInt32(kVK_ANSI_X): "X",
        UInt32(kVK_ANSI_Y): "Y", UInt32(kVK_ANSI_Z): "Z",
        UInt32(kVK_ANSI_0): "0", UInt32(kVK_ANSI_1): "1", UInt32(kVK_ANSI_2): "2",
        UInt32(kVK_ANSI_3): "3", UInt32(kVK_ANSI_4): "4", UInt32(kVK_ANSI_5): "5",
        UInt32(kVK_ANSI_6): "6", UInt32(kVK_ANSI_7): "7", UInt32(kVK_ANSI_8): "8",
        UInt32(kVK_ANSI_9): "9",
        UInt32(kVK_Space): "Space", UInt32(kVK_Return): "↩", UInt32(kVK_Escape): "⎋",
        UInt32(kVK_F1): "F1", UInt32(kVK_F2): "F2", UInt32(kVK_F3): "F3",
        UInt32(kVK_F4): "F4", UInt32(kVK_F5): "F5", UInt32(kVK_F6): "F6",
    ]
}

/// Registers global hotkeys and routes presses to handlers. User overrides persist
/// in UserDefaults; reset removes overrides so defaults reapply (FR-009).
@MainActor
final class HotKeyCenter {
    struct Registration {
        var combo: KeyCombo
        var hotKeyRef: EventHotKeyRef?
        var handler: () -> Void
    }

    private var registrations: [String: Registration] = [:]
    private var idsToName: [UInt32: String] = [:]
    private var nextID: UInt32 = 1
    private var eventHandler: EventHandlerRef?
    private let defaults: UserDefaults
    private static let signature: OSType = 0x434D_5031  // "CMP1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        installHandlerIfNeeded()
    }

    /// Registers (or re-registers) a hotkey under a stable name.
    func register(name: String, defaultCombo: KeyCombo, handler: @escaping () -> Void) {
        let combo = storedOverride(for: name) ?? defaultCombo
        unregister(name: name)
        var registration = Registration(combo: combo, hotKeyRef: nil, handler: handler)

        let id = nextID
        nextID += 1
        idsToName[id] = name
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(
            combo.keyCode, combo.carbonModifiers, hotKeyID, GetEventDispatcherTarget(), 0, &ref
        )
        if status == noErr {
            registration.hotKeyRef = ref
        }
        registrations[name] = registration
    }

    /// Applies a user remap immediately and persists it (nil restores the default —
    /// caller re-registers with its default combo).
    func setOverride(_ combo: KeyCombo?, for name: String, defaultCombo: KeyCombo) {
        if let combo, let data = try? JSONEncoder().encode(combo) {
            defaults.set(data, forKey: overrideKey(name))
        } else {
            defaults.removeObject(forKey: overrideKey(name))
        }
        if let handler = registrations[name]?.handler {
            register(name: name, defaultCombo: defaultCombo, handler: handler)
        }
    }

    func combo(for name: String) -> KeyCombo? {
        registrations[name]?.combo
    }

    func storedOverride(for name: String) -> KeyCombo? {
        guard let data = defaults.data(forKey: overrideKey(name)) else { return nil }
        return try? JSONDecoder().decode(KeyCombo.self, from: data)
    }

    func resetAllOverrides(names: [(name: String, defaultCombo: KeyCombo)]) {
        for entry in names {
            setOverride(nil, for: entry.name, defaultCombo: entry.defaultCombo)
        }
    }

    private func unregister(name: String) {
        guard let registration = registrations.removeValue(forKey: name) else { return }
        if let ref = registration.hotKeyRef {
            UnregisterEventHotKey(ref)
        }
    }

    private func overrideKey(_ name: String) -> String { "shortcut.\(name)" }

    private func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return noErr }
            var hotKeyID = EventHotKeyID()
            GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
            )
            let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated {
                center.dispatch(id: hotKeyID.id)
            }
            return noErr
        }
        InstallEventHandler(
            GetEventDispatcherTarget(), callback, 1, &eventType,
            Unmanaged.passUnretained(self).toOpaque(), &eventHandler
        )
    }

    private func dispatch(id: UInt32) {
        guard let name = idsToName[id], let registration = registrations[name] else { return }
        registration.handler()
    }
}
