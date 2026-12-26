import Foundation
import Testing
@testable import YakamozNetwork

@Suite("Network page")
struct NetworkNodeTests {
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
