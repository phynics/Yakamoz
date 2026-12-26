import Foundation
import Observation

/// Group live catalog entries before asking for diagnostics. A provider can advertise
/// only Workspaces, and a restart can briefly advertise two providers for one Node.
public struct NetworkNode: Identifiable, Sendable {
    public enum ID: Hashable, Sendable {
        case node(UUID), provider(String)
    }

    public let nodeID: UUID?
    public let providers: [String]
    public let runtimes: [NetworkRuntime]
    public let timelines: [NetworkTimelineRef]
    public let workspaces: [NetworkWorkspaceRef]

    public var id: ID { nodeID.map(ID.node) ?? .provider(providers[0]) }
    public var identifier: String { nodeID?.uuidString ?? providers[0] }
    public var hasWarning: Bool {
        runtimes.contains { NetworkEntityStatus.of($0, isOffline: false) != .live }
            || workspaces.contains { NetworkEntityStatus.of($0, isOffline: false) != .live }
    }

    public static func groups(in catalog: NetworkCatalogState) -> [Self] {
        var identities: [String: Set<UUID>] = [:]
        for runtime in catalog.runtimes.values {
            if let id = runtime.provenance.nodeID { identities[runtime.key.providerID, default: []].insert(id) }
        }
        for timeline in catalog.timelines.values {
            if let id = timeline.provenance.nodeID { identities[timeline.key.providerID, default: []].insert(id) }
        }
        let nodes = identities.compactMapValues { $0.count == 1 ? $0.first : nil }
        let providers = Set(catalog.keys.map(\.providerID))
        let groups = Dictionary(grouping: providers) { nodes[$0].map(ID.node) ?? .provider($0) }
        let runtimes = catalog.sortedRuntimes
        let timelines = catalog.sortedTimelines
        let workspaces = catalog.sortedWorkspaces
        return groups.values.map { values in
            let ids = Set(values)
            return NetworkNode(nodeID: nodes[values[0]], providers: values.sorted(),
                               runtimes: runtimes.filter { ids.contains($0.key.providerID) },
                               timelines: timelines.filter { ids.contains($0.key.providerID) },
                               workspaces: workspaces.filter { ids.contains($0.key.providerID) })
        }.sorted { $0.identifier < $1.identifier }
    }
}

public struct NetworkNodeDiagnostics: Sendable, Equatable {
    public let nodeID: UUID?
    public let running: Int
    public let completed: Int
    public let cleanupFailures: Int
    public let problems: [UUID: String]
    public let names: [UUID: String]
    public var hasWarning: Bool { cleanupFailures > 0 || !problems.isEmpty }
}

/// Only a visible Network page initiates reads. The sidebar can retain the last
/// warning until the provider leaves or a newer read succeeds.
@MainActor @Observable
public final class NetworkNodeReports {
    public enum State: Equatable {
        case loaded(NetworkNodeDiagnostics)
        case silent
    }

    public private(set) var states: [NetworkNode.ID: State] = [:]
    public var revision = 0
    public init() {}

    public func retain(_ nodes: [NetworkNode]) {
        let ids = Set(nodes.map(\.id))
        states = states.filter { ids.contains($0.key) }
    }

    public func hasWarnings(in nodes: [NetworkNode]) -> Bool {
        nodes.contains { node in
            if case let .loaded(value) = states[node.id], value.hasWarning { return true }
            return node.hasWarning
        }
    }

    public func load(_ node: NetworkNode, from transport: any NetworkInspectionTransport) async {
        states[node.id] = nil
        for provider in node.providers {
            if Task.isCancelled { return }
            if let value = try? await transport.nodeDiagnostics(providerID: provider) {
                guard !Task.isCancelled else { return }
                states[node.id] = .loaded(value)
                return
            }
        }
        if !Task.isCancelled { states[node.id] = .silent }
    }
}
