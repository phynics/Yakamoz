import Foundation

/// The selected object of the Network sections.
public enum NetworkSidebarSelection: Hashable, Sendable {
    case attention
    case runtime(NetworkObjectKey)
    case timeline(NetworkObjectKey)
    case workspace(NetworkObjectKey)

    /// The provider-scoped identity behind the selection.
    public var key: NetworkObjectKey? {
        switch self {
        case .attention: nil
        case let .runtime(value), let .timeline(value), let .workspace(value):
            value
        }
    }

    /// Whether Close was chosen for the object that a window with this selection shows.
    ///
    /// A Timeline matches by its ID alone, because its windows share one model whichever
    /// provider offers it.
    public func isClosed(by keys: some Sequence<NetworkObjectKey>) -> Bool {
        if case let .timeline(key) = self { return keys.contains { $0.objectID == key.objectID } }
        guard let key else { return false }
        return keys.contains(key)
    }
}

/// One Timeline in the sidebar. The Runtime is an attribute of it.
public struct NetworkTimelineItem: Identifiable, Equatable, Sendable {
    public let timeline: NetworkTimelineRef
    /// `nil` when nobody has seen the Runtime of this Timeline.
    public let runtime: NetworkRuntime?
    /// The Runtime name, and the Node when more than one Node is on the network.
    public let subtitle: String
    public let status: NetworkEntityStatus
    public let isAmbiguous: Bool

    public var id: NetworkObjectKey { timeline.key }
}

/// What the Network sections show: Timelines first, then Runtimes and Workspaces.
public struct NetworkSidebarContent: Equatable, Sendable {
    public let timelines: [NetworkTimelineItem]
    public let runtimes: [NetworkRuntime]
    public let workspaces: [NetworkWorkspaceRef]
    /// Opened objects that no Node offers now.
    public let offlineKeys: Set<NetworkObjectKey>

    public func isOffline(_ key: NetworkObjectKey) -> Bool { offlineKeys.contains(key) }

    /// - Parameter openSessions: The opened objects. They stay visible as offline when
    ///   their Node is gone.
    public init(catalog: NetworkCatalogState, openSessions: [NetworkObjectKey: DiscoveredNetworkObject] = [:]) {
        let offline = openSessions.filter { catalog.object(for: $0.key) == nil }
        // The reducer sorts, so merge the offline objects into a copy of the catalog.
        var all = catalog
        for object in offline.values { all.insert(object) }

        let offlineKeys = Set(offline.keys)
        let nodeCount = Set(catalog.keys.map(\.providerID)).count
        let conflicts = catalog.ambiguousTimelineIDs
        timelines = all.sortedTimelines.map { timeline in
            let runtime = all.runtime(for: timeline)
            let name = runtime?.name ?? "No Runtime"
            let node = timeline.provenance.nodeID ?? runtime?.provenance.nodeID
            let shortID = (node?.uuidString ?? timeline.key.providerID).prefix(8)
            var status = NetworkEntityStatus.of(timeline, isOffline: offlineKeys.contains(timeline.key))
            let isAmbiguous = conflicts.contains(timeline.key.objectID)
            if status == .live, isAmbiguous {
                status = .degraded("More than one Node offers this Timeline ID.")
            }
            if status == .live, runtime.map({ offlineKeys.contains($0.key) }) ?? true {
                status = .degraded("The Runtime of this Timeline is not on the network, so it cannot run Turns.")
            }
            return NetworkTimelineItem(
                timeline: timeline,
                runtime: runtime,
                subtitle: nodeCount > 1 ? "\(name) · \(shortID)" : name,
                status: status,
                isAmbiguous: isAmbiguous
            )
        }
        runtimes = all.sortedRuntimes
        workspaces = all.sortedWorkspaces
        self.offlineKeys = offlineKeys
    }
}
