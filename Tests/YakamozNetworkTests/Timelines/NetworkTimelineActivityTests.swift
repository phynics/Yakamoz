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
}
