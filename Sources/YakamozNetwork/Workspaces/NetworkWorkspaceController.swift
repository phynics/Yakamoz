import Foundation
import Observation

/// App-facing state for attaching discovered network Workspaces to a network Timeline
/// (issue #12).
///
/// Attachment is remote-authoritative: the controller asks the transport for the
/// Workspace's advertised attachability, forwards an approved attach/detach, and
/// surfaces failures as a user-facing message. The UI owns the approval step (a
/// confirmation dialog) before calling ``attach(workspaceID:to:)``; the transport
/// refuses an unapproved request regardless.
@MainActor
@Observable
public final class NetworkWorkspaceController {
    /// Last-known attachment status per workspace object id.
    public private(set) var attachments: [UUID: GnosticWorkspaceAttachment] = [:]
    /// Last-known effective usability per workspace object id.
    public private(set) var effectiveStatuses: [UUID: GnosticWorkspaceEffective] = [:]
    /// The number of attach and detach calls that run now, for each Timeline.
    private var runningCalls: [UUID: Int] = [:]
    /// The last failure of each Timeline.
    private var failures: [UUID: NetworkWorkspaceFailure] = [:]

    /// Whether a call runs on any Timeline.
    public var isWorking: Bool { !runningCalls.isEmpty }
    /// The message of a failure on any Timeline.
    public var errorMessage: String? { failures.values.first?.message }

    private let transport: any GnosticClientTransport

    public init(transport: any GnosticClientTransport) {
        self.transport = transport
    }

    private var networkGeneration = 0

    /// Forget permissions and errors from the old network, including late replies.
    public func reset() {
        networkGeneration += 1
        attachments.removeAll()
        effectiveStatuses.removeAll()
        runningCalls.removeAll()
        failures.removeAll()
    }

    /// Refreshes attachment and effective status for the given workspaces.
    ///
    /// A status that cannot be fetched (offline, deadvertised) stays at its last
    /// value; the catalog's own presence/absence is the authority on deadvertisement.
    public func refreshStatuses(workspaceIDs: [UUID]) async {
        let generation = networkGeneration
        for workspaceID in workspaceIDs {
            let attachment = try? await transport.workspaceAttachment(workspaceID: workspaceID)
            // A newer refresh replaced this one, and its answers are the ones to keep.
            guard generation == networkGeneration, !Task.isCancelled else { return }
            if let attachment {
                attachments[workspaceID] = attachment
            }
            let effective = try? await transport.workspaceEffectiveStatus(workspaceID: workspaceID)
            guard generation == networkGeneration, !Task.isCancelled else { return }
            if let effective {
                effectiveStatuses[workspaceID] = effective
            }
        }
    }

    /// Whether an attach may be offered for `workspaceID`.
    ///
    /// Requires a known, attachable advertisement and an effective status that is
    /// either unknown (not yet fetched) or `available` — a malformed, ambiguous,
    /// unsupported, or unavailable workspace is never offered.
    public func canAttach(workspaceID: UUID) -> Bool {
        guard let attachment = attachments[workspaceID] else { return false }
        guard attachment.isAttachable else { return false }
        if let effective = effectiveStatuses[workspaceID], effective != .available {
            return false
        }
        return true
    }

    /// A user-facing reason the attach action is unavailable, or `nil` when offered.
    public func refusalReason(workspaceID: UUID) -> String? {
        guard let attachment = attachments[workspaceID] else {
            return "Checking this workspace's availability…"
        }
        if let reason = attachment.refusalReason { return reason }
        if let effective = effectiveStatuses[workspaceID], effective != .available {
            return "This workspace is \(effective.rawValue) right now."
        }
        return nil
    }

    /// What the Workspaces menu offers for `workspaceID` on a Timeline whose attached
    /// workspace ids are `attachedIDs`.
    public func menuAction(workspaceID: UUID, attachedIDs: Set<UUID>) -> NetworkWorkspaceMenuAction {
        if attachedIDs.contains(workspaceID) { return .detach }
        if canAttach(workspaceID: workspaceID) { return .attach }
        return .unavailable(refusalReason(workspaceID: workspaceID) ?? "This workspace can't be attached.")
    }

    /// Whether an attach or a detach runs on this Timeline.
    public func isWorking(on timelineID: UUID) -> Bool { runningCalls[timelineID] != nil }

    /// The last failure on this Timeline. The next call on it clears the failure.
    public func failure(on timelineID: UUID) -> NetworkWorkspaceFailure? { failures[timelineID] }

    public func dismissFailure(on timelineID: UUID) { failures[timelineID] = nil }

    /// Attaches `workspaceID` to `timelineID` after the caller's explicit approval.
    ///
    /// - Parameter name: The name of the Workspace, for the message of a failure. The
    ///   Workspace can leave the catalog while the call runs.
    /// - Returns: `true` when the Runtime accepted the attachment.
    @discardableResult
    public func attach(workspaceID: UUID, to timelineID: UUID, name: String? = nil) async -> Bool {
        await perform("Attach", name, on: timelineID) {
            try await self.transport.attachWorkspace(
                workspaceID: workspaceID,
                to: timelineID,
                approved: true
            )
        }
    }

    /// Detaches `workspaceID` from `timelineID`.
    @discardableResult
    public func detach(workspaceID: UUID, from timelineID: UUID, name: String? = nil) async -> Bool {
        await perform("Detach", name, on: timelineID) {
            try await self.transport.detachWorkspace(workspaceID: workspaceID, from: timelineID)
        }
    }

    private func perform(
        _ verb: String, _ name: String?, on timelineID: UUID, _ operation: @MainActor () async throws -> Void
    ) async -> Bool {
        let generation = networkGeneration
        runningCalls[timelineID, default: 0] += 1
        failures[timelineID] = nil
        defer {
            if generation == networkGeneration {
                let others = runningCalls[timelineID, default: 1] - 1
                runningCalls[timelineID] = others == 0 ? nil : others
            }
        }
        do {
            try await operation()
            return generation == networkGeneration
        } catch {
            guard generation == networkGeneration else { return false }
            failures[timelineID] = NetworkWorkspaceFailure(
                title: "Couldn't \(verb) \(name.map { "“\($0)”" } ?? "the Workspace")",
                message: Log.userFriendlyErrorMessage(for: error)
            )
            return false
        }
    }
}

/// A failed attach or detach, for an alert on its Timeline.
public struct NetworkWorkspaceFailure: Equatable, Sendable {
    public let title: String
    public let message: String
}

/// The single action the Workspaces menu offers for one Network workspace.
public enum NetworkWorkspaceMenuAction: Equatable, Sendable {
    /// Already attached to the Timeline; offer detach.
    case detach
    /// Attachable; offer attach (behind a confirmation).
    case attach
    /// Not attachable; show the reason inline instead of an action.
    case unavailable(String)
}
