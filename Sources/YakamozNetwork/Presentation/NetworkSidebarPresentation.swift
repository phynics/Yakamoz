import Foundation

/// The selected object of the Network sections.
public enum NetworkSidebarSelection: Hashable, Sendable {
    case attention, network
    case runtime(NetworkObjectKey)
    case timeline(NetworkObjectKey)
    case workspace(NetworkObjectKey)

    /// The provider-scoped identity behind the selection.
    public var key: NetworkObjectKey? {
        switch self {
        case .attention, .network: nil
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
    /// A list result can omit the Node even while another Runtime identifies it.
    public let nodeID: UUID?
    /// The Runtime name, and the Node when more than one Node is on the network.
    public let subtitle: String
    public let status: NetworkEntityStatus
    public let isAmbiguous: Bool

    public var id: NetworkObjectKey { timeline.key }

    fileprivate var node: NetworkTimelineList.Group.ID {
        nodeID.map { .node($0) } ?? .provider(id.providerID)
    }

    /// Match the full ID even when only its first eight characters are visible.
    public func matches(_ query: String) -> Bool {
        query.isEmpty || timeline.title.localizedStandardContains(query)
            || runtime?.name.localizedStandardContains(query) == true
            || node.identifier.localizedStandardContains(query)
    }
}

/// A sidebar projection. Search never changes the catalog or the Attention page.
public struct NetworkTimelineList: Sendable {
    public struct Group: Identifiable, Sendable {
        public enum ID: Hashable, Sendable {
            case flat, node(UUID), provider(String)

            fileprivate var identifier: String {
                switch self {
                case .flat: ""
                case let .node(id): id.uuidString
                case let .provider(id): id
                }
            }
        }

        public let id: ID
        public let title: String?
        public let timelines: [NetworkTimelineItem]
    }

    public let groups: [Group]
    /// An unmatched approval stays visible but does not count as a search result.
    public let noMatches: Bool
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
        var knownNodes: [String: Set<UUID>] = [:]
        for runtime in all.runtimes.values {
            if let id = runtime.provenance.nodeID { knownNodes[runtime.key.providerID, default: []].insert(id) }
        }
        // Don't pick an arbitrary Runtime when a provider reports conflicting identities.
        let nodes = knownNodes.compactMapValues { $0.count == 1 ? $0.first : nil }
        let nodeCount = Set(catalog.keys.map { nodes[$0.providerID]?.uuidString ?? $0.providerID }).count
        let conflicts = catalog.ambiguousTimelineIDs
        timelines = all.sortedTimelines.map { timeline in
            let runtime = all.runtime(for: timeline)
            let name = runtime?.name ?? "No Runtime"
            let node = timeline.provenance.nodeID ?? runtime?.provenance.nodeID ?? nodes[timeline.key.providerID]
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
                nodeID: node,
                subtitle: nodeCount > 1 ? "\(name) · \(shortID)" : name,
                status: status,
                isAmbiguous: isAmbiguous
            )
        }
        runtimes = all.sortedRuntimes
        workspaces = all.sortedWorkspaces
        self.offlineKeys = offlineKeys
    }

    public struct Match: Identifiable, Equatable, Sendable {
        public let id: NetworkSidebarSelection
        public let title: String
        public let detail: String
        public let symbol: String
    }

    public func networkMatches(_ filter: String) -> [Match] {
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        var results: [Match] = []
        for runtime in runtimes where !isOffline(runtime.key) {
            if runtime.name.localizedStandardContains(query) || runtime.provenance.nodeID?.uuidString.localizedStandardContains(query) == true {
                results.append(Match(id: .runtime(runtime.key), title: runtime.name, detail: "Runtime", symbol: "cpu"))
            }
        }
        for workspace in workspaces where !isOffline(workspace.key) {
            if workspace.uri.localizedStandardContains(query) || workspace.displayName.localizedStandardContains(query) {
                results.append(Match(id: .workspace(workspace.key), title: workspace.displayName,
                                     detail: "Workspace", symbol: "externaldrive"))
            }
        }
        return results
    }

    public func timelineList(
        groupedByNode: Bool = false, filter: String = "", waiting: Set<NetworkObjectKey> = []
    ) -> NetworkTimelineList {
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        var noMatches = !query.isEmpty
        let visible = timelines.filter { item in
            if item.matches(query) {
                noMatches = false
                return true
            }
            return waiting.contains(item.id)
        }
        guard groupedByNode else {
            let flat = NetworkTimelineList.Group(id: .flat, title: nil, timelines: visible)
            return NetworkTimelineList(groups: visible.isEmpty ? [] : [flat], noMatches: noMatches)
        }

        // Use every Runtime name on the Node, even if the filter hides some of its Timelines.
        let byProvider = Dictionary(grouping: runtimes, by: \.key.providerID)
        let byNode = Dictionary(grouping: runtimes, by: \.provenance.nodeID)
        let grouped = Dictionary(grouping: visible, by: \.node)
        let prefixes = Dictionary(grouping: grouped.keys) { $0.identifier.prefix(8) }
        let groups = grouped.map { key, items in
            let providers = Set(items.map(\.id.providerID))
            var names = Set(providers.flatMap { byProvider[$0, default: []].map(\.name) })
            if case let .node(id) = key { names.formUnion(byNode[id, default: []].map(\.name)) }
            let prefix = key.identifier.prefix(8)
            let label = prefixes[prefix]?.count == 1 ? String(prefix) : key.identifier
            let title = names.isEmpty ? label : "\(label) · \(names.sorted().joined(separator: ", "))"
            return NetworkTimelineList.Group(id: key, title: title, timelines: items)
        }
        return NetworkTimelineList(groups: groups.sorted { $0.id.identifier < $1.id.identifier }, noMatches: noMatches)
    }
}
