import Foundation

/// The three views of Network share one catalog snapshot. These links describe
/// visible configuration only. They cannot establish live use, capacity or locks.
public struct NetworkInventory: Sendable {
    public let machines: [NetworkNode]
    public let ambiguousWorkspaceIDs: Set<UUID>
    private let names: NetworkMachineNames
    private var byExecutor: [NetworkObjectKey: [NetworkTimelineRef]] = [:]
    private var byWorkspace: [NetworkObjectKey: [NetworkTimelineRef]] = [:]

    public init(_ catalog: NetworkCatalogState) {
        // The legacy private flag is informational. Suppress these titles here,
        // even though a legacy Node can already have transmitted them.
        var visible = catalog
        for item in catalog.timelines.values where item.isPrivate { visible.remove(item.key) }
        machines = NetworkNode.groups(in: visible)
        names = NetworkMachineNames(visible)
        let owners = Dictionary(grouping: visible.workspaces.keys, by: \.objectID)
        ambiguousWorkspaceIDs = Set(owners.compactMap { $1.count > 1 ? $0 : nil })
        for timeline in visible.sortedTimelines {
            if let executor = visible.runtime(for: timeline) {
                byExecutor[executor.key, default: []].append(timeline)
            }
            // Legacy attachments have no owner. Only a unique match is usable.
            for id in Set(timeline.attachedWorkspaceIDs) {
                guard let candidates = owners[id], candidates.count == 1, let key = candidates.first else { continue }
                byWorkspace[key, default: []].append(timeline)
            }
        }
    }

    public func name(of machine: NetworkNode) -> String {
        names.name(machine.providers[0], node: machine.nodeID)
    }

    public func holder(of timeline: NetworkTimelineRef) -> String {
        names.name(timeline.key.providerID, node: timeline.provenance.nodeID)
    }

    public func timelines(using executor: NetworkRuntime) -> [NetworkTimelineRef] {
        byExecutor[executor.key, default: []]
    }

    public func timelines(attachedTo workspace: NetworkWorkspaceRef) -> [NetworkTimelineRef] {
        byWorkspace[workspace.key, default: []]
    }
}
