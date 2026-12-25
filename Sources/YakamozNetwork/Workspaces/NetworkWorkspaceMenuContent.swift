import Foundation

/// One Workspace that a Timeline has attached.
public struct NetworkAttachedWorkspace: Identifiable, Equatable, Sendable {
    /// The object ID of the Workspace. A detach needs nothing else.
    public let id: UUID
    /// `nil` when no Node offers the Workspace now.
    public let workspace: NetworkWorkspaceRef?

    public var displayName: String { workspace?.displayName ?? "Unavailable Workspace" }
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
        var remaining = Set(attachedIDs)
        let present = workspaces
            // Two providers can offer the same Workspace.
            .filter { remaining.remove($0.key.objectID) != nil }
            .map { NetworkAttachedWorkspace(id: $0.key.objectID, workspace: $0) }
        let missing = attachedIDs
            .filter { remaining.remove($0) != nil }
            .map { NetworkAttachedWorkspace(id: $0, workspace: nil) }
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
}
