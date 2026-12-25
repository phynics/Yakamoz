import Foundation
import Testing
@testable import YakamozNetwork

@Suite("NetworkCatalogState")
struct NetworkCatalogStateTests {
    private let runtimeID = UUID()
    private let timelineID = UUID()
    private let workspaceID = UUID()

    @Test("Advertise adds each kind to its bucket")
    func advertiseAdds() {
        var catalog = NetworkCatalogState()
        let runtimeKey = TestEntities.key(runtimeID)
        let runtime = TestEntities.runtime(key: runtimeKey, name: "Ada")

        catalog.apply(.discovered(.runtime(runtime)))
        catalog.apply(.discovered(.timeline(TestEntities.timeline(key: TestEntities.key(timelineID), title: "T", runtimeInstanceID: runtimeID))))
        catalog.apply(.discovered(.workspace(TestEntities.workspace(key: TestEntities.key(workspaceID), uri: "ws://one"))))

        #expect(catalog.runtimes[runtimeKey] == runtime)
        #expect(catalog.timelines.count == 1)
        #expect(catalog.workspaces.count == 1)
        #expect(!catalog.isEmpty)
    }

    @Test("Re-advertising the same key replaces the snapshot")
    func duplicateAdvertiseReplaces() {
        var catalog = NetworkCatalogState()
        let key = TestEntities.key(runtimeID)

        catalog.apply(.discovered(.runtime(TestEntities.runtime(key: key, name: "Old"))))
        catalog.apply(.discovered(.runtime(TestEntities.runtime(key: key, name: "New"))))

        #expect(catalog.runtimes.count == 1)
        #expect(catalog.runtimes[key]?.name == "New")
    }

    @Test("Deadvertise removes only the addressed provider-scoped object")
    func deadvertiseRemovesOne() {
        var catalog = NetworkCatalogState()
        let removedKey = TestEntities.key(runtimeID, provider: "p1")
        let keptKey = TestEntities.key(runtimeID, provider: "p2")

        catalog.apply(.discovered(.runtime(TestEntities.runtime(key: removedKey, name: "Removed"))))
        catalog.apply(.discovered(.runtime(TestEntities.runtime(key: keptKey, name: "Kept"))))
        catalog.apply(.deadvertised(removedKey))

        #expect(catalog.runtimes[removedKey] == nil)
        #expect(catalog.runtimes[keptKey] != nil)
    }

    @Test("Provider eviction clears that provider only")
    func providerEvictionClearsOneProvider() {
        var catalog = NetworkCatalogState()
        let firstKey = TestEntities.key(runtimeID, provider: "p1")
        let secondKey = TestEntities.key(runtimeID, provider: "p2")

        catalog.apply(.discovered(.runtime(TestEntities.runtime(key: firstKey, name: "First"))))
        catalog.apply(.discovered(.runtime(TestEntities.runtime(key: secondKey, name: "Second"))))
        catalog.apply(.providerEvicted(providerID: "p1"))

        #expect(catalog.runtimes[firstKey] == nil)
        #expect(catalog.runtimes[secondKey] != nil)
    }

    @Test("Incompatible objects are retained and flagged, never dropped")
    func incompatibleRetained() {
        var catalog = NetworkCatalogState()
        let key = TestEntities.key(runtimeID)

        catalog.apply(.discovered(.runtime(TestEntities.runtime(key: key, name: "Legacy", compatible: false))))

        #expect(catalog.runtimes.count == 1)
        #expect(catalog.runtimes[key]?.compatibility.isCompatible == false)
    }

    @Test("object(for:) resolves whichever kind holds the key")
    func objectLookup() {
        var catalog = NetworkCatalogState()
        let key = TestEntities.key(workspaceID)
        let workspace = TestEntities.workspace(key: key, uri: "ws://one")

        catalog.apply(.discovered(.workspace(workspace)))

        #expect(catalog.object(for: key) == .workspace(workspace))
        #expect(catalog.object(for: TestEntities.key(UUID())) == nil)
    }

    @Test("Connection-lost events leave the catalog untouched")
    func connectionLostIgnored() {
        var catalog = NetworkCatalogState()
        let key = TestEntities.key(runtimeID)
        catalog.apply(.discovered(.runtime(TestEntities.runtime(key: key, name: "Ada"))))

        catalog.apply(.connectionLost(reason: "boom"))

        #expect(catalog.runtimes.count == 1)
    }
}
