import Carbon.HIToolbox
import Foundation

/// Every remappable global shortcut — the factory layout mirrors the hardware's
/// defaults; overrides persist and reset via HotKeyCenter (FR-009, FR-010).
enum ShortcutName: String, CaseIterable, Sendable {
    case togglePanel
    case approve
    case reject
    case newTask
    case stopThread
    case toggleMode

    var title: String {
        switch self {
        case .togglePanel: "Show/Hide Panel"
        case .approve: "Approve Request"
        case .reject: "Reject Request"
        case .newTask: "New Task"
        case .stopThread: "Stop Thread"
        case .toggleMode: "Compact/Expanded"
        }
    }

    var defaultCombo: KeyCombo {
        let controlOption = UInt32(controlKey) | UInt32(optionKey)
        return switch self {
        case .togglePanel: KeyCombo(keyCode: UInt32(kVK_ANSI_C), carbonModifiers: controlOption)
        case .approve: KeyCombo(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: controlOption)
        case .reject: KeyCombo(keyCode: UInt32(kVK_ANSI_R), carbonModifiers: controlOption)
        case .newTask: KeyCombo(keyCode: UInt32(kVK_ANSI_N), carbonModifiers: controlOption)
        case .stopThread: KeyCombo(keyCode: UInt32(kVK_ANSI_S), carbonModifiers: controlOption)
        case .toggleMode: KeyCombo(keyCode: UInt32(kVK_ANSI_M), carbonModifiers: controlOption)
        }
    }

    /// The ControlAction this shortcut triggers (keyboard parity, Constitution III).
    var action: ControlAction {
        switch self {
        case .togglePanel: .togglePanel
        case .approve: .approve
        case .reject: .reject
        case .newTask: .newTask
        case .stopThread: .stopThread
        case .toggleMode: .toggleMode
        }
    }
}

@MainActor
enum ShortcutMap {
    /// Binds every shortcut to the single action dispatcher.
    static func registerAll(center: HotKeyCenter, dispatch: @escaping (ControlAction) -> Void) {
        for name in ShortcutName.allCases {
            center.register(name: name.rawValue, defaultCombo: name.defaultCombo) {
                dispatch(name.action)
            }
        }
    }

    static func resetAllToDefaults(center: HotKeyCenter) {
        center.resetAllOverrides(names: ShortcutName.allCases.map { ($0.rawValue, $0.defaultCombo) })
    }
}
