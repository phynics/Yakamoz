import Foundation

/// The pure, deterministic reduction of transport events into browser state.
///
/// Keyed by ``NetworkObjectKey`` (object id + provider id). The reducer retains
/// incompatible objects rather than dropping them, so the UI can show why they
/// are unusable.
public struct NetworkCatalogState: Equatable, Sendable {
    /// Runtimes keyed by their provider-scoped identity.
    public private(set) var runtimes: [NetworkObjectKey: NetworkRuntime]
    /// Timelines keyed by their provider-scoped identity.
    public private(set) var timelines: [NetworkObjectKey: NetworkTimelineRef]
    /// A Node has only a few advertisement slots. Older Timelines remain usable.
    private(set) var unadvertisedTimelines: Set<NetworkObjectKey> = []
    /// Workspaces keyed by their provider-scoped identity.
    public private(set) var workspaces: [NetworkObjectKey: NetworkWorkspaceRef]

    /// Creates an empty catalog.
    public init() {
        runtimes = [:]
        timelines = [:]
        workspaces = [:]
    }

    /// Gnostic routes Timeline calls by UUID and prefers an advertisement
    /// over a list result. That is unsafe when different Nodes own this ID.
    /// A restart can briefly advertise one stable Node under two providers.
    public var ambiguousTimelineIDs: Set<UUID> {
        let groups = Dictionary(grouping: timelines.values) { $0.key.objectID }
        return Set(groups.compactMap { id, owners -> UUID? in
            guard owners.count > 1 else { return nil }
            let nodes = Set(owners.map { $0.provenance.nodeID ?? runtime(for: $0)?.provenance.nodeID })
            return nodes.count == 1 && !nodes.contains(nil) ? nil : id
        })
    }

    /// Whether the catalog holds no objects.
    public var isEmpty: Bool {
        runtimes.isEmpty && timelines.isEmpty && workspaces.isEmpty
    }

    /// The identity of every object.
    public var keys: [NetworkObjectKey] {
        Array(runtimes.keys) + Array(timelines.keys) + Array(workspaces.keys)
    }

    /// Applies one transport event to the catalog.
    ///
    /// `.connectionLost` is a session concern and does not change the catalog.
    public mutating func apply(_ event: GnosticTransportEvent) {
        switch event {
        case .catalogReset:
            self = NetworkCatalogState()
        case let .discovered(object):
            insert(object)
        case let .deadvertised(key):
            if timelines[key] != nil {
                unadvertisedTimelines.insert(key)
            } else {
                remove(key)
            }
        case let .providerEvicted(providerID):
            removeProvider(providerID)
        case .connectionLost:
            break
        }
    }

    /// Inserts or replaces one discovered object.
    ///
    /// A re-advertisement for the same key replaces the prior value, preserving
    /// the latest known snapshot.
    public mutating func insert(_ object: DiscoveredNetworkObject) {
        switch object {
        case let .runtime(value):
            runtimes[value.key] = value
        case let .timeline(value):
            timelines[value.key] = value
            unadvertisedTimelines.remove(value.key)
        case let .workspace(value):
            workspaces[value.key] = value
        }
    }

    public func isAdvertised(_ key: NetworkObjectKey) -> Bool {
        object(for: key) != nil && !unadvertisedTimelines.contains(key)
    }

    /// Replace only the unadvertised rows as of the start of this request. A live
    /// advertisement is newer than a page of the list and can carry a longer title.
    mutating func mergeTimelines(_ list: [NetworkTimelineRef], replacing previous: Set<NetworkObjectKey>) {
        for key in previous where unadvertisedTimelines.contains(key) {
            remove(key)
        }
        for timeline in list where timelines[timeline.key] == nil {
            timelines[timeline.key] = timeline
            unadvertisedTimelines.insert(timeline.key)
        }
    }

    /// Removes one provider-scoped object.
    public mutating func remove(_ key: NetworkObjectKey) {
        runtimes[key] = nil
        timelines[key] = nil
        unadvertisedTimelines.remove(key)
        workspaces[key] = nil
    }

    /// Removes every object advertised by `providerID`.
    public mutating func removeProvider(_ providerID: String) {
        runtimes = runtimes.filter { $0.key.providerID != providerID }
        unadvertisedTimelines = unadvertisedTimelines.filter { $0.providerID != providerID }
        timelines = timelines.filter { $0.key.providerID != providerID }
        workspaces = workspaces.filter { $0.key.providerID != providerID }
    }

    /// Runtimes sorted by name (case-insensitive), then key.
    public var sortedRuntimes: [NetworkRuntime] {
        runtimes.values.sorted { lhs, rhs in
            let nameOrder = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if nameOrder != .orderedSame { return nameOrder == .orderedAscending }
            return lhs.key.description < rhs.key.description
        }
    }

    /// Timelines sorted by title (case-insensitive), then key.
    public var sortedTimelines: [NetworkTimelineRef] {
        timelines.values.sorted { lhs, rhs in
            let titleOrder = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
            if titleOrder != .orderedSame { return titleOrder == .orderedAscending }
            return lhs.key.description < rhs.key.description
        }
    }

    /// Workspaces sorted by URI (case-insensitive), then key.
    public var sortedWorkspaces: [NetworkWorkspaceRef] {
        workspaces.values.sorted { lhs, rhs in
            let uriOrder = lhs.uri.localizedCaseInsensitiveCompare(rhs.uri)
            if uriOrder != .orderedSame { return uriOrder == .orderedAscending }
            return lhs.key.description < rhs.key.description
        }
    }

    /// Looks up any kind of object by its provider-scoped identity.
    public func object(for key: NetworkObjectKey) -> DiscoveredNetworkObject? {
        if let runtime = runtimes[key] { return .runtime(runtime) }
        if let timeline = timelines[key] { return .timeline(timeline) }
        if let workspace = workspaces[key] { return .workspace(workspace) }
        return nil
    }
}
