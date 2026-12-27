import Foundation

/// One Workspace that a Timeline has attached.
public struct NetworkAttachedWorkspace: Identifiable, Equatable, Sendable {
    /// The object ID of the Workspace. A detach needs nothing else.
    public let id: UUID
    /// Only a unique advertisement can supply a name, tools and access.
    public let workspace: NetworkWorkspaceRef?
    public let isAmbiguous: Bool

    public var displayName: String {
        if isAmbiguous { return "Ambiguous Workspace" }
        return workspace?.displayName ?? "Unavailable Workspace"
    }
}

/// What the Workspaces menu of one Timeline shows.
public struct NetworkWorkspaceMenuContent: Equatable, Sendable {
    /// One entry for each attached Workspace. Those that no Node offers now come last.
    public let attached: [NetworkAttachedWorkspace]
    public let available: [NetworkWorkspaceRef]
    /// Every Workspace on the network. When a value changes, for example its status, read
    /// the attachment statuses again.
    public let refreshKey: [NetworkWorkspaceRef]

    /// - Parameter attachedIDs: The Workspaces that the Timeline reports as attached.
    public init(catalog: NetworkCatalogState, attachedIDs: [UUID]) {
        let workspaces = catalog.sortedWorkspaces
        let owners = Dictionary(grouping: workspaces, by: \.key.objectID)
        var remaining = Set(attachedIDs)
        let present = workspaces
            .filter { remaining.remove($0.key.objectID) != nil }
            .map { item in
                let id = item.key.objectID
                let ambiguous = owners[id]?.count != 1
                return NetworkAttachedWorkspace(id: id, workspace: ambiguous ? nil : item, isAmbiguous: ambiguous)
            }
        let missing = attachedIDs
            .filter { remaining.remove($0) != nil }
            .map { NetworkAttachedWorkspace(id: $0, workspace: nil, isAmbiguous: false) }
        attached = present + missing
        refreshKey = workspaces
        available = workspaces.filter { !attachedIDs.contains($0.key.objectID) }
    }

    /// The label of the menu.
    public var label: String {
        switch attached.count {
        case 0: "No Workspace"
        case 1: attached[0].displayName
        default: "\(attached.count) Workspaces"
        }
    }

    /// A menu or confirmation can stay open across changes to discovery.
    public func canConfirm(_ workspace: NetworkWorkspaceRef) -> Bool {
        let matches = available.filter { $0.key.objectID == workspace.key.objectID }
        return matches.count == 1 && matches.first == workspace
    }
}
