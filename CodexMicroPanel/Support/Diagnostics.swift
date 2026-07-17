import Foundation
import os

/// Local-only logging (FR-017): unified logging via os.Logger — bounded by the
/// system, never written to the network, inspectable with Console.app.
enum Diagnostics {
    private static let logger = Logger(subsystem: "dev.codexmicromac.CodexMicroPanel", category: "app")

    static func log(_ message: String) {
        logger.info("\(message, privacy: .public)")
    }

    static func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
    }
}
