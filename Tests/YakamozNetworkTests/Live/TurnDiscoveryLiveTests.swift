import Foundation
import Testing
@testable import YakamozNetwork

// Uses a private namespace and state folder on the harness router or broker.
private func elapsed(_ start: ContinuousClock.Instant, _ end: ContinuousClock.Instant = .now) -> Int {
    let parts = start.duration(to: end).components
    return Int(parts.seconds * 1000 + parts.attoseconds / 1_000_000_000_000_000)
}

@MainActor
private final class DiscoveryNode {
    let namespace = "probe\(UUID().uuidString.prefix(8))"
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("yakamoz-probe-\(UUID())")
    let count: Int
    var process: Process?
    var streams = [UUID]()

    init(count: Int) throws {
        self.count = count
        let source = try #require(ProcessInfo.processInfo.environment["YAKAMOZ_E2E_CONFIG"])
        let data = try Data(contentsOf: URL(fileURLWithPath: source))
        var root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var broker = try #require(root["broker"] as? [String: Any])
        broker["namespace"] = namespace
        root["broker"] = broker
        var runtimes = try #require(root["runtimeInstances"] as? [[String: Any]])
        var timelines = try #require(root["timelines"] as? [[String: Any]])
        timelines = Array(timelines.prefix(count - 2)) + timelines.suffix(2)
        let firstRuntime = try #require(runtimes[0]["id"] as? String)
        // Three distinct sessions stream on the fixture Runtime. The other Runtime asks immediately.
        for i in 0..<3 {
            timelines[i]["runtimeInstanceID"] = firstRuntime
            let id = try #require(timelines[i]["id"] as? String)
            streams.append(try #require(UUID(uuidString: id)))
        }
        root["timelines"] = timelines
        for i in runtimes.indices {
            var backend = try #require(runtimes[i]["backend"] as? [String: Any])
            var settings = try #require(backend["settings"] as? [String: String])
            let env = try #require(settings["env"])
            var values = try #require(try JSONSerialization.jsonObject(with: Data(env.utf8)) as? [String: String])
            values["GNOSTIC_ACP_FIXTURE_STATE"] = folder.appendingPathComponent("agent-\(i).json").path
            if i == 0 {
                values["GNOSTIC_ACP_FIXTURE_PROMPT_PROGRESS_DURATION_MS"] = "8000"
                values["GNOSTIC_ACP_FIXTURE_PROMPT_PROGRESS_INTERVAL_MS"] = "25"
            }
            settings["env"] = String(decoding: try JSONSerialization.data(withJSONObject: values), as: UTF8.self)
            backend["settings"] = settings
            runtimes[i]["backend"] = backend
        }
        root["runtimeInstances"] = runtimes
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: root).write(to: folder.appendingPathComponent("config.json"))
    }

    func start() async throws {
        let env = ProcessInfo.processInfo.environment
        let child = Process()
        child.executableURL = URL(fileURLWithPath: try #require(env["YAKAMOZ_E2E_GNOSTIC"]))
        child.arguments = ["serve", "--config", folder.appendingPathComponent("config.json").path]
        child.environment = env.merging(["GNOSTIC_STATE_HOME": folder.appendingPathComponent("state").path]) { $1 }
        let log = folder.appendingPathComponent("node-\(UUID()).log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let handle = try FileHandle(forWritingTo: log)
        child.standardOutput = handle
        child.standardError = handle
        try child.run()
        process = child
        try handle.close()
        try await eventually("private Node", limit: .seconds(15)) {
            !child.isRunning || (try? String(contentsOf: log, encoding: .utf8).contains("advertised objects")) == true
        }
        try #require(child.isRunning)
    }

    func stop(crash: Bool = false) {
        guard let process, process.isRunning else { return }
        if crash { kill(process.processIdentifier, SIGKILL) } else { process.terminate() }
        process.waitUntilExit()
        self.process = nil
    }

    func cleanup() {
        stop()
        try? FileManager.default.removeItem(at: folder)
    }
}

@MainActor
private final class DiscoveryClient {
    let transport: LiveGnosticClientTransport
    let session: NetworkClientSession
    let store: NetworkTimelineStore
    let count: Int

    init(_ node: DiscoveryNode, _ name: String, observing: Bool = false) {
        count = node.count
        var config = HarnessNode.configuration()
        config.namespace = node.namespace
        config.identity = name
        transport = LiveGnosticClientTransport()
        store = NetworkTimelineStore(transport: transport)
        session = NetworkClientSession(
            configuration: config, transport: transport,
            turnDiscovery: observing ? NetworkTurnDiscovery(transport: transport, timelines: store) : nil,
            onNetworkChange: store.reset, onTimelineConflict: store.close
        )
    }

    var content: NetworkSidebarContent { .init(catalog: session.catalog) }
    var page: NetworkAttention { store.attention(in: content) }
    func connect(reconnecting: Bool = false) async throws {
        if reconnecting { await session.reconnect() } else { await session.start() }
        do {
            try await eventually("all \(count) Timelines", limit: .seconds(20)) {
                self.session.catalog.timelines.count == self.count && self.session.usableRuntimes.count == 2
            }
        } catch {
            print("Discovery saw \(session.catalog.timelines.count) Timelines, \(session.usableRuntimes.count) Runtimes, online \(session.state.isOnline)")
            throw error
        }
    }

    func stop() async {
        store.reset()
        await session.stop()
    }

    func send(_ id: UUID, _ text: String) throws -> NetworkTimelineModel {
        let model = store.model(for: id)
        let sent = model.send(text)
        try #require(sent)
        return model
    }

    func ask(_ id: UUID) async throws -> NetworkTimelineModel {
        let model = try send(id, "probe")
        try await eventually("the sender sees a request", limit: .seconds(15)) {
            model.turns.last?.pendingPermissions.count == 1
        }
        return model
    }

    func approval(for id: UUID) async throws -> NetworkAttentionEntry {
        try await eventually("automatic approval discovery", limit: .seconds(23)) {
            self.page.approvals.contains { $0.item.id.objectID == id && !$0.isAnswerSent }
        }
        #expect(session.openSessions.isEmpty)
        return try #require(page.approvals.first { $0.item.id.objectID == id })
    }

    func answer(_ card: NetworkAttentionEntry, sender: NetworkTimelineModel, race: Bool = false) async throws {
        let request = try #require(card.permission)
        let current = try #require(sender.turns.last)
        try #require(card.turn.id == current.id && current.pendingPermissions.first?.id == request.id)
        // The fixture expects an allow-once outcome. Race two such replies.
        let second = Task {
            if race { await sender.answer(request, in: current.id, approved: true) }
        }
        await card.model.answer(request, in: card.turn.id, approved: true)
        await second.value
        try await eventually("one decision at both clients", limit: .seconds(15)) {
            !sender.isBusy && !card.model.isBusy && sender.turns.last?.permissions.map(\.status) == [.selected]
                && card.model.turns.last?.permissions.map(\.status) == [.selected]
        }
        #expect(!page.approvals.contains { $0.id == card.id })
    }
}

@Suite("Live background discovery", .enabled(if: HarnessNode.isAvailable), .timeLimit(.minutes(4)))
@MainActor
struct TurnDiscoveryLiveTests {
    @Test func crossClientDiscovery() async throws {
        for count in [30, 60] {
            let node = try DiscoveryNode(count: count)
            defer { node.cleanup() }
            try await node.start()
            let sender = DiscoveryClient(node, "sender")
            let observer = DiscoveryClient(node, "observer", observing: true)
            try await sender.connect()
            let id = HarnessNode.askingTimelineID
            let pending = try await sender.ask(id)
            let start = ContinuousClock.now
            try await observer.connect()
            let late = try await observer.approval(for: id)
            print("Discovery \(count) Timelines, late attach \(elapsed(start)) ms")
            let reconnect = ContinuousClock.now
            try await observer.connect(reconnecting: true)
            let recovered = try await observer.approval(for: id)
            print("Discovery \(count) Timelines, reconnect \(elapsed(reconnect)) ms")
            #expect(recovered.id == late.id)
            #expect(recovered.model === late.model)
            try await observer.answer(recovered, sender: pending, race: true)
            if count == 60 {
                try await underLoad(node, sender, observer)
                try await crash(node, sender, observer)
            }
            await observer.stop()
            await sender.stop()
        }
    }

    private func underLoad(_ node: DiscoveryNode, _ sender: DiscoveryClient, _ observer: DiscoveryClient) async throws {
        let streams = try node.streams.map { try sender.send($0, "background") }
        try await eventually("three streams", limit: .seconds(12)) {
            streams.allSatisfy { $0.turns.last?.segments.isEmpty == false && $0.isBusy }
        }
        let excluded = Set(node.streams + [HarnessNode.fixtureTimelineID, HarnessNode.askingTimelineID])
        let candidates = observer.session.catalog.timelines.keys.filter { !excluded.contains($0.objectID) }
        let listed = candidates.first { !observer.session.catalog.isAdvertised($0) }
        if HarnessNode.transport == .zenoh { try #require(listed != nil) }
        let key = try #require(listed ?? candidates.first)
        let start = ContinuousClock.now
        let asking = try await sender.ask(key.objectID)
        let card = try await observer.approval(for: key.objectID)
        print("Discovery under load \(elapsed(start)) ms, listed only \(listed != nil)")
        try await observer.answer(card, sender: asking)
        try await eventually("all three streams observed", limit: .seconds(6)) {
            Set(observer.page.running.map(\.item.id.objectID)).isSuperset(of: node.streams)
        }
        try await eventually("streams finished", limit: .seconds(20)) { streams.allSatisfy { !$0.isBusy } }
    }

    private func crash(_ node: DiscoveryNode, _ sender: DiscoveryClient, _ observer: DiscoveryClient) async throws {
        let id = HarnessNode.askingTimelineID
        _ = try await sender.ask(id)
        let previous = try await observer.approval(for: id)
        let request = try #require(previous.permission)
        let crash = ContinuousClock.now
        node.stop(crash: true)
        try await node.start()
        try await eventually("withdraw stale approval before old Zenoh provider expires", limit: .seconds(12)) {
            observer.page.approvals.isEmpty
        }
        print("Discovery crash withdrawal within \(elapsed(crash)) ms including restart")
        await previous.model.answer(request, in: previous.turn.id, approved: true)
        #expect(!previous.model.isAnswerSent(request, in: previous.turn.id))
        // Leave exactly one connected observer. The original sender can
        // otherwise retry its pre-crash Turn while the fresh client joins.
        await sender.stop()
        let fresh = DiscoveryClient(node, "sender", observing: true)
        try await fresh.connect()
        try await eventually("fresh idle scan", limit: .seconds(15)) { fresh.session.turnDiscovery?.coverage == .complete }
        #expect(fresh.page.approvals.isEmpty)
        #expect(observer.page.approvals.isEmpty)
        let start = ContinuousClock.now
        let pending = try await fresh.ask(id)
        let card = try await observer.approval(for: id)
        #expect(previous.turn.id != card.turn.id)
        let providers = Set(observer.session.usableRuntimes.map(\.key.providerID))
        print("Discovery replacement after \(elapsed(start)) ms, providers \(providers.count)")
        try await observer.answer(card, sender: pending)
        await fresh.stop()
    }
}
