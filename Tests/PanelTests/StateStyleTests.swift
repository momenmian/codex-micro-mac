import Foundation
import Testing

@testable import CodexMicroPanel

/// Constitution III: one visual language; states never differ by color alone (T007).
@Suite("StateStyle")
struct StateStyleTests {
    private let allStates: [ThreadState] = [
        .running,
        .waiting(.approval(.execCommand)),
        .waiting(.approval(.applyPatch)),
        .waiting(.feedback),
        .complete,
        .error(message: "x"),
        .stale,
    ]

    @Test("Every state pair differs by symbol or motion, not color alone")
    func distinctBeyondColor() {
        for (index, first) in allStates.enumerated() {
            for second in allStates.dropFirst(index + 1) {
                let styleA = style(for: first)
                let styleB = style(for: second)
                let sameMeaning = first.tileRank == second.tileRank
                if !sameMeaning {
                    #expect(
                        styleA.systemSymbol != styleB.systemSymbol || styleA.motion != styleB.motion,
                        "\(first) vs \(second) must differ by symbol or motion"
                    )
                }
            }
        }
    }

    @Test("Attention states pulse (FR-004)")
    func attentionMotion() {
        #expect(style(for: .waiting(.feedback)).motion == .pulse)
        #expect(style(for: .waiting(.approval(.execCommand))).motion == .pulse)
        #expect(style(for: .error(message: "x")).motion == .pulse)
        #expect(style(for: ThreadState.running).motion == .none)
        #expect(style(for: ThreadState.complete).motion == .none)
        #expect(style(for: ThreadState.stale).motion == .none)
    }

    @Test("Every state has a non-empty accessibility label")
    func labels() {
        for state in allStates {
            #expect(!style(for: state).label.isEmpty)
        }
    }

    @Test("Aggregate severity derivation: error > waiting > running > idle")
    func aggregate() {
        let now = Date()
        func thread(_ id: String, _ state: ThreadState) -> AgentThread {
            AgentThread(
                id: id, displayName: id, cwd: nil, state: state,
                lastStateChange: now, pendingApproval: nil, origin: .external)
        }
        let info = ServerInfo(userAgent: "t", codexHome: "")
        #expect(AggregateSeverity.derive(connection: .disconnected, threads: []) == .disconnected)
        #expect(AggregateSeverity.derive(connection: .connected(info), threads: []) == .idle)
        #expect(
            AggregateSeverity.derive(
                connection: .connected(info),
                threads: [thread("a", .running), thread("b", .waiting(.feedback)), thread("c", .error(message: "x"))]
            ) == .error)
        #expect(
            AggregateSeverity.derive(
                connection: .connected(info),
                threads: [thread("a", .running), thread("b", .waiting(.feedback))]
            ) == .waiting)
        #expect(
            AggregateSeverity.derive(
                connection: .connected(info),
                threads: [thread("a", .running), thread("b", .complete)]
            ) == .running)
    }
}
