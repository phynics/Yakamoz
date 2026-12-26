import Foundation
import Testing
@testable import YakamozNetwork

/// Starts its own Node on the broker of the harness, in a namespace of its own, and kills it.
@Suite("Live Node crash", .timeLimit(.minutes(2)), .enabled(if: HarnessNode.isAvailable))
@MainActor
struct NodeCrashLiveTests {
    private let namespace = "yakamoz-crash"
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("yakamoz-crash-\(UUID().uuidString)")

    private func writeConfig() throws {
        let environment = ProcessInfo.processInfo.environment
        let original = try String(contentsOfFile: #require(environment["YAKAMOZ_E2E_CONFIG"]), encoding: .utf8)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let config = original
            .replacingOccurrences(of: "yakamoz-e2e", with: namespace)
            // Two Runtimes must not share the state file of the fixture agent.
            .replacingOccurrences(of: "/agent-a", with: "/crash-agent-a")
        try config.write(to: folder.appendingPathComponent("config.json"), atomically: true, encoding: .utf8)
    }

    private func startNode() throws -> Process {
        let environment = ProcessInfo.processInfo.environment
        let process = Process()
        process.executableURL = URL(fileURLWithPath: try #require(environment["YAKAMOZ_E2E_GNOSTIC"]))
        process.arguments = ["serve", "--config", folder.appendingPathComponent("config.json").path]
        process.environment = environment.merging(["GNOSTIC_STATE_HOME": folder.appendingPathComponent("state").path]) { $1 }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        return process
    }

    @Test func `a Turn that a crash cut off ends as unknown, and the Timeline works again`() async throws {
        try writeConfig()
        var node = try startNode()
        defer {
            node.terminate()
            try? FileManager.default.removeItem(at: folder)
        }
        let transport = LiveGnosticClientTransport()
        let session = NetworkClientSession(
            configuration: .init(
                transport: HarnessNode.transport, host: "127.0.0.1", port: HarnessNode.port ?? 0, namespace: namespace, identity: "crash", isEnabled: true
            ),
            transport: transport
        )
        await session.start()
        let id = HarnessNode.fixtureTimelineID
        try await eventually("the Timeline", limit: .seconds(30)) { session.timeline(id: id) != nil }
        let key = try #require(session.timeline(id: id)?.key)
        session.openSession(key)

        let model = NetworkTimelineModel(timelineID: id, transport: transport)
        await model.refresh()
        model.send("[fixture:wait]")
        try await Task.sleep(for: .seconds(2))
        #expect(model.turns.last?.phase == .running)

        kill(node.processIdentifier, SIGKILL)
        node.waitUntilExit()
        node = try startNode()

        try await eventually("the end", limit: .seconds(60)) { !model.isBusy }
        // Zenoh keeps the old provider for about 45 s. While both advertise the same
        // Timeline, Gnostic rejects a read as ambiguous. The chat refreshes on key change.
        try await eventually("the new key", limit: .seconds(60)) { session.currentKey(for: key) != key }
        await model.refresh()
        #expect(model.turns.map(\.phase) == [.ended(.insertionUnknown)])

        model.send("again")
        try await eventually("the second Turn", limit: .seconds(30)) { model.turns.last?.phase == .ended(.completed) }
        #expect(model.turns.count == 2)
        await session.stop()
    }
}
