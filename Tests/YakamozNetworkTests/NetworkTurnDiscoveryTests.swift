import Foundation
import Testing
@testable import YakamozNetwork

@MainActor
private final class Probe: NetworkTurnDiscoveryTransport {
    let events = AsyncStream<NetworkTurnHint>.makeStream()
    var counts: [String: Int] = [:]
    var latest: [NetworkObjectKey: NetworkHistoryEntry] = [:]
    var diagnostics: [String] = []
    var reads: [NetworkObjectKey] = []
    var failing = Set<String>()
    var historyUnavailable = false
    var unreadable = Set<NetworkObjectKey>()
    var peak = 0
    var concurrent = 0
    var hold = false

    func turnHints() async throws -> AsyncStream<NetworkTurnHint> { events.stream }

    func runningTurnCount(providerID: String) async throws -> Int {
        diagnostics.append(providerID)
        if failing.contains(providerID) { throw GnosticTransportError.notConnected }
        return counts[providerID, default: 0]
    }

    func runningTurn(on key: NetworkObjectKey) async throws -> NetworkHistoryEntry? {
        concurrent += 1
        peak = max(peak, concurrent)
        defer { concurrent -= 1 }
        reads.append(key)
        if historyUnavailable || unreadable.contains(key) { throw GnosticTransportError.notConnected }
        let reply = latest[key]
        while hold { try? await Task.sleep(for: .milliseconds(5)); if Task.isCancelled { break } }
        return reply
    }
}

@MainActor
@Suite("Background Turn discovery", .timeLimit(.minutes(1)))
struct NetworkTurnDiscoveryTests {
    private let probe = Probe()
    private let transport = ScriptedTurnTransport()
    private let store: NetworkTimelineStore
    private let discovery: NetworkTurnDiscovery
    private let node = UUID()
    private var catalog = NetworkCatalogState()
    private let runtime: NetworkRuntime
    private let timeline: NetworkTimelineRef

    init() {
        store = NetworkTimelineStore(transport: transport)
        discovery = NetworkTurnDiscovery(transport: probe, timelines: store, interval: .seconds(60))
        runtime = TestEntities.runtime(key: TestEntities.key(UUID(), provider: "A"), name: "A", nodeID: node)
        timeline = TestEntities.timeline(key: TestEntities.key(UUID(), provider: "A"), title: "Work", runtimeInstanceID: runtime.key.objectID)
        catalog.insert(.runtime(runtime))
        catalog.insert(.timeline(timeline))
    }

    private var page: NetworkAttention { store.attention(in: .init(catalog: catalog)) }

    private func seed(_ key: NetworkObjectKey) {
        probe.counts[key.providerID] = 1
        probe.latest[key] = NetworkHistoryEntry(clientTurnID: "foreign", content: .prompt("check"), timestamp: .now, turnIsRunning: true)
        transport.replayPageSize = 1
        transport.emit(.init(sequence: 3, permissions: [
            .init(id: "first", toolCallID: "1", title: "First", status: .pending),
            .init(id: "second", toolCallID: "2", title: "Second", status: .pending)
        ]), for: "foreign", loseLive: true)
        transport.emit(.init(sequence: 4, permissions: [
            .init(id: "first", toolCallID: "1", title: "First", status: .denied)
        ]), for: "foreign", loseLive: true)
    }

    @Test func discoveryAndReplayShareFourReadSlots() async throws {
        let limit = NetworkDiscoveryReads()
        let key = timeline.key
        probe.hold = true
        let tasks = (0..<8).map { _ in
            Task { [probe] in
                try await limit.read(on: "A") { try await probe.runningTurn(on: key) }
            }
        }
        defer {
            probe.hold = false
            tasks.forEach { $0.cancel() }
        }
        try await eventually("first four slots") { probe.concurrent == 4 }
        let other = try await limit.read(on: "B") { 42 }
        #expect(other == 42)
        let cancelled = Task { [probe] in
            try await limit.read(on: "A") { try await probe.runningTurn(on: key) }
        }
        cancelled.cancel()
        probe.hold = false
        _ = try? await cancelled.value
        for task in tasks { _ = try? await task.value }
        #expect(probe.peak == 4)
        #expect(probe.reads.count == 8)
    }

    @Test func idleAndDroppedHints() async throws {
        let monitor = NetworkTurnDiscovery(transport: probe, timelines: store, interval: .milliseconds(80))
        defer { monitor.reset(); store.reset() }
        monitor.update(catalog)
        try await eventually("idle count") { !probe.diagnostics.isEmpty }
        #expect(probe.reads.isEmpty)
        let model = store.model(for: timeline.key.objectID)
        model.draft = "keep me"
        seed(timeline.key)
        try await eventually("periodic scan with no hint") { page.approvals.count == 1 }
        let card = try #require(page.approvals.first)
        #expect(card.model === model)
        #expect(card.permission?.id == "second")
        #expect(card.model.draft == "keep me")
        #expect(transport.calls.prefix(3).elementsEqual([.observe("foreign"), .replay("foreign", after: 0), .replay("foreign", after: 3)]))
        #expect(transport.runCount("foreign") == 0)
        transport.emit(.init(sequence: 5, permissions: [
            .init(id: "second", toolCallID: "2", title: "Second", status: .selected)
        ]), for: "foreign")
        try await eventually("another client answered") { page.approvals.isEmpty }
    }

    @Test func hintsAreBoundedAndHistoryDecides() async throws {
        defer { discovery.reset(); store.reset() }
        discovery.update(catalog)
        try await eventually("initial scan") { !probe.diagnostics.isEmpty }
        let id = timeline.key.objectID
        let event = NetworkWireEvent(
            kind: "channel", sourceID: "forwarder", channelID: "me.atkn.gnostic.turn.update",
            payload: "{\"privateData\":{\"timelineID\":\"\(id.uuidString.lowercased())\",\"update\":{"
        )
        let hint = try #require(NetworkTurnHint(event))
        #expect(hint.timelineID == id)
        #expect(NetworkTurnHint(.init(kind: "channel", channelID: "other", payload: event.payload)) == nil)
        for _ in 0..<50 { probe.events.continuation.yield(hint) }
        try await eventually("one check") { !probe.reads.isEmpty }
        #expect(probe.reads == [timeline.key])
        #expect(transport.calls.isEmpty)
        #expect(page.approvals.isEmpty)
        seed(timeline.key)
        let unknown = try #require(NetworkTurnHint(.init(kind: "channel", sourceID: "A", channelID: event.channelID, payload: "{")))
        for _ in 0..<50 { probe.events.continuation.yield(unknown) }
        try await eventually("bounded diagnostic fallback") { page.approvals.count == 1 }
        #expect(probe.diagnostics.count == 2)
    }

    @Test func listedFallbackAndIndependentFailure() async throws {
        defer { discovery.reset(); store.reset() }
        var data = catalog
        data.apply(.deadvertised(timeline.key))
        for _ in 0..<8 {
            data.insert(.timeline(TestEntities.timeline(
                key: TestEntities.key(UUID(), provider: "A"), title: "Other", runtimeInstanceID: runtime.key.objectID
            )))
        }
        data.insert(.runtime(TestEntities.runtime(key: TestEntities.key(UUID(), provider: "B"), name: "B", nodeID: UUID())))
        seed(timeline.key)
        probe.failing.insert("B")
        probe.hold = true
        defer { probe.hold = false }
        discovery.update(data)
        try await eventually("four concurrent reads") { probe.peak == 4 }
        probe.hold = false
        try await eventually("listed Timeline found") { page.approvals.count == 1 }
        #expect(discovery.coverage == .incomplete)
        #expect(probe.reads.last == timeline.key)
        #expect(probe.peak <= 4)
        probe.failing.removeAll()
        discovery.refresh()
        try await eventually("manual retry") { discovery.coverage == .complete }
        #expect(transport.calls.count { $0 == .observe("foreign") } == 1)
    }

    @Test func replacementWithdrawsPermissionBeforeEviction() async throws {
        defer { discovery.reset(); store.reset() }
        seed(timeline.key)
        discovery.update(catalog)
        try await eventually("pending") { page.approvals.count == 1 }
        let card = try #require(page.approvals.first)
        let request = try #require(card.permission)
        var overlap = catalog
        overlap.insert(.runtime(TestEntities.runtime(key: TestEntities.key(UUID(), provider: "new"), name: "A", nodeID: node)))
        discovery.update(overlap)
        #expect(page.approvals.isEmpty)
        await card.model.answer(request, in: card.turn.id, approved: true)
        #expect(!transport.calls.contains(.answer("second", approved: true)))
        try await eventually("checked replacement before eviction") { probe.diagnostics.contains("new") }
        card.model.retry(card.turn.id)
        #expect(!card.model.isBusy)
        #expect(page.approvals.isEmpty)
        let replacement = TestEntities.key(timeline.key.objectID, provider: "new")
        let newRuntime = try #require(overlap.runtimes.values.first { $0.key.providerID == "new" })
        overlap.insert(.timeline(TestEntities.timeline(
            key: replacement, title: "Replacement", runtimeInstanceID: newRuntime.key.objectID
        )))
        discovery.update(overlap)
        probe.counts["new"] = 1
        probe.latest[replacement] = probe.latest[timeline.key]
        discovery.refresh()
        try await eventually("revalidated under replacement") { page.approvals.count == 1 }
        #expect(probe.reads.last == replacement)
        #expect(page.approvals.first?.model === card.model)
        overlap.apply(.providerEvicted(providerID: "A"))
        discovery.update(overlap)
        #expect(page.approvals.count == 1)
    }

    @Test func emptyReplacementReplayCannotRestoreAnOldRequest() async throws {
        defer { discovery.reset(); store.reset() }
        let key = timeline.key
        probe.counts["A"] = 1
        probe.latest[key] = NetworkHistoryEntry(clientTurnID: "foreign", content: .prompt("check"), timestamp: .now, turnIsRunning: true)
        discovery.update(catalog)
        try await transport.wait(for: .replay("foreign", after: 0))
        transport.emit(.init(sequence: 1, permissions: [
            .init(id: "gone", toolCallID: "1", title: "Old", status: .pending)
        ]), for: "foreign", isStored: false)
        try await eventually("pending before loss") { page.approvals.count == 1 }
        discovery.reset()
        discovery.update(catalog)
        try await eventually("replayed from the beginning") {
            transport.calls.count { $0 == .replay("foreign", after: 0) } == 2
        }
        #expect(page.approvals.isEmpty)
        transport.emit(.init(sequence: 1, permissions: [
            .init(id: "fresh", toolCallID: "2", title: "New", status: .pending)
        ]), for: "foreign")
        try await eventually("only new evidence") { page.approvals.map { $0.permission?.id } == ["fresh"] }
    }

    @Test func partialHistoryFailureDoesNotHideListedRequests() async throws {
        defer { discovery.reset(); store.reset() }
        var data = catalog
        data.apply(.deadvertised(timeline.key))
        for index in 0..<4 {
            let key = TestEntities.key(UUID(), provider: "A")
            data.insert(.timeline(TestEntities.timeline(
                key: key, title: "Other", runtimeInstanceID: runtime.key.objectID
            )))
            if index == 0 { probe.unreadable.insert(key) }
        }
        seed(timeline.key)
        discovery.update(data)
        try await eventually("read after partial failure") { page.approvals.count == 1 }
        #expect(probe.reads.last == timeline.key)
        #expect(discovery.coverage == .incomplete)
    }

    @Test func backgroundCompletionDoesNotReadTranscript() async throws {
        defer { discovery.reset(); store.reset() }
        seed(timeline.key)
        discovery.update(catalog)
        try await eventually("pending") { page.approvals.count == 1 }
        let model = store.model(for: timeline.key.objectID)
        transport.emit(.init(sequence: 5, outcome: .completed), for: "foreign")
        try await eventually("terminal") { !model.isBusy }
        #expect(!transport.calls.contains(.history(.newest)))
        #expect(!model.hasLoadedHistory)
        #expect(model.turns.last?.id == "foreign")
        // The earlier Turn has fallen off the newest page before first open.
        transport.historyResults = [.success(.init(entries: [
            .init(clientTurnID: "newer", content: .prompt("more"), timestamp: .now),
            .init(clientTurnID: "newer", content: .outcome(.completed), timestamp: .now)
        ]))]
        await model.loadNewest()
        #expect(model.hasLoadedHistory)
        #expect(model.turns.map(\.id) == ["newer"])
    }

    @Test(arguments: [true, false])
    func firstPageOrdersTurnsByWhenDiscoveryConfirmedThem(observedBeforeRead: Bool) async throws {
        defer { discovery.reset(); store.reset() }
        let model = store.model(for: timeline.key.objectID)
        transport.historyResults = [.success(.init(entries: [
            .init(clientTurnID: "page", content: .prompt("history"), timestamp: .now),
            .init(clientTurnID: "page", content: .outcome(.completed), timestamp: .now)
        ], endCursor: "end"))]
        if observedBeforeRead {
            seed(timeline.key)
            discovery.update(catalog)
            try await eventually("discovered before reading") { page.approvals.count == 1 }
            await model.loadNewest()
            transport.emit(.init(sequence: 5, outcome: .completed), for: "foreign")
            try await transport.wait(for: .history(.after("end")))
            #expect(model.turns.map(\.id) == ["page"])
        } else {
            transport.holdsHistory = true
            defer { transport.holdsHistory = false }
            let read = Task { await model.loadNewest() }
            try await transport.wait(for: .history(.newest))
            seed(timeline.key)
            discovery.update(catalog)
            try await eventually("discovered during read") { page.approvals.count == 1 }
            transport.emit(.init(sequence: 5, outcome: .completed), for: "foreign")
            try await eventually("finished during read") { !model.isBusy }
            transport.holdsHistory = false
            await read.value
            #expect(model.turns.map(\.id) == ["page", "foreign"])
        }
    }

    @Test func checkAgainReconcilesAnUnopenedTurnThatEndedOffline() async throws {
        defer { discovery.reset(); store.reset() }
        seed(timeline.key)
        discovery.update(catalog)
        try await eventually("pending") { page.approvals.count == 1 }
        let model = store.model(for: timeline.key.objectID)
        discovery.reset()
        probe.counts["A"] = 0
        discovery.update(catalog)
        try await eventually("idle after reconnect") { discovery.coverage == .complete }
        #expect(!model.hasLoadedHistory)
        #expect(page.issues.count == 1)
        transport.historyResults = [.success(.init(entries: [
            .init(clientTurnID: "foreign", content: .prompt("check"), timestamp: .now),
            .init(clientTurnID: "foreign", content: .outcome(.completed), timestamp: .now)
        ]))]
        model.retry("foreign")
        try await eventually("confirmed completion") { model.turns.last?.phase == .ended(.completed) }
        #expect(page.approvals.isEmpty)
        #expect(page.issues.isEmpty)
        #expect(transport.runCount("foreign") == 0)
    }

    @Test func unresponsiveNodeStopsAfterOneFailedBatch() async throws {
        defer { discovery.reset(); store.reset() }
        var data = catalog
        for _ in 0..<15 {
            data.insert(.timeline(TestEntities.timeline(
                key: TestEntities.key(UUID(), provider: "A"), title: "Other", runtimeInstanceID: runtime.key.objectID
            )))
        }
        probe.counts["A"] = 1
        probe.historyUnavailable = true
        discovery.update(data)
        try await eventually("incomplete scan") { discovery.coverage == .incomplete }
        #expect(probe.reads.count == 4)
        #expect(transport.calls.isEmpty)
    }

    @Test func reconnectRequiresFreshHistoryAndReplay() async throws {
        defer { discovery.reset(); store.reset() }
        seed(timeline.key)
        discovery.update(catalog)
        try await eventually("pending") { page.approvals.count == 1 }
        let id = timeline.key.objectID
        let existing = store.model(for: id)
        store.markSeen(.decision("second"), turnID: "foreign", in: existing)
        #expect(page.approvals.count == 1)
        discovery.reset()
        #expect(page.approvals.isEmpty)
        transport.holdsReplay = true
        discovery.update(catalog)
        try await eventually("reattached") { transport.calls.count { $0 == .replay("foreign", after: 0) } == 2 }
        #expect(page.approvals.isEmpty)
        transport.holdsReplay = false
        try await eventually("confirmed pending") { page.approvals.count == 1 }
        #expect(page.approvals.first?.model === existing)
        #expect(probe.reads.count == 2)
        #expect(transport.runCount("foreign") == 0)
    }

    @Test(arguments: [true, false])
    func recoversMissingListWithoutNewAdvertisements(failed: Bool) async throws {
        let client = FakeGnosticTransport()
        let monitor = NetworkTurnDiscovery(transport: probe, timelines: store, interval: .milliseconds(100))
        let session = NetworkClientSession(
            configuration: .init(host: "localhost", port: 1883, namespace: "test", identity: "client", isEnabled: true),
            transport: client, turnDiscovery: monitor
        )
        defer { monitor.reset(); store.reset() }
        seed(timeline.key)
        await client.setList(failed ? .failure(.notConnected) : .success([]), for: "A")
        await session.start()
        await client.emit(.discovered(.runtime(runtime)))
        try await eventually("missing Timeline") {
            monitor.coverage == .incomplete && (!failed || session.hasIncompleteTimelineList)
        }
        await client.setList(.success([timeline]), for: "A")
        try await eventually("recovered list and pending permission") {
            session.isLive(timeline.key) && !session.hasIncompleteTimelineList && page.approvals.count == 1
        }
        #expect(session.openSessions.isEmpty)
        await session.stop()
    }

    @Test func resetDiscardsDelayedReply() async throws {
        defer { discovery.reset(); store.reset() }
        seed(timeline.key)
        probe.hold = true
        discovery.update(catalog)
        try await eventually("ongoing history") { probe.concurrent > 0 }
        discovery.reset()
        store.reset()
        probe.hold = false
        try await eventually("old task ended") { probe.concurrent == 0 }
        #expect(transport.calls.isEmpty)
        #expect(page.approvals.isEmpty)
    }
}
