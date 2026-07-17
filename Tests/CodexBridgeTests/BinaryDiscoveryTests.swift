import Foundation
import Testing

@testable import CodexMicroPanel

/// Deterministic codex binary search order (T016, research R8).
@Suite("BinaryDiscovery")
struct BinaryDiscoveryTests {
    private func discovery(
        override: String? = nil,
        path: String? = nil,
        executables: Set<String>
    ) -> BinaryDiscovery {
        BinaryDiscovery(
            override: override,
            pathEnvironment: path,
            homeDirectory: "/Users/test",
            isExecutable: { executables.contains($0) }
        )
    }

    @Test("Configured override wins over everything")
    func overrideWins() {
        let found = discovery(
            override: "/custom/codex",
            executables: ["/custom/codex", "/usr/local/bin/codex"]
        ).locate()
        #expect(found?.path == "/custom/codex")
    }

    @Test("Search order: /usr/local/bin → /opt/homebrew/bin → ~/.local/bin → PATH")
    func searchOrder() {
        #expect(
            discovery(executables: ["/usr/local/bin/codex", "/opt/homebrew/bin/codex"])
                .locate()?.path == "/usr/local/bin/codex")
        #expect(
            discovery(executables: ["/opt/homebrew/bin/codex", "/Users/test/.local/bin/codex"])
                .locate()?.path == "/opt/homebrew/bin/codex")
        #expect(
            discovery(executables: ["/Users/test/.local/bin/codex"])
                .locate()?.path == "/Users/test/.local/bin/codex")
        #expect(
            discovery(path: "/somewhere/bin:/elsewhere", executables: ["/somewhere/bin/codex"])
                .locate()?.path == "/somewhere/bin/codex")
    }

    @Test("Nothing executable → nil (drives the notInstalled designed state)")
    func notFound() {
        #expect(discovery(path: "/usr/bin", executables: []).locate() == nil)
    }
}
