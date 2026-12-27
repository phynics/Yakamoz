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

    @Test
    func supervisedHolderReturnsWithHistoryAndLeavesAnIndependentServiceAlone() async throws {
        try writeConfig()
        let env = ProcessInfo.processInfo.environment
        let files = MacServiceFiles(
            executable: URL(fileURLWithPath: try #require(env["YAKAMOZ_E2E_GNOSTIC"])),
            manifest: folder.appendingPathComponent("config.json"),
            stateFolder: folder.appendingPathComponent("state")
        )
        var configuration = HarnessNode.configuration()
        configuration.namespace = namespace
        configuration.identity = "supervisor"
        let local = NetworkClientSession(configuration: configuration, transport: LiveGnosticClientTransport())
        configuration.identity = "visitor"
        let client = LiveGnosticClientTransport()
        let visitor = NetworkClientSession(configuration: configuration, transport: client)
        let defaults = TestDefaults.make()
        let mac = MacService(defaults: defaults, session: local)
        defer { mac.shutdown() }
        mac.files = files
        mac.startIfEnabled()
        #expect(mac.status == .off)
        await local.start()
        mac.setEnabled(true)
        mac.setEnabled(true)
        await visitor.start()
        let id = HarnessNode.fixtureTimelineID
        try await eventually("supervised Node discovered by both clients", limit: .seconds(30)) {
            mac.status == .ready && visitor.timeline(id: id) != nil
        }
        let timeline = try #require(visitor.timeline(id: id))
        visitor.openSession(timeline.key)
        let model = NetworkTimelineModel(timelineID: id, transport: client)
        defer { model.detach() }
        #expect(await model.refresh())
        #expect(model.send("remember me"))
        try await eventually("committed response", limit: .seconds(30)) {
            model.history.turns.last?.outcome == .completed && !model.isBusy
        }
        let first = try #require(model.turns.first)
        model.draft = "stay here"
        mac.setEnabled(false)
        try await eventually("idle holder gone", limit: .seconds(65)) {
            mac.status == .off && !visitor.isLive(timeline.key) && local.catalog.isEmpty
        }
        #expect(visitor.composition(of: timeline, in: NetworkCompositionCatalog(visitor.catalog)).hold == .holder)
        #expect(model.turns.map(\.id) == [first.id])
        #expect(model.draft == "stay here")
        model.draft += " while away"

        mac.setEnabled(true)
        try await eventually("restored holder", limit: .seconds(30)) {
            mac.status == .ready && visitor.timeline(id: id) != nil
        }
        #expect(await model.refresh())
        #expect(model.draft == "stay here while away")
        #expect(model.sendCount == 1)
        let restored = NetworkTimelineModel(timelineID: id, transport: client)
        #expect(await restored.refresh())
        #expect(restored.turns.map(\.id) == [first.id])
        #expect(restored.turns.first?.prompt == "remember me")
        #expect(restored.turns.first?.phase == .ended(.completed))
        mac.shutdown()
        try await eventually("quit stops owned service", limit: .seconds(20)) { mac.status == .off }
        await visitor.stop()
        await local.stop()

        let independent = try startNode()
        defer {
            if independent.isRunning {
                independent.terminate()
                independent.waitUntilExit()
            }
            try? FileManager.default.removeItem(at: folder)
        }
        try await eventually("independent service holds state lock", limit: .seconds(20)) {
            do { _ = try MacServiceProcess.inspect(files); return false }
            catch { return error as? MacService.Failure == .inUse }
        }
        let reopened = MacService(defaults: defaults, session: local)
        defer { reopened.shutdown() }
        reopened.startIfEnabled()
        try await eventually("decline to adopt the independent service") { reopened.status == .failed(.inUse) }
        reopened.setEnabled(false)
        #expect(independent.isRunning)
        await visitor.start()
        try await eventually("independent service still usable", limit: .seconds(30)) { visitor.timeline(id: id) != nil }
        #expect(await restored.refresh())
        #expect(restored.turns.map(\.id) == [first.id])
        await visitor.stop()
    }
}
