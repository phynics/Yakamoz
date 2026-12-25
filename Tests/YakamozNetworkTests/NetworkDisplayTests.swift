import Foundation
import Testing
@testable import YakamozNetwork

@Suite("NetworkDisplay")
struct NetworkDisplayTests {
    // MARK: - Entity status

    @Test("Incompatibility outranks offline, which outranks a failed backend")
    func runtimeStatusPrecedence() {
        let key = TestEntities.key(UUID())
        let failedIncompatible = TestEntities.runtime(key: key, name: "Ada", health: .failed, compatible: false)
        let failed = TestEntities.runtime(key: key, name: "Ada", health: .failed)
        let healthy = TestEntities.runtime(key: key, name: "Ada")

        #expect(NetworkEntityStatus.of(failedIncompatible, isOffline: true) == .incompatible(protocolMajor: 2))
        #expect(NetworkEntityStatus.of(failed, isOffline: true) == .offline)
        #expect(NetworkEntityStatus.of(failed, isOffline: false).label == "Degraded")
        #expect(NetworkEntityStatus.of(healthy, isOffline: false) == .live)
        #expect(NetworkEntityStatus.live.explanation == nil)
    }

    @Test("The incompatibility reason says which side is out of date")
    func incompatibilityReasons() {
        #expect(NetworkEntityStatus.incompatible(protocolMajor: 2).explanation
            == "Its Node runs an older Gnostic (protocol 2). Yakamoz needs protocol 3, so upgrade the Node.")
        #expect(NetworkEntityStatus.incompatible(protocolMajor: 4).explanation
            == "Its Node runs a newer Gnostic (protocol 4). Yakamoz needs protocol 3, so upgrade Yakamoz.")
        #expect(NetworkEntityStatus.incompatible(protocolMajor: nil).explanation
            == "Its Node did not advertise a protocol version. Yakamoz needs protocol 3.")
    }

    @Test("An unusable workspace is degraded with its effective-status description")
    func workspaceStatus() {
        let key = TestEntities.key(UUID())
        let unavailable = TestEntities.workspace(key: key, uri: "file:///w", effectiveStatus: .unsupported)

        #expect(NetworkEntityStatus.of(unavailable, isOffline: false)
            == .degraded(NetworkWorkspaceEffectiveStatus.unsupported.displayDescription))
        #expect(NetworkEntityStatus.of(TestEntities.workspace(key: key, uri: "file:///w"), isOffline: false) == .live)
    }

    // MARK: - Chat availability

    @Test("A disconnected client blocks sending before any timeline state")
    func disconnectedBlocks() {
        let availability = NetworkChatAvailability.resolve(
            connection: .connecting,
            status: .incompatible(protocolMajor: 9),
            isArchived: true
        )
        #expect(availability.reason?.contains("Not connected") == true)
    }

    @Test("Offline, incompatible, and archived timelines block; live and degraded are ready")
    func timelineStateBlocks() {
        #expect(NetworkChatAvailability.resolve(connection: .online, status: .offline, isArchived: false).reason != nil)
        #expect(NetworkChatAvailability.resolve(connection: .online, status: .incompatible(protocolMajor: nil), isArchived: false).reason != nil)
        #expect(NetworkChatAvailability.resolve(connection: .online, status: .live, isArchived: true).reason == "This timeline is archived.")
        #expect(NetworkChatAvailability.resolve(connection: .online, status: .live, isArchived: false) == .ready)
        #expect(NetworkChatAvailability.resolve(connection: .online, status: .degraded("x"), isArchived: false) == .ready)
    }

    @Test func `without a Runtime the history is readable but no Turn can start`() {
        let missing = NetworkChatAvailability.resolve(connection: .online, status: .live, isArchived: false, hasRuntime: false)
        #expect(missing.reason?.contains("cannot run Turns") == true)
        #expect(missing.canReadHistory)
        #expect(NetworkChatAvailability.resolve(connection: .online, status: .live, isArchived: true).canReadHistory)
        #expect(!NetworkChatAvailability.resolve(connection: .online, status: .offline, isArchived: false).canReadHistory)
    }

    // MARK: - Display strings

    @Test("Workspace display names prefer the last path component, then the host")
    func workspaceDisplayName() {
        let key = TestEntities.key(UUID())
        #expect(TestEntities.workspace(key: key, uri: "file:///Users/me/My%20Repo").displayName == "My Repo")
        #expect(TestEntities.workspace(key: key, uri: "gnostic://echo-host").displayName == "echo-host")
        #expect(TestEntities.workspace(key: key, uri: "not a uri").displayName == "not a uri")
    }

    @Test("Enum labels never leak raw values")
    func enumLabels() {
        #expect(NetworkWorkspaceTrustLevel.readOnly.displayName == "Read-only")
        #expect(NetworkBackendHealth.healthy.displayName == "Healthy")
        #expect(NetworkConnectionState.failed("boom").shortLabel == "Disconnected")
        #expect(NetworkConnectionState.retrying(attempt: 3, nextAttemptAt: nil).shortLabel == "Reconnecting…")
    }

    // MARK: - Catalog relationships

    @Test("A workspace lists every timeline it is attached to")
    func timelinesAttachedToWorkspace() {
        let workspaceID = UUID()
        let workspace = TestEntities.workspace(key: TestEntities.key(workspaceID, provider: "p1"), uri: "file:///w")
        let attached = NetworkTimelineRef(
            key: TestEntities.key(UUID(), provider: "p1"),
            title: "Attached",
            isArchived: false,
            isPrivate: false,
            runtimeInstanceID: nil,
            attachedWorkspaceIDs: [workspaceID],
            provenance: NetworkProvenance(providerID: "p1"),
            compatibility: TestEntities.compatibility()
        )
        let detached = NetworkTimelineRef(
            key: TestEntities.key(UUID(), provider: "p2"),
            title: "Detached",
            isArchived: false,
            isPrivate: false,
            runtimeInstanceID: nil,
            attachedWorkspaceIDs: [UUID()],
            provenance: NetworkProvenance(providerID: "p2"),
            compatibility: TestEntities.compatibility()
        )
        var catalog = NetworkCatalogState()
        catalog.apply(.discovered(.workspace(workspace)))
        catalog.apply(.discovered(.timeline(attached)))
        catalog.apply(.discovered(.timeline(detached)))

        #expect(catalog.timelines(attachedTo: workspace).map(\.title) == ["Attached"])
    }

    @Test("A timeline resolves its Runtime only under the same provider")
    func runtimeForTimeline() {
        let runtimeID = UUID()
        let runtime = TestEntities.runtime(key: TestEntities.key(runtimeID, provider: "p1"), name: "Ada")
        let timeline = TestEntities.timeline(key: TestEntities.key(UUID(), provider: "p1"), title: "T", runtimeInstanceID: runtimeID)
        let foreign = TestEntities.timeline(key: TestEntities.key(UUID(), provider: "p2"), title: "F", runtimeInstanceID: runtimeID)
        var catalog = NetworkCatalogState()
        catalog.apply(.discovered(.runtime(runtime)))

        #expect(catalog.runtime(for: timeline)?.name == "Ada")
        #expect(catalog.runtime(for: foreign) == nil)
    }

    @Test func `a Workspace says when its tool list is not complete`() {
        func note(_ names: [String], complete: Bool) -> String? {
            NetworkWorkspaceRef(
                key: TestEntities.key(UUID()), uri: "file:///project", trustLevel: .full, status: .active,
                effectiveStatus: .available, toolNames: names, toolsComplete: complete,
                provenance: NetworkProvenance(providerID: "provider.one"), compatibility: TestEntities.compatibility()
            ).toolsNote
        }
        #expect(note(["Grep"], complete: true) == nil)
        #expect(note(["Grep"], complete: false) == "More tools are not listed.")
        #expect(note([], complete: true) == "No tools advertised.")
        #expect(note([], complete: false) == "The advertisement of this Workspace does not list its tools.")
    }
}
