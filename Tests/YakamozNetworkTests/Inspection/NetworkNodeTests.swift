import Foundation
import Testing
@testable import YakamozNetwork

@Suite("Network page")
struct NetworkNodeTests {
    private func timeline(_ provider: String, runtime: UUID, workspace: UUID, isPrivate: Bool = false) -> NetworkTimelineRef {
        NetworkTimelineRef(
            key: TestEntities.key(UUID(), provider: provider), title: isPrivate ? "Hidden" : "Release",
            isArchived: false, isPrivate: isPrivate, runtimeInstanceID: runtime, attachedWorkspaceIDs: [workspace],
            provenance: .init(providerID: provider), compatibility: TestEntities.compatibility()
        )
    }

    @Test func reverseLookupUsesTheExactExecutorAndRetainsListedTimelines() throws {
        var catalog = NetworkCatalogState()
        let files = TestEntities.workspace(key: TestEntities.key(UUID(), provider: "storage"), uri: "file:///repo")
        catalog.insert(.workspace(files))
        let runtime = UUID()
        var keys: [NetworkObjectKey] = []
        for provider in ["computer-A", "computer-B"] {
            let executor = TestEntities.runtime(key: TestEntities.key(runtime, provider: provider), name: "Builder")
            catalog.insert(.runtime(executor))
            let item = timeline(provider, runtime: runtime, workspace: files.key.objectID)
            catalog.insert(.timeline(item))
            catalog.apply(.deadvertised(item.key))
            keys.append(item.key)
        }
        let index = NetworkInventory(catalog)
        for key in keys {
            let executor = try #require(catalog.runtimes[TestEntities.key(runtime, provider: key.providerID)])
            #expect(index.timelines(using: executor).map(\.key) == [key])
        }
        #expect(Set(index.timelines(attachedTo: files).map(\.key)) == Set(keys))
        let names = index.machines.map { index.name(of: $0) }
        #expect(Set(names) == ["computer-A", "computer-B", "storage"])
    }

    @Test func privateTitlesAndAmbiguousAttachmentsStayOutOfEveryResourceList() throws {
        var catalog = NetworkCatalogState()
        let executor = TestEntities.runtime(key: TestEntities.key(UUID(), provider: "mac"), name: "Builder")
        catalog.insert(.runtime(executor))
        let id = UUID()
        let first = TestEntities.workspace(key: TestEntities.key(id, provider: "one"), uri: "file:///repo")
        let second = TestEntities.workspace(key: TestEntities.key(id, provider: "two"), uri: "file:///repo")
        catalog.insert(.workspace(first))
        let hidden = timeline("mac", runtime: executor.key.objectID, workspace: id, isPrivate: true)
        catalog.insert(.timeline(hidden))
        let initial = NetworkInventory(catalog)
        #expect(initial.machines.flatMap(\.timelines).isEmpty)
        #expect(initial.timelines(using: executor).isEmpty)
        #expect(initial.timelines(attachedTo: first).isEmpty)
        let visible = timeline("mac", runtime: executor.key.objectID, workspace: id)
        catalog.insert(.timeline(visible))
        catalog.insert(.workspace(second))
        let conflicting = NetworkInventory(catalog)
        for files in [first, second] {
            #expect(conflicting.ambiguousWorkspaceIDs.contains(id))
            #expect(conflicting.timelines(attachedTo: files).isEmpty)
        }
        catalog.apply(.providerEvicted(providerID: "two"))
        let resolved = NetworkInventory(catalog)
        #expect(resolved.timelines(attachedTo: first).map(\.key) == [visible.key])
        #expect(resolved.timelines(attachedTo: second).isEmpty)
    }

    @Test func joinsProvidersByStableIDAndIncludesUnadvertisedAndUnknownObjects() throws {
        let node = UUID()
        var catalog = NetworkCatalogState()
        for provider in ["one", "two"] {
            catalog.insert(.runtime(TestEntities.runtime(key: .init(objectID: UUID(), providerID: provider), name: provider, nodeID: node)))
        }
        catalog.insert(.timeline(TestEntities.timeline(key: .init(objectID: UUID(), providerID: "two"), title: "Listed")))
        catalog.insert(.workspace(TestEntities.workspace(key: .init(objectID: UUID(), providerID: "one"), uri: "file:///a")))
        catalog.insert(.runtime(TestEntities.runtime(key: .init(objectID: UUID(), providerID: "third"), name: "Other", compatible: false)))
        let nodes = NetworkNode.groups(in: catalog)
        #expect(nodes.count == 2)
        let known = try #require(nodes.first { $0.nodeID == node })
        #expect(known.providers == ["one", "two"])
        #expect(known.timelines.map(\.title) == ["Listed"])
        #expect(known.workspaces.count == 1)
        #expect(!known.hasWarning)
        #expect(nodes.first { $0.nodeID == nil }?.hasWarning == true)
    }
}
