import Foundation

/// A change pushed by a ``GnosticClientTransport`` as it observes the network.
///
/// This is the module-local seam event. Upstream Gnostic catalog types are mapped into
/// ``DiscoveredNetworkObject`` inside `LiveGnosticClientTransport`, so no Gnostic symbol
/// crosses this boundary.
public enum GnosticTransportEvent: Sendable, Equatable {
    /// The connection was opened or closed. Everything discovered before is out of date.
    case catalogReset
    /// A supported object was advertised or resolved.
    case discovered(DiscoveredNetworkObject)
    /// A previously listed object was deadvertised by its provider.
    case deadvertised(NetworkObjectKey)
    /// A provider published a lifecycle identity deadvertisement; every record
    /// owned by that provider was removed.
    case providerEvicted(providerID: String)
    /// The transport lost its broker connection.
    case connectionLost(reason: String)
}

/// Whether a discovered Workspace can be attached without ambiguity.
///
/// Mirrors Gnostic's provider-independent attachment status. `.available` means the
/// Workspace is uniquely advertised and attachable; every other case is a refusal
/// reason the UI must not offer an attach action for.
public enum GnosticWorkspaceAttachment: Sendable, Equatable {
    case available(providerID: String, uri: String)
    case unavailable
    case malformed
    case ambiguous
    case unsupported

    /// Whether the attachment may be offered to the user.
    public var isAttachable: Bool {
        if case .available = self { return true }
        return false
    }

    /// A user-facing refusal reason, or `nil` when attachable.
    public var refusalReason: String? {
        switch self {
        case .available:
            nil
        case .unavailable:
            "This workspace is not available right now."
        case .malformed:
            "This workspace advertisement is malformed and cannot be attached."
        case .ambiguous:
            "More than one provider advertises this workspace; it cannot be attached."
        case .unsupported:
            "This workspace does not support attachment."
        }
    }
}

/// Gnostic's effective usability for a discovered Workspace.
public enum GnosticWorkspaceEffective: String, Sendable, Equatable {
    case available
    case unavailable
    case unsupported
}

/// Failures a transport can raise while connecting, discovering, or running turns.
public enum GnosticTransportError: Error, Sendable, Equatable, LocalizedError {
    /// A discover or turn request was issued before a successful connect.
    case notConnected
    /// The transport could not reach or start the broker session.
    case connectionFailed(String)
    /// A Workspace operation failed (unresolvable, ambiguous, rejected, ...).
    case workspaceUnavailable(String)
    /// An attach was attempted without the user's explicit approval.
    case workspaceApprovalRequired

    public var errorDescription: String? {
        switch self {
        case .notConnected:
            "The Gnostic transport is not connected."
        case let .connectionFailed(detail):
            "Could not connect to the Gnostic broker: \(detail)"
        case let .workspaceUnavailable(detail):
            "The network workspace operation failed: \(detail)"
        case .workspaceApprovalRequired:
            "Attaching a network workspace requires your approval."
        }
    }
}

/// The connection/discovery seam between ``NetworkClientSession`` and a concrete
/// Gnostic client.
///
/// Production is ``LiveGnosticClientTransport``; tests use an offline fake. Keeping the
/// seam narrow means the connection lifecycle, backoff, and catalog reduction stay
/// pure and unit-testable with no broker in CI (issue #8).
public protocol GnosticClientTransport: Sendable {
    /// Establishes a broker session using `configuration`.
    ///
    /// - Throws: ``GnosticTransportError`` when the session cannot start.
    func connect(_ configuration: NetworkBrokerConfiguration) async throws

    /// Tears the session down. Safe to call when not connected.
    func disconnect() async

    /// Issues one active discovery request and ingests its responses.
    ///
    /// - Throws: ``GnosticTransportError`` when no session is running.
    func discover() async throws

    /// Block UUID-only operations when the complete list reveals a second owner.
    @MainActor func setAmbiguousTimelineIDs(_ ids: Set<UUID>)

    /// Every Timeline of this Node, including those outside its advertisement limit.
    func listTimelines(on node: NetworkProvenance) async throws -> [NetworkTimelineRef]

    /// Observes catalog changes and connection loss for the lifetime of the transport.
    ///
    /// Every call returns a new stream and ends the previous one, so a stopped session can
    /// observe again.
    func events() async -> AsyncStream<GnosticTransportEvent>

    /// Reports whether `workspaceID` can be attached without ambiguity.
    func workspaceAttachment(workspaceID: UUID) async throws -> GnosticWorkspaceAttachment

    /// Reports Gnostic's effective usability for `workspaceID`.
    func workspaceEffectiveStatus(workspaceID: UUID) async throws -> GnosticWorkspaceEffective

    /// Attaches a discovered Workspace to a Timeline.
    ///
    /// - Parameter approved: The caller's explicit user approval. `false` is
    ///   refused with ``GnosticTransportError/workspaceApprovalRequired`` before
    ///   any wire call.
    func attachWorkspace(workspaceID: UUID, to timelineID: UUID, approved: Bool) async throws

    /// Detaches an attached Workspace from a Timeline.
    func detachWorkspace(workspaceID: UUID, from timelineID: UUID) async throws
}
