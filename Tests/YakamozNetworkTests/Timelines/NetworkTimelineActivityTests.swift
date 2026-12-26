import Foundation
import Testing
@testable import YakamozNetwork

@Suite("Timeline activity and Attention", .timeLimit(.minutes(1)))
@MainActor
struct NetworkTimelineActivityTests {
    private let transport = ScriptedTurnTransport()
    private let store: NetworkTimelineStore
    private let content: NetworkSidebarContent
    private let window = UUID()

    init() {
        store = NetworkTimelineStore(transport: transport)
        let runtime = TestEntities.runtime(key: TestEntities.key(UUID()), name: "Agent")
        var catalog = NetworkCatalogState()
        catalog.insert(.runtime(runtime))
        for title in ["A", "B", "C", "D"] {
            catalog.insert(.timeline(TestEntities.timeline(
                key: TestEntities.key(UUID()), title: title, runtimeInstanceID: runtime.id.objectID
            )))
        }
        content = NetworkSidebarContent(catalog: catalog)
    }

    private func start(_ item: NetworkTimelineItem) async throws -> String {
        let model = store.model(for: item.id.objectID)
        model.send("hi")
        let id = try #require(model.turns.last?.id)
        try await transport.wait(for: .run(id, prompt: "hi"))
        return id
    }

    private func request(_ id: String, status: NetworkTurnPermission.Status = .pending) -> NetworkTurnPermission {
        .init(id: id, toolCallID: "t", title: "Run", status: status)
    }

    @Test func `the Node and requests take precedence over a running or limited Timeline`() async throws {
        let item = content.timelines[0]
        func state(_ status: NetworkEntityStatus) -> NetworkTimelineActivity {
            store.activity(for: .init(timeline: item.timeline, runtime: nil, subtitle: item.subtitle, status: status, isAmbiguous: false))
        }
        let limited = NetworkEntityStatus.degraded("missing")
        #expect(state(limited) == .limited)
        let id = try await start(item)
        #expect(state(limited) == .running)
        transport.emit(.init(sequence: 1, permissions: [request("1")]), for: id)
        try await eventually("approval") { state(limited) == .waiting(answerSent: false) }
        #expect(state(.offline) == .offline)
        #expect(state(.incompatible(protocolMajor: 5)) == .incompatible)
        transport.emit(.init(sequence: 2, permissions: [request("1", status: .unavailable)]), for: id)
        try await eventually("missed request") { state(limited) == .attention(.undecided) }
        store.setVisibleTimeline(item.id.objectID, in: window)
        store.setVisibleTimeline(nil, in: window)
        #expect(state(limited) == .running)
        transport.emit(.init(sequence: 3, outcome: .completed), for: id)
        try await eventually("finished") { store.activity(for: item) == .finished }
        #expect(state(limited) == .limited)
    }

    @Test func `a Turn that ended while visible stays read and closing removes a mark`() async throws {
        let a = content.timelines[0], b = content.timelines[1]
        store.setVisibleTimeline(a.id.objectID, in: window)
        let first = try await start(a), second = try await start(b)
        transport.emit(.init(sequence: 1, outcome: .completed), for: first)
        transport.emit(.init(sequence: 1, outcome: .completed), for: second)
        try await eventually("both finished") {
            store.activity(for: a) == .quiet && store.activity(for: b) == .finished
        }
        store.setVisibleTimeline(nil, in: window)
        #expect(store.activity(for: a) == .quiet)
        store.close(b.id.objectID)
        #expect(store.activity(for: b) == .quiet)
    }

    @Test func `an old Turn from history has no unread mark`() async {
        let item = content.timelines[0]
        transport.historyResults = [.success(.init(entries: [
            .init(clientTurnID: "past", content: .outcome(.completed), timestamp: .now)
        ]))]
        await store.model(for: item.id.objectID).loadNewest()
        #expect(store.activity(for: item) == .quiet)
    }

    @Test func `a later busy refusal cannot hide a request on the running Turn`() async throws {
        let item = content.timelines[0]
        let first = try await start(item)
        defer { store.close(item.id.objectID) }
        transport.emit(.init(sequence: 1, permissions: [request("approve")]), for: first)
        try await eventually("request") { !store.attention(in: content).approvals.isEmpty }
        transport.runFailures = [.init(reasonCode: "timelineBusy", isRetryable: true)]
        _ = try await start(item)
        try await eventually("refusal") {
            if case .refused = store.model(for: item.id.objectID).turns.last?.phase { true } else { false }
        }
        #expect(store.activity(for: item) == .waiting(answerSent: false))
        #expect(store.attention(in: content).approvals.map(\.turn.id) == [first])
    }

    @Test func `a refusal survives a visit until retry`() async throws {
        let item = content.timelines[0]
        transport.runFailures = [.init(reasonCode: "timelineBusy", isRetryable: true)]
        let id = try await start(item)
        try await eventually("refusal") { store.activity(for: item) == .attention(.refused) }
        store.setVisibleTimeline(item.id.objectID, in: window)
        #expect(store.activity(for: item) == .attention(.refused))
        store.model(for: item.id.objectID).retry(id)
        #expect(store.activity(for: item) == .running)
        store.close(item.id.objectID)
    }

    @Test func `groups keep sidebar order and send each answer through the shared model`() async throws {
        let items = content.timelines
        let d = try await start(items[3])
        let c = try await start(items[2])
        let b = try await start(items[1])
        let a = try await start(items[0])
        defer { for item in items { store.close(item.id.objectID) } }
        transport.emit(.init(sequence: 1, permissions: [request("1")]), for: d)
        transport.emit(.init(sequence: 1, outcome: .failed(reasonCode: nil, message: nil)), for: c)
        transport.emit(.init(sequence: 1, permissions: [request("1"), request("2")]), for: a)
        try await eventually("the three groups") {
            let page = store.attention(in: content)
            return page.approvals.count == 3 && page.issues.count == 1
        }
        let page = store.attention(in: content)
        #expect(page.approvals.map(\.turn.id) == [a, a, d])
        #expect(Set(page.approvals.map(\.id)).count == 3)
        #expect(page.issues.map(\.turn.id) == [c])
        #expect(page.running.map(\.turn.id) == [b])
        let entry = page.approvals[0]
        let arrival = try #require(entry.askedAt)
        #expect(entry.ageInSeconds(at: arrival + 47) == 40)
        let permission = try #require(entry.permission)
        await entry.model.answer(permission, in: a, approved: true)
        #expect(store.model(for: items[0].id.objectID).isAnswerSent(permission, in: a))
        #expect(store.attention(in: content).approvals.map(\.isAnswerSent) == [true, false, false])
        #expect(store.activity(for: items[0]) == .waiting(answerSent: false))
        store.setVisibleTimeline(items[2].id.objectID, in: window)
        #expect(store.attention(in: content).issues.isEmpty)
    }

    @Test func `a replayed request has no invented age`() async throws {
        let item = content.timelines[0]
        transport.historyResults = [.success(.init(entries: [
            .init(clientTurnID: "other", content: .prompt("hi"), timestamp: .now, turnIsRunning: true)
        ]))]
        transport.emit(.init(sequence: 1, permissions: [request("1")]), for: "other", loseLive: true)
        await store.model(for: item.id.objectID).loadNewest()
        try await eventually("replay") { !store.attention(in: content).approvals.isEmpty }
        #expect(store.attention(in: content).approvals[0].ageInSeconds(at: .now) == nil)
        store.close(item.id.objectID)
    }
}
