import Foundation
import Testing
@testable import YakamozNetwork

@Suite("Timeline composition")
struct NetworkCompositionTests {
    let node = UUID()
    let runtime = TestEntities.key(UUID(), provider: "laptop")
    let files = TestEntities.key(UUID(), provider: "library")
    let timelineKey = TestEntities.key(UUID(), provider: "laptop")

    private func timeline(_ ids: [UUID] = []) -> NetworkTimelineRef {
        NetworkTimelineRef(
            key: timelineKey, title: "Notes", isArchived: false, isPrivate: false,
            runtimeInstanceID: runtime.objectID, attachedWorkspaceIDs: ids,
            provenance: .init(providerID: runtime.providerID), compatibility: TestEntities.compatibility()
        )
    }

    private func catalog(_ timeline: NetworkTimelineRef) -> NetworkCatalogState {
        var result = NetworkCatalogState()
        result.insert(.timeline(timeline))
        result.insert(.runtime(TestEntities.runtime(key: runtime, name: "Ada", nodeID: node)))
        return result
    }

    @Test func advertisementLossAloneKeepsTheHolderAndEveryAttachmentIsRequired() {
        let item = timeline([files.objectID])
        var data = catalog(item)
        data.insert(.workspace(TestEntities.workspace(key: files, uri: "file:///app")))
        data.apply(.deadvertised(item.key))
        #expect(NetworkCompositionCatalog(data).composition(of: item).hold == nil)
        let unavailable = NetworkCompositionCatalog(data, effective: [files.objectID: .unavailable])
        #expect(unavailable.composition(of: item).hold == .parts(["app"]))
        data.apply(.providerEvicted(providerID: files.providerID))
        let index = NetworkCompositionCatalog(data)
        #expect(index.composition(of: item, lookingUp: true).hold == .checking)
        #expect(index.composition(of: item).hold == .parts(["Workspace \(files.objectID.uuidString.prefix(8))"]))
        data.apply(.providerEvicted(providerID: runtime.providerID))
        #expect(NetworkCompositionCatalog(data).composition(of: item).hold == .holder)
    }

    @Test func missingExecutorLeavesHistoryReadableAndRestoringItDoesNotChangeHolder() {
        let item = timeline()
        var data = catalog(item)
        data.apply(.deadvertised(runtime))
        let parts = NetworkCompositionCatalog(data).composition(of: item, lastOwner: node)
        #expect(parts.holder == String(node.uuidString.prefix(8)))
        #expect(parts.hold == .parts(["Executor"]))
        #expect(parts.holderAvailable)
        #expect(NetworkCompositionCatalog(catalog(item)).composition(of: item).hold == nil)
    }

    @Test func oneMachineAndNoClaimAboutModelOrPath() {
        let item = timeline()
        let parts = NetworkCompositionCatalog(catalog(item)).composition(of: item)
        #expect(parts.holder == String(node.uuidString.prefix(8)))
        #expect(parts.executor?.key == runtime)
        #expect(parts.summary == "All on \(parts.holder)")
        #expect(parts.machineCount == 1)
        #expect(parts.hold == nil)
    }

    @Test func disagreeingMachineIDsCannotMakeAnExecutorReady() {
        let item = TestEntities.timeline(key: timelineKey, title: "Conflict",
                                         runtimeInstanceID: runtime.objectID, nodeID: UUID())
        let data = catalog(item)
        let parts = NetworkCompositionCatalog(data).composition(of: item)
        #expect(!parts.executorAvailable)
        #expect(parts.hold == .parts(["Executor"]))
        #expect(!parts.summary.hasPrefix("All on"))
        #expect(data.runtime(for: item) == nil)
    }

    @Test func aMachineCountNeverClaimsAnUnresolvedOwnerIsLocal() {
        let item = timeline([files.objectID])
        let parts = NetworkCompositionCatalog(catalog(item)).composition(of: item)
        #expect(parts.machineCount == 1)
        #expect(parts.summary == "1 known machine")
        #expect(parts.workspaces.first?.machine == nil)
        #expect(parts.hold != nil)
    }

    @Test func aWorkspaceOnlyProviderCanIdentifyItsMachine() {
        let item = timeline([files.objectID])
        var data = catalog(item)
        data.insert(.workspace(NetworkWorkspaceRef(
            key: files, uri: "file:///app", trustLevel: .readOnly, status: .active,
            effectiveStatus: .available, toolNames: [],
            provenance: .init(providerID: files.providerID, nodeID: node), compatibility: TestEntities.compatibility()
        )))
        let parts = NetworkCompositionCatalog(data).composition(of: item)
        #expect(parts.machineCount == 1)
        #expect(parts.workspaces.first?.machine == parts.holder)
        #expect(NetworkNode.groups(in: data).count == 1)
    }

    @Test func resolvesAttachmentProvidersAndIgnoresUnrelatedNames() {
        let local = TestEntities.key(UUID(), provider: "laptop")
        let item = timeline([local.objectID, files.objectID])
        var data = catalog(item)
        data.insert(.runtime(TestEntities.runtime(key: .init(objectID: runtime.objectID, providerID: "library"), name: "Ada")))
        for key in [local, files] { data.insert(.workspace(TestEntities.workspace(key: key, uri: "file:///app"))) }
        let parts = NetworkCompositionCatalog(data).composition(of: item)
        #expect(parts.executor?.key == runtime)
        #expect(parts.machineCount == 2)
        #expect(parts.workspaces.map(\.machine) == [parts.holder, "library"])
        #expect(parts.workspaces.map(\.workspace?.key) == [local, files])
        #expect(parts.summary == "2 machines")
        #expect(parts.hold == nil)
    }

    @Test func duplicateWorkspaceIDsNeverPickAnArbitraryMachine() {
        let item = timeline([files.objectID])
        var data = catalog(item)
        for provider in ["same-name-1", "same-name-2"] {
            let key = TestEntities.key(files.objectID, provider: provider)
            data.insert(.workspace(TestEntities.workspace(key: key, uri: "file:///app")))
        }
        let parts = NetworkCompositionCatalog(data).composition(of: item)
        #expect(parts.workspaces.first?.workspace == nil)
        #expect(parts.workspaces.first?.problem == "ambiguous")
        #expect(parts.hold != nil)
    }

    @Test func providerPrefixesAreDisambiguatedWithoutAName() {
        let key = TestEntities.key(UUID(), provider: "library-1")
        let other = TestEntities.key(UUID(), provider: "library-2")
        let item = timeline([key.objectID, other.objectID])
        var data = catalog(item)
        for id in [key, other] { data.insert(.workspace(TestEntities.workspace(key: id, uri: "file:///app"))) }
        let parts = NetworkCompositionCatalog(data).composition(of: item)
        #expect(Set(parts.workspaces.compactMap(\.machine)).count == 2)
        #expect(parts.machineCount == 3)
    }
}
