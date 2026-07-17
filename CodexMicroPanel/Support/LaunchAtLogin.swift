import Foundation
import ServiceManagement

/// Launch-at-login via SMAppService (research R6). Only meaningful inside a real
/// .app bundle; degrades gracefully under `swift run`.
@MainActor
enum LaunchAtLogin {
    static var isSupported: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app")
    }

    static var isEnabled: Bool {
        guard isSupported else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    static func set(_ enabled: Bool) {
        guard isSupported else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            Diagnostics.log("LaunchAtLogin change failed: \(error.localizedDescription)")
        }
    }
}
