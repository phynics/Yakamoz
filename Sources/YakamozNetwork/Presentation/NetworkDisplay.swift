import Foundation

/// One status for a discovered network row or detail header.
///
/// Collapses offline retention, protocol compatibility, and object health into the
/// single state the UI shows, most severe first: incompatible beats offline beats
/// degraded. Free of SwiftUI; the app maps each case to a colour and symbol.
public enum NetworkEntityStatus: Equatable, Sendable {
    /// Available and usable.
    case live
    /// Advertised, but its backend or effective status says it cannot serve right now.
    case degraded(String)
    /// No longer available, retained because the user opened it.
    case offline
    /// Advertises a protocol major this client does not support.
    case incompatible(protocolMajor: Int?)

    /// A short, user-facing label.
    public var label: String {
        switch self {
        case .live: "Available"
        case .degraded: "Degraded"
        case .offline: "Offline"
        case .incompatible: "Incompatible"
        }
    }

    /// A sentence explaining a non-live status, or `nil` when live.
    public var explanation: String? {
        switch self {
        case .live:
            nil
        case let .degraded(reason):
            reason
        case .offline:
            "The Node no longer offers this item on the network."
        case let .incompatible(major):
            Self.incompatibilityReason(major: major)
        }
    }

    private static func incompatibilityReason(major: Int?) -> String {
        let supported = NetworkCompatibility.supportedProtocolMajor
        guard let major else {
            return "Its Node did not advertise a protocol version. Yakamoz needs protocol \(supported)."
        }
        if major < supported {
            return "Its Node runs an older Gnostic (protocol \(major)). Yakamoz needs protocol \(supported), so upgrade the Node."
        }
        if major > supported {
            return "Its Node runs a newer Gnostic (protocol \(major)). Yakamoz needs protocol \(supported), so upgrade Yakamoz."
        }
        return "Its Node advertised an unusable object for protocol \(major)."
    }

    /// Resolves the status of a Runtime.
    public static func of(_ runtime: NetworkRuntime, isOffline: Bool) -> NetworkEntityStatus {
        if !runtime.compatibility.isCompatible {
            return .incompatible(protocolMajor: runtime.compatibility.protocolMajor)
        }
        if isOffline { return .offline }
        if runtime.backendHealth == .failed {
            return .degraded("The Runtime's backend has failed; its Node may be reconstructing it.")
        }
        return .live
    }

    /// Resolves the status of a Gnostic Timeline.
    public static func of(_ timeline: NetworkTimelineRef, isOffline: Bool) -> NetworkEntityStatus {
        if !timeline.compatibility.isCompatible {
            return .incompatible(protocolMajor: timeline.compatibility.protocolMajor)
        }
        return isOffline ? .offline : .live
    }

    /// Resolves the status of a Network workspace.
    public static func of(_ workspace: NetworkWorkspaceRef, isOffline: Bool) -> NetworkEntityStatus {
        if !workspace.compatibility.isCompatible {
            return .incompatible(protocolMajor: workspace.compatibility.protocolMajor)
        }
        if isOffline { return .offline }
        if !workspace.isAvailable {
            return .degraded(workspace.effectiveStatus.displayDescription)
        }
        return .live
    }
}

/// Whether a network Timeline's composer may send a Network turn.
public enum NetworkChatAvailability: Equatable, Sendable {
    case ready
    /// The Node can give the history, but no Turn can start.
    case readOnly(reason: String)
    /// The Timeline cannot be reached.
    case blocked(reason: String)

    /// Why sending is not possible, or `nil` when ready. It is shown next to the composer.
    public var reason: String? {
        switch self {
        case .ready: nil
        case let .readOnly(reason), let .blocked(reason): reason
        }
    }

    public var canReadHistory: Bool {
        if case .blocked = self { false } else { true }
    }

    /// Resolves availability, most fundamental blocker first.
    public static func resolve(
        connection: NetworkConnectionState,
        status: NetworkEntityStatus,
        isArchived: Bool,
        hasRuntime: Bool = true
    ) -> NetworkChatAvailability {
        guard connection.isOnline else {
            return .blocked(reason: "Not connected to the network (\(connection.label.lowercased())).")
        }
        switch status {
        case .incompatible:
            return .blocked(reason: status.explanation ?? "This timeline is incompatible.")
        case .offline:
            return .blocked(reason: "This Timeline is offline. You can send messages when its Node offers it again.")
        case .live, .degraded:
            break
        }
        if isArchived {
            return .readOnly(reason: "This timeline is archived.")
        }
        guard hasRuntime else {
            return .readOnly(reason: "The Runtime of this Timeline is not on the network, so it cannot run Turns.")
        }
        return .ready
    }
}

// MARK: - Display strings

public extension NetworkWorkspaceRef {
    /// A short display name derived from the URI: the last path component, else the
    /// host, else the URI itself.
    var displayName: String {
        guard let components = URLComponents(string: uri) else { return uri }
        let lastPath = components.path.split(separator: "/").last.map(String.init)
        if let lastPath, !lastPath.isEmpty { return lastPath.removingPercentEncoding ?? lastPath }
        if let host = components.host, !host.isEmpty { return host }
        return uri
    }

    /// What to show after the tool names, or `nil` when they are the complete list.
    var toolsNote: String? {
        switch (toolNames.isEmpty, toolsComplete) {
        case (false, true): nil
        case (false, false): "More tools are not listed."
        case (true, true): "No tools advertised."
        case (true, false): "The advertisement of this Workspace does not list its tools."
        }
    }
}

public extension NetworkWorkspaceTrustLevel {
    /// A user-facing label.
    var displayName: String {
        switch self {
        case .full: "Full access"
        case .restricted: "Restricted"
        case .readOnly: "Read-only"
        }
    }
}

public extension NetworkWorkspaceStatus {
    /// A user-facing label.
    var displayName: String {
        switch self {
        case .active: "Active"
        case .missing: "Missing"
        case .unknown: "Unknown"
        }
    }
}

public extension NetworkWorkspaceEffectiveStatus {
    /// A user-facing label.
    var displayName: String {
        switch self {
        case .available: "Available"
        case .unavailable: "Unavailable"
        case .unsupported: "Unsupported"
        }
    }

    /// A sentence explaining the status.
    var displayDescription: String {
        switch self {
        case .available: "The workspace is ready to use."
        case .unavailable: "The workspace is known but can't be used right now."
        case .unsupported: "The workspace can't be used safely by this client."
        }
    }
}

public extension NetworkBackendHealth {
    /// A user-facing label.
    var displayName: String {
        switch self {
        case .healthy: "Healthy"
        case .failed: "Failed"
        case .unknown: "Unknown"
        }
    }
}

public extension NetworkConnectionState {
    /// A compact label for the sidebar header (no failure detail).
    var shortLabel: String {
        switch self {
        case .disabled: "Off"
        case .connecting: "Connecting…"
        case .online: "Connected"
        case .retrying: "Reconnecting…"
        case .failed: "Disconnected"
        }
    }
}

public extension NetworkProvenance {
    /// A one-line provenance string for tooltips and detail rows.
    var displayName: String {
        guard let nodeID else { return providerID }
        return "\(providerID) · Node \(nodeID.uuidString.prefix(8))"
    }
}

public extension NetworkCatalogState {
    /// Timelines that list `workspace` among their attached workspace ids.
    func timelines(attachedTo workspace: NetworkWorkspaceRef) -> [NetworkTimelineRef] {
        sortedTimelines.filter { $0.attachedWorkspaceIDs.contains(workspace.key.objectID) }
    }

    /// A matching route cannot override a contradiction in the stable Node identities.
    func runtime(for timeline: NetworkTimelineRef) -> NetworkRuntime? {
        guard let runtimeID = timeline.runtimeInstanceID,
              let runtime = runtimes[NetworkObjectKey(objectID: runtimeID, providerID: timeline.key.providerID)]
        else { return nil }
        if let holder = timeline.provenance.nodeID, let executor = runtime.provenance.nodeID,
           holder != executor { return nil }
        return runtime
    }
}
