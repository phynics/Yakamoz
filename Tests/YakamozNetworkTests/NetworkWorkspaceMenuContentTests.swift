import Foundation
import Testing
@testable import YakamozNetwork

/// Issue #68: what the Workspaces menu of a Timeline shows.
@Suite("Network Workspace menu content")
struct NetworkWorkspaceMenuContentTests {
    private let present = TestEntities.workspace(key: TestEntities.key(UUID()), uri: "file:///work/app")
    private let other = TestEntities.workspace(key: TestEntities.key(UUID()), uri: "file:///work/lib")

    private func catalog(_ workspaces: NetworkWorkspaceRef...) -> NetworkCatalogState {
        var catalog = NetworkCatalogState()
        for workspace in workspaces { catalog.insert(.workspace(workspace)) }
        return catalog
    }

    @Test func `an attached Workspace that left the network stays in the menu`() {
        let missing = UUID()
        let alone = NetworkWorkspaceMenuContent(catalog: catalog(), attachedIDs: [missing])
        #expect(alone.attached.map(\.id) == [missing])
        #expect(alone.label == "Unavailable Workspace")

        let content = NetworkWorkspaceMenuContent(
            catalog: catalog(present, other), attachedIDs: [missing, present.key.objectID]
        )
        #expect(content.attached.map(\.id) == [present.key.objectID, missing])
        #expect(content.attached.map(\.displayName) == ["app", "Unavailable Workspace"])
        #expect(content.available == [other])
        #expect(content.label == "2 Workspaces")
    }

    @Test func `an attached Workspace that two providers offer stays unresolved`() {
        let copy = TestEntities.workspace(
            key: TestEntities.key(present.key.objectID, provider: "provider.two"), uri: "file:///other/name"
        )
        let content = NetworkWorkspaceMenuContent(
            catalog: catalog(present, copy), attachedIDs: [present.key.objectID]
        )
        #expect(content.attached.map(\.id) == [present.key.objectID])
        #expect(content.available.isEmpty)
        #expect(content.attached.first?.workspace == nil)
        #expect(content.attached.first?.isAmbiguous == true)
        #expect(content.label == "Ambiguous Workspace")
    }

    @Test func approvalDoesNotFollowAReplacementOrAnAmbiguousOwner() {
        let next = TestEntities.workspace(
            key: TestEntities.key(present.key.objectID, provider: "new"), uri: present.uri
        )
        let changed = TestEntities.workspace(key: present.key, uri: "file:///other")
        let first = NetworkWorkspaceMenuContent(catalog: catalog(present), attachedIDs: [])
        #expect(first.canConfirm(present))
        for current in [catalog(next), catalog(present, next), catalog(changed), catalog()] {
            #expect(!NetworkWorkspaceMenuContent(catalog: current, attachedIDs: []).canConfirm(present))
        }
    }

    @Test func `a new status of a Workspace asks for a refresh`() {
        let unavailable = TestEntities.workspace(key: present.key, uri: present.uri, effectiveStatus: .unavailable)
        let incompatible = TestEntities.workspace(key: present.key, uri: present.uri, compatible: false)
        let key = NetworkWorkspaceMenuContent(catalog: catalog(present), attachedIDs: []).refreshKey
        #expect(NetworkWorkspaceMenuContent(catalog: catalog(present), attachedIDs: []).refreshKey == key)
        #expect(NetworkWorkspaceMenuContent(catalog: catalog(unavailable), attachedIDs: []).refreshKey != key)
        #expect(NetworkWorkspaceMenuContent(catalog: catalog(incompatible), attachedIDs: []).refreshKey != key)
    }
}
