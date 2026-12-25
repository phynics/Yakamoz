import Foundation
import Testing
@testable import YakamozNetwork

@Suite("Network sidebar")
struct NetworkSidebarPresentationTests {
    private let runtimeID = UUID()

    private func timeline(_ title: String, provider: String = "p1", runtime: Bool = true) -> NetworkTimelineRef {
        TestEntities.timeline(
            key: TestEntities.key(UUID(), provider: provider), title: title, runtimeInstanceID: runtime ? runtimeID : nil
        )
    }

    private func catalog(_ timelines: NetworkTimelineRef..., providers: [String] = ["p1"]) -> NetworkCatalogState {
        var catalog = NetworkCatalogState()
        for provider in providers {
            catalog.insert(.runtime(TestEntities.runtime(key: TestEntities.key(runtimeID, provider: provider), name: "Ada")))
        }
        for timeline in timelines { catalog.insert(.timeline(timeline)) }
        return catalog
    }

    @Test func `lists Timelines by title with the Runtime as subtitle`() {
        let content = NetworkSidebarContent(catalog: catalog(timeline("b"), timeline("A")))
        #expect(content.timelines.map(\.timeline.title) == ["A", "b"])
        #expect(content.timelines.map(\.subtitle) == ["Ada", "Ada"])
        #expect(content.timelines.map(\.status) == [.live, .live])
        #expect(content.runtimes.map(\.name) == ["Ada"])
    }

    @Test func `names the Node when there is more than one`() {
        let content = NetworkSidebarContent(
            catalog: catalog(timeline("a"), timeline("b", provider: "p2"), providers: ["p1", "p2"])
        )
        #expect(content.timelines.map(\.subtitle) == ["Ada · p1", "Ada · p2"])
    }

    @Test func `a Timeline without a Runtime stays visible and says why`() {
        let content = NetworkSidebarContent(catalog: catalog(timeline("a", runtime: false)))
        #expect(content.timelines.map(\.subtitle) == ["No Runtime"])
        #expect(content.timelines[0].status.explanation?.contains("cannot run Turns") == true)
    }

    @Test func `a Timeline says why when its opened Runtime left the network`() {
        let runtime = TestEntities.runtime(key: TestEntities.key(runtimeID, provider: "p1"), name: "Ada")
        let content = NetworkSidebarContent(catalog: catalog(timeline("a"), providers: []), openSessions: [runtime.key: .runtime(runtime)])
        #expect(content.timelines.map(\.subtitle) == ["Ada"])
        #expect(content.timelines[0].status.explanation?.contains("cannot run Turns") == true)
    }

    @Test func `an opened Timeline stays visible as offline`() {
        let gone = timeline("gone")
        let content = NetworkSidebarContent(catalog: catalog(timeline("live")), openSessions: [gone.key: .timeline(gone)])
        #expect(content.timelines.map(\.status) == [.offline, .live])
        #expect(content.isOffline(gone.key))
    }

    @Test func `a live object is not repeated for its open session`() {
        let open = timeline("open")
        let content = NetworkSidebarContent(catalog: catalog(open), openSessions: [open.key: .timeline(open)])
        #expect(content.timelines.count == 1)
        #expect(content.offlineKeys.isEmpty)
    }
}
