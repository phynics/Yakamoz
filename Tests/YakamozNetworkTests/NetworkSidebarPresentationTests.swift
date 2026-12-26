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

    @Test func oneGroupSurvivesAProviderRestartAndUsesAllItsRuntimeNames() {
        let node = UUID()
        var data = NetworkCatalogState()
        func addProvider(_ provider: String) {
            data.insert(.runtime(TestEntities.runtime(
                key: TestEntities.key(runtimeID, provider: provider), name: "Swift", nodeID: node
            )))
            data.insert(.runtime(TestEntities.runtime(
                key: TestEntities.key(UUID(), provider: provider), name: "Ada", nodeID: node
            )))
        }
        addProvider("old")
        data.insert(.timeline(timeline("Zebra", provider: "old")))
        let before = NetworkSidebarContent(catalog: data).timelineList(groupedByNode: true)
        addProvider("new")
        // Even without its operating Runtime, a list result can use another Runtime on that provider.
        data.insert(.timeline(timeline("Apple", provider: "new", runtime: false)))
        let overlap = NetworkSidebarContent(catalog: data).timelineList(groupedByNode: true)
        #expect(overlap.groups.count == 1)
        #expect(overlap.groups.first?.title == "\(node.uuidString.prefix(8)) · Ada, Swift")
        #expect(overlap.groups.first?.timelines.map(\.timeline.title) == ["Apple", "Zebra"])
        data.apply(.providerEvicted(providerID: "old"))
        let after = NetworkSidebarContent(catalog: data).timelineList(groupedByNode: true)
        #expect(before.groups.map(\.id) == after.groups.map(\.id))
        #expect(NetworkSidebarContent(catalog: data).timelineList(filter: node.uuidString).groups.count == 1)
    }

    @Test func fallbackProvidersWithTheSamePrefixStaySeparate() {
        let data = catalog(timeline("One", provider: "provider-1"), timeline("Two", provider: "provider-2"),
                           providers: ["provider-1", "provider-2"])
        let content = NetworkSidebarContent(catalog: data)
        #expect(content.timelineList().groups.count == 1)
        let grouped = content.timelineList(groupedByNode: true)
        #expect(Set(grouped.groups.map(\.id)).count == 2)
        #expect(Set(grouped.groups.map(\.title)).count == 2)
        #expect(content.timelineList(filter: "provider-2").groups.first?.timelines.map(\.timeline.title) == ["Two"])
    }

    @Test func advertisedNodeSurvivesRestartWithoutARuntime() {
        let node = UUID()
        let id = UUID()
        func row(_ provider: String) -> NetworkTimelineRef {
            TestEntities.timeline(key: TestEntities.key(id, provider: provider), title: "Build", nodeID: node)
        }
        let current = row("new")
        let old = row("old")
        let before = NetworkSidebarContent(catalog: catalog(old, providers: [])).timelineList(groupedByNode: true)
        // NetworkClientSession moves the open session to the new key when the old provider goes away.
        let content = NetworkSidebarContent(catalog: catalog(current, providers: []), openSessions: [current.key: .timeline(current)])
        let result = content.timelineList(groupedByNode: true, filter: node.uuidString)
        #expect(result.groups.map(\.id) == [.node(node)])
        #expect(result.groups.map(\.id) == before.groups.map(\.id))
        #expect(result.groups.first?.timelines.map(\.id) == [current.key])
        let waiting = content.timelineList(groupedByNode: true, filter: "other", waiting: [current.key])
        #expect(waiting.groups.first?.timelines.map(\.id) == [current.key])
    }

    @Test func filterMatchesTitleRuntimeAndFullNodeIDWithoutHidingApprovals() {
        let node = UUID()
        let pending = timeline("Approval", provider: "remote")
        var data = catalog(timeline("Résumé"), pending, providers: [])
        data.insert(.runtime(TestEntities.runtime(key: TestEntities.key(runtimeID, provider: "p1"),
                                                  name: "Build Agent", nodeID: node)))
        let content = NetworkSidebarContent(catalog: data)
        for query in [" résu ", "aGENT", node.uuidString.lowercased(), String(node.uuidString.prefix(8))] {
            #expect(content.timelineList(filter: query).groups.first?.timelines.map(\.timeline.title) == ["Résumé"])
        }
        #expect(content.timelineList(filter: " \n ").groups.first?.timelines.count == 2)
        #expect(content.timelineList(filter: "unmatched").groups.isEmpty)
        let onlyApproval = content.timelineList(groupedByNode: true, filter: "unmatched", waiting: [pending.key])
        #expect(onlyApproval.noMatches)
        #expect(onlyApproval.groups.flatMap(\.timelines).map(\.id) == [pending.key])
        let both = content.timelineList(filter: "agent", waiting: [pending.key])
        #expect(!both.noMatches)
        #expect(both.groups.flatMap(\.timelines).map(\.timeline.title) == ["Approval", "Résumé"])
        #expect(content.timelineList(filter: "approval", waiting: [pending.key]).groups.first?.timelines.count == 1)
    }

    @Test func searchFindsOnlyLiveNetworkObjectsAndMatchesURI() {
        let workspace = TestEntities.workspace(key: .init(objectID: UUID(), providerID: "p1"), uri: "file:///Volumes/Ada/Build")
        var data = catalog(timeline("Compile"))
        data.insert(.workspace(workspace))
        let content = NetworkSidebarContent(catalog: data)
        #expect(content.networkMatches("  ADA ").count == 2)
        #expect(content.networkMatches("/ada/build").map(\.id) == [.workspace(workspace.key)])
        #expect(content.networkMatches("").isEmpty)
        let gone = NetworkSidebarContent(catalog: .init(), openSessions: [workspace.key: .workspace(workspace)])
        #expect(gone.networkMatches("build").isEmpty)
    }

    @Test func filterKeepsWaitingTimelineAmongSixty() {
        var data = NetworkCatalogState()
        let rows = (1...60).map { timeline("Task \($0)") }
        for row in rows { data.insert(.timeline(row)) }
        let list = NetworkSidebarContent(catalog: data).timelineList(filter: "Task 13", waiting: [rows[59].key])
        #expect(list.groups.flatMap(\.timelines).map(\.timeline.title) == ["Task 13", "Task 60"])
    }
}
