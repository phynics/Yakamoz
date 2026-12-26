import Foundation
import Testing
@testable import YakamozNetwork

@Suite("Live Turns", .timeLimit(.minutes(1)), .enabled(if: HarnessNode.isAvailable))
@MainActor
struct TurnLiveTests {
    /// Discovery waits for 5 s, so most tests share one client. The tests run one after the
    /// other: many clients at the same time make the Node lose calls.
    private static var shared: LiveGnosticClientTransport?

    private func client() async throws -> LiveGnosticClientTransport {
        if let shared = Self.shared { return shared }
        let transport = try await connected()
        Self.shared = transport
        return transport
    }

    private func connected() async throws -> LiveGnosticClientTransport {
        let transport = LiveGnosticClientTransport()
        try await transport.connect(HarnessNode.configuration())
        try await transport.discover()
        try await Task.sleep(for: .seconds(1))
        return transport
    }

    /// The fixture Runtime remembers a cancellation for the whole Timeline: every later
    /// `[fixture:wait]` there ends at once. Each test uses a new Timeline, so one test does not change another.
    private func newTimeline(_ transport: LiveGnosticClientTransport) async throws -> UUID {
        let id = try await transport.createTimeline(
            title: "Test", runtimeInstanceID: HarnessNode.fixtureRuntimeID, projectPath: nil
        )
        try await Task.sleep(for: .seconds(1))
        return id
    }

    private func model(_ transport: LiveGnosticClientTransport, _ timelineID: UUID) -> NetworkTimelineModel {
        NetworkTimelineModel(timelineID: timelineID, transport: transport)
    }

    @Test func `streams a Turn and then reads it from history`() async throws {
        let transport = try await client()
        let timelineID = try await newTimeline(transport)
        let model = model(transport, timelineID)
        let events = try await transport.wireEvents()
        let log = NetworkWireLog()
        log.scope = .timeline(timelineID)
        let record = Task { for await event in events { log.append(event) } }
        defer { record.cancel() }
        model.send("hello [fixture:plan] [fixture:thought]")
        try await eventually("the Turn", limit: .seconds(30)) { !model.isBusy }
        let turn = try #require(model.turns.last)
        #expect(turn.phase == .ended(.completed))
        #expect(!turn.plans.isEmpty)
        try await eventually("scoped Turn updates", limit: .seconds(5)) {
            log.visibleRows.contains { $0.event.channelID == "me.atkn.gnostic.turn.update" }
        }
        let updates = log.rows.filter { $0.event.channelID == "me.atkn.gnostic.turn.update" }
        #expect(updates.allSatisfy { NetworkTurnHint($0.event)?.timelineID != nil })
        try await eventually("history", limit: .seconds(10)) { model.history.turns.last?.id == turn.id }

        let second = self.model(transport, timelineID)
        await second.loadNewest()
        #expect(second.turns.last?.id == turn.id)
    }

    @Test func `cancels a Turn that waits`() async throws {
        let transport = try await client()
        let model = model(transport, try await newTimeline(transport))
        model.send("[fixture:wait]")
        try await Task.sleep(for: .seconds(2))
        let turn = try #require(model.turns.last)
        #expect(turn.phase == .running)
        await model.cancel(turn.id)
        try await eventually("the end", limit: .seconds(30)) { !model.isBusy }
        #expect(model.turns.last?.phase == .ended(.cancelled))
    }

    @Test func `a second client follows and a second Turn is refused`() async throws {
        let transport = try await client()
        let other = try await connected()
        let timelineID = try await newTimeline(transport)
        let first = model(transport, timelineID)
        first.send("[fixture:wait]")
        try await Task.sleep(for: .seconds(2))

        let second = model(other, timelineID)
        await second.loadNewest()
        let foreign = try #require(second.turns.last)
        #expect(foreign.phase == .running)
        #expect(foreign.prompt == "[fixture:wait]")

        second.send("me too")
        try await eventually("the refusal", limit: .seconds(10)) {
            if case .refused = second.turns.last?.phase { true } else { false }
        }

        await second.cancel(foreign.id)
        try await eventually("the end at both", limit: .seconds(30)) { !first.isBusy && !second.isBusy }
        #expect(first.turns.last?.phase == .ended(.cancelled))
        await other.disconnect()
    }

    @Test func `refuses an unknown Timeline at once`() async throws {
        let transport = try await client()
        let runner = NetworkTurnRunner(transport: transport)
        let end = await runner.follow(.init(timelineID: UUID(), clientTurnID: "x"), prompt: "hi") { _ in }
        guard case let .refused(error) = end else { Issue.record("\(end)"); return }
        #expect(error.reasonCode == "timelineUnavailable")
    }

    @Test func `reports a Runtime error`() async throws {
        let transport = try await client()
        let timelineID = try await newTimeline(transport)
        let model = model(transport, timelineID)
        model.send("[fixture:terminal-error]")
        try await eventually("the end", limit: .seconds(30)) { !model.isBusy }
        guard case .ended(.failed) = model.turns.last?.phase else { Issue.record("not failed"); return }
    }

    @Test func `reattaches after its session is replaced`() async throws {
        let transport = try await connected()
        let model = model(transport, try await newTimeline(transport))
        model.send("[fixture:wait]")
        try await Task.sleep(for: .seconds(2))
        try await transport.connect(HarnessNode.configuration())
        try await transport.discover()
        try await Task.sleep(for: .seconds(4))
        let turn = try #require(model.turns.last)
        #expect(model.isBusy)
        await model.cancel(turn.id)
        // Less than the 15 s of silence after which the runner asks replay.
        try await eventually("the end", limit: .seconds(10)) { !model.isBusy }
        #expect(model.turns.last?.phase == .ended(.cancelled))
        await transport.disconnect()
    }

    @Test func `shows a Turn that is longer than one history page`() async throws {
        let transport = try await client()
        let timelineID = try await newTimeline(transport)
        let prompt = String(repeating: "word ", count: 2_000)
        let model = model(transport, timelineID)
        model.send(prompt)
        try await eventually("the Turn", limit: .seconds(30)) { !model.isBusy && !model.isLoadingHistory }
        #expect(model.turns.map(\.prompt) == [prompt])
        // History holds no tools.
        let answer = model.turns[0].segments.filter { if case .text = $0 { true } else { false } }

        let second = self.model(transport, timelineID)
        await second.loadNewest()
        #expect(second.history.entries.count > 3)
        #expect(second.turns.map(\.prompt) == [prompt])
        #expect(second.turns[0].segments == answer)
    }

    @Test func `opens a listed Timeline outside the advertisement limit and answers while another runs`() async throws {
        let transport = LiveGnosticClientTransport()
        let session = NetworkClientSession(configuration: HarnessNode.configuration(), transport: transport)
        await session.start()
        try await eventually("all Timelines", limit: .seconds(20)) {
            session.catalog.timelines.count >= 67
        }
        // The Node breaks ties between equally old Timelines by wire object ID.
        // Select a genuinely unadvertised fixture, independent of that ordering.
        let hidden = session.catalog.timelines.values.filter {
            $0.title.hasPrefix("Older ") && !session.catalog.isAdvertised($0.key)
        }
        let key = try #require(hidden.min { $0.key.description < $1.key.description }?.key)
        let oldest = key.objectID
        #expect(!session.catalog.isAdvertised(key))
        #expect(session.isLive(key))
        let store = NetworkTimelineStore(transport: transport)
        let asking = store.model(for: oldest)
        await asking.loadNewest()
        #expect(asking.hasLoadedHistory)
        try await transport.renameTimeline(oldest, to: "Earlier work")
        let other = store.model(for: try await newTimeline(transport))
        other.send("[fixture:wait]")
        asking.send("ask me here")
        try await eventually("the request", limit: .seconds(15)) {
            asking.turns.last?.pendingPermissions.isEmpty == false
        }
        let page = store.attention(in: .init(catalog: session.catalog))
        let card = try #require(page.approvals.first)
        #expect(card.item.id == key)
        #expect(page.running.contains { $0.model === other })
        let request = try #require(card.permission)
        await card.model.answer(request, in: card.turn.id, approved: true)
        if let id = other.turns.last?.id { await other.cancel(id) }
        try await eventually("both Turns", limit: .seconds(25)) { !other.isBusy && !asking.isBusy }
        #expect(asking.turns.last?.phase == .ended(.completed))
        #expect(asking.turns.last?.permissions.first?.status == .selected)
        #expect(store.attention(in: .init(catalog: session.catalog)).approvals.isEmpty)
        #expect(session.catalog.timelines.values.filter { $0.key.objectID == oldest }.count == 1)
        await session.stop()
    }

    @Test func `answers a permission request`() async throws {
        let transport = try await client()
        let model = model(transport, HarnessNode.askingTimelineID)
        model.send("ask me")
        try await eventually("the request", limit: .seconds(30)) { model.turns.last?.pendingPermissions.isEmpty == false }
        let turn = try #require(model.turns.last)
        await model.answer(turn.pendingPermissions[0], in: turn.id, approved: true)
        try await eventually("the end", limit: .seconds(30)) { !model.isBusy }
        #expect(model.turns.last?.phase == .ended(.completed))
    }

    @Test func `creates a Timeline in a project folder and renames it`() async throws {
        let transport = try await client()
        let roots = try await transport.projectRoots(runtimeInstanceID: HarnessNode.fixtureRuntimeID)
        let root = try #require(roots.first)
        let id = try await transport.createTimeline(
            title: "Demo", runtimeInstanceID: HarnessNode.fixtureRuntimeID, projectPath: root + "/demo"
        )
        try await transport.renameTimeline(id, to: "Renamed")
        do {
            _ = try await transport.createTimeline(title: "No", runtimeInstanceID: HarnessNode.fixtureRuntimeID, projectPath: "/etc")
            Issue.record("a folder outside the roots was accepted")
        } catch let error as NetworkCallError {
            #expect(error.reasonCode == "projectNotAllowed")
        }
    }
}
