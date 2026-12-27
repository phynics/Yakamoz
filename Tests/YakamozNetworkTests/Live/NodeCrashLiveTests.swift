import Foundation
import Testing
@testable import YakamozNetwork

/// Each test has its own Node, namespace and state folder on the private harness broker.
@Suite("Live holder recovery", .timeLimit(.minutes(4)), .enabled(if: HarnessNode.isAvailable))
@MainActor
struct NodeCrashLiveTests {
    private let namespace = "holder-\(UUID().uuidString.prefix(8))"
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("yakamoz-crash-\(UUID().uuidString)")

    private func writeConfig() throws {
        let environment = ProcessInfo.processInfo.environment
        let original = try String(contentsOfFile: #require(environment["YAKAMOZ_E2E_CONFIG"]), encoding: .utf8)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let config = original
            .replacingOccurrences(of: "yakamoz-e2e", with: namespace)
            // Two Runtimes must not share the state file of the fixture agent.
            .replacingOccurrences(of: "/agent-a", with: "/\(namespace)-agent-a")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("state"), withIntermediateDirectories: true)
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
            if node.isRunning { node.terminate(); node.waitUntilExit() }
            try? FileManager.default.removeItem(at: folder)
        }
        let transport = LiveGnosticClientTransport()
        let store = NetworkTimelineStore(transport: transport)
        defer { store.reset() }
        let session = NetworkClientSession(
            configuration: .init(
                transport: HarnessNode.transport, host: "127.0.0.1", port: HarnessNode.port ?? 0, namespace: namespace, identity: "crash", isEnabled: true
            ),
            transport: transport,
            turnDiscovery: NetworkTurnDiscovery(transport: transport, timelines: store),
            onNetworkChange: store.reset, onTimelineConflict: store.close
        )
        await session.start()
        let id = HarnessNode.fixtureTimelineID
        try await eventually("the Timeline", limit: .seconds(30)) { session.timeline(id: id) != nil }
        let key = try #require(session.timeline(id: id)?.key)
        session.openSession(key)

        let model = store.model(for: id)
        let other = store.model(for: HarnessNode.askingTimelineID)
        other.draft = "keep the other pane"

        await model.refresh()
        model.send("[fixture:wait]")
        let sent = try #require(model.turns.last?.id)
        // Wait for the holder to confirm admission before interrupting it.
        let deadline = ContinuousClock.now + .seconds(12)
        while try await transport.runningTurn(on: key)?.clientTurnID != sent {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(100))
        }
        model.draft = "keep writing"

        kill(node.processIdentifier, SIGKILL)
        node.waitUntilExit()
        node = try startNode()

        try await eventually("loss of the old observation", limit: .seconds(60)) { !model.isBusy }
        // Zenoh keeps the old provider for about 45 s. While both advertise the same
        // Timeline, Gnostic rejects a read as ambiguous. The chat refreshes on key change.
        try await eventually("the new key", limit: .seconds(60)) { session.currentKey(for: key) != key }
        #expect(await model.refresh())
        #expect(store.model(for: id) === model)
        #expect(model.draft == "keep writing")
        #expect(other.draft == "keep the other pane")
        #expect(model.sendCount == 1)
        #expect(model.history.turns.map(\.id) == [sent])
        #expect(model.turns.map(\.phase) == [.ended(.insertionUnknown)])

        model.send("again")
        try await eventually("the second Turn", limit: .seconds(30)) { model.turns.last?.phase == .ended(.completed) }
        #expect(model.turns.count == 2)
        await session.stop()
    }
}
