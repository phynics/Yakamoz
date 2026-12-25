#if DEBUG
import SwiftUI
import YakamozNetwork

/// One picture of the user interface with fixed data.
@MainActor
struct SnapshotScene {
    let name: String
    var size = CGSize(width: 720, height: 620)
    let view: () async -> AnyView

    static let all: [SnapshotScene] = [
        SnapshotScene(name: "sidebar", size: CGSize(width: 280, height: 420)) {
            let session = await Self.session(FixtureNetworkTransport(objects: objects))
            return AnyView(List { NetworkSidebarSection(session: session, selection: nil) }.listStyle(.sidebar))
        },
    ]

    // MARK: - Fixtures

    private static let provider = "node.fixture"
    private static let runtimeID = UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!
    private static let timelineKey = NetworkObjectKey(
        objectID: UUID(uuidString: "00000000-0000-4000-8000-0000000000B1")!, providerID: provider
    )
    private static let compatible = NetworkCompatibility(protocolMajor: 3, isCompatible: true)

    private static let objects: [DiscoveredNetworkObject] = [
        .ascendant(NetworkAscendant(
            key: .init(objectID: runtimeID, providerID: provider), name: "Fixture Agent", summary: "",
            capabilities: [], backendHealth: .healthy, backendKind: nil, backendVersion: nil,
            provenance: .init(providerID: provider), compatibility: compatible
        )),
        .timeline(NetworkTimelineRef(
            key: timelineKey, title: "Fix the build", isArchived: false, isPrivate: false,
            attachedAscendantID: runtimeID, attachedWorkspaceIDs: [],
            provenance: .init(providerID: provider), compatibility: compatible
        )),
    ]

    private static func session(_ transport: FixtureNetworkTransport) async -> NetworkClientSession {
        let session = NetworkClientSession(
            configuration: .init(host: "fixture", port: 1883, namespace: "fixture", identity: "fixture", isEnabled: true),
            transport: transport
        )
        await session.start()
        return session
    }
}
#endif
