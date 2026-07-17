import Foundation

/// Locates the `codex` binary (research R8). GUI apps don't inherit shell PATH,
/// so the search order is explicit and deterministic.
struct BinaryDiscovery: Sendable {
    var override: String?
    var pathEnvironment: String?
    var homeDirectory: String
    /// Injectable for tests.
    var isExecutable: @Sendable (String) -> Bool

    static func standard(override: String?) -> BinaryDiscovery {
        BinaryDiscovery(
            override: override,
            pathEnvironment: ProcessInfo.processInfo.environment["PATH"],
            homeDirectory: NSHomeDirectory(),
            isExecutable: { FileManager.default.isExecutableFile(atPath: $0) }
        )
    }

    func locate() -> URL? {
        var candidates: [String] = []
        if let override, !override.isEmpty {
            candidates.append(override)
        }
        candidates.append(contentsOf: [
            "/usr/local/bin/codex",
            "/opt/homebrew/bin/codex",
            "\(homeDirectory)/.local/bin/codex",
            // The Codex desktop app (ships as "ChatGPT") bundles the CLI.
            "/Applications/ChatGPT.app/Contents/Resources/codex",
            "\(homeDirectory)/Applications/ChatGPT.app/Contents/Resources/codex",
        ])
        if let pathEnvironment {
            for component in pathEnvironment.split(separator: ":") where !component.isEmpty {
                candidates.append("\(component)/codex")
            }
        }
        for candidate in candidates where isExecutable(candidate) {
            return URL(fileURLWithPath: candidate)
        }
        return nil
    }
}
