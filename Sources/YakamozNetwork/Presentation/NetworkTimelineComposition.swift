import Foundation

/// The same short ID appears on the bar, in Quick Open and on Network.
/// A shared prefix is only suitable for display when it identifies one machine.
struct NetworkMachineNames: Equatable, Sendable {
    let nodes: [String: UUID]
    private let sharedPrefixes: Set<String>

    init(_ catalog: NetworkCatalogState) {
        var ids: [String: Set<UUID>] = [:]
        for runtime in catalog.runtimes.values {
            if let id = runtime.provenance.nodeID { ids[runtime.key.providerID, default: []].insert(id) }
        }
        for timeline in catalog.timelines.values {
            if let id = timeline.provenance.nodeID { ids[timeline.key.providerID, default: []].insert(id) }
        }
        for workspace in catalog.workspaces.values {
            if let id = workspace.provenance.nodeID { ids[workspace.key.providerID, default: []].insert(id) }
        }
        let nodes = ids.compactMapValues { $0.count == 1 ? $0.first : nil }
        self.nodes = nodes
        let names = Set(catalog.keys.map { nodes[$0.providerID]?.uuidString ?? $0.providerID })
        sharedPrefixes = Set(Dictionary(grouping: names) { String($0.prefix(8)) }.filter { $0.value.count > 1 }.keys)
    }

    func name(_ provider: String, node: UUID? = nil) -> String {
        let id = (node ?? nodes[provider])?.uuidString ?? provider
        let short = String(id.prefix(8))
        return sharedPrefixes.contains(short) ? id : short
    }
}

/// The current contract locates the Executor on the holder. Workspace references
/// carry just a UUID, so a conflicting advertisement cannot identify their owner.
public struct NetworkCompositionCatalog {
    private let catalog: NetworkCatalogState
    private let names: NetworkMachineNames
    private let workspaces: [UUID: [NetworkWorkspaceRef]]
    private let effective: [UUID: GnosticWorkspaceEffective]

    public init(_ catalog: NetworkCatalogState, effective: [UUID: GnosticWorkspaceEffective] = [:]) {
        self.catalog = catalog
        self.effective = effective
        names = NetworkMachineNames(catalog)
        workspaces = Dictionary(grouping: catalog.workspaces.values, by: \.key.objectID)
    }

    public func composition(
        of timeline: NetworkTimelineRef, online: Bool = true, lookingUp: Bool = false, lastOwner: UUID? = nil
    ) -> NetworkTimelineComposition {
        let live = online && catalog.timelines[timeline.key] != nil
        let executor = catalog.runtime(for: timeline)
        let holder = names.name(timeline.key.providerID, node: timeline.provenance.nodeID ?? executor?.provenance.nodeID ?? lastOwner)
        var seen: Set<UUID> = []
        let attachments = timeline.attachedWorkspaceIDs.filter { seen.insert($0).inserted }.map { id in
            let candidates = workspaces[id, default: []]
            let workspace = candidates.count == 1 ? candidates.first : nil
            let problem: String?
            if let workspace {
                if !workspace.compatibility.isCompatible || workspace.effectiveStatus == .unsupported || effective[id] == .unsupported {
                    problem = "unsupported"
                } else if workspace.status == .missing || !workspace.isAvailable || effective[id] == .unavailable {
                    problem = "missing"
                } else {
                    problem = nil
                }
            } else if candidates.isEmpty {
                problem = lookingUp ? "looking up" : "missing"
            } else {
                problem = "ambiguous"
            }
            return NetworkTimelineComposition.Attachment(
                id: id, workspace: workspace,
                machine: workspace.map { names.name($0.key.providerID, node: $0.provenance.nodeID) }, problem: problem
            )
        }
        return NetworkTimelineComposition(
            holder: holder, holderAvailable: live, executor: executor, workspaces: attachments,
            lookingUp: lookingUp, isCompatible: timeline.compatibility.isCompatible
        )
    }
}

public struct NetworkTimelineComposition: Equatable, Sendable {
    public struct Attachment: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let workspace: NetworkWorkspaceRef?
        public let machine: String?
        public let problem: String?

        public var name: String { workspace?.displayName ?? "Workspace \(id.uuidString.prefix(8))" }

        public var label: String {
            guard let machine, let workspace else { return "\(name), \(problem ?? "unknown")" }
            let access = workspace.trustLevel == .readOnly ? "read only" : workspace.trustLevel.displayName.lowercased()
            return "\(name) (\(machine), \(access))" + (problem.map { ", \($0)" } ?? "")
        }
    }

    public enum Hold: Equatable, Sendable {
        case checking, holder, parts([String])

        public var reason: String {
            switch self {
            case .checking: "Looking up required parts…"
            case .holder: "Holder unavailable."
            case let .parts(names): "Missing or unavailable: " + names.joined(separator: ", ") + "."
            }
        }
    }

    public let holder: String
    public let holderAvailable: Bool
    public let executor: NetworkRuntime?
    public let workspaces: [Attachment]
    let lookingUp: Bool
    let isCompatible: Bool

    public var executorAvailable: Bool { holderAvailable && executor?.compatibility.isCompatible == true }
    public var machineCount: Int { Set([holder] + workspaces.compactMap(\.machine)).count }
    public var summary: String {
        if workspaces.contains(where: { $0.machine == nil }) {
            return machineCount == 1 ? "1 known machine" : "\(machineCount) known machines"
        }
        if machineCount == 1, isCompatible, executorAvailable, hold == nil { return "All on \(holder)" }
        return machineCount == 1 ? "1 machine" : "\(machineCount) machines"
    }

    public var hold: Hold? {
        guard isCompatible else { return nil }
        guard holderAvailable else { return lookingUp ? .checking : .holder }
        var missing: [String] = []
        // A failed backend can still reconstruct its Session on the next Turn.
        if !executorAvailable { missing.append("Executor") }
        missing += workspaces.filter { $0.problem != nil }.map(\.name)
        guard !missing.isEmpty else { return nil }
        if lookingUp && (executor == nil || workspaces.contains(where: { $0.problem == "looking up" })) {
            return .checking
        }
        return .parts(missing)
    }
}
