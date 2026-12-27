public extension NetworkTurnPlan {
    var completedCount: Int { entries.count { $0.status == "completed" } }
}

public extension NetworkTurnPlan.Entry {
    var stateLabel: String {
        switch status {
        case "completed": "Completed"
        case "in_progress": "In progress"
        case "pending": "Pending"
        default: "Unknown status"
        }
    }
}

public extension NetworkTurnPermission {
    var endedWithoutDecision: Bool { status == .unavailable || status == .connectionLost }

    /// The Node reports the result but does not identify the client that answered.
    var decision: String? {
        switch status {
        case .pending: nil
        case .selected: "Approved: \(title)"
        case .denied: "Denied: \(title)"
        case .unavailable: "Ended without a decision: \(title)"
        case .connectionLost: "Connection lost before a decision: \(title)"
        case .unknown: "Unknown permission status: \(title)"
        }
    }
}

/// The notice under a Turn, and whether the user can act on it.
public struct NetworkTurnNotice: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        /// Sends the same Turn again. Safe, because the Node did not start it.
        case tryAgain
        /// Attaches to the same Turn again.
        case checkAgain
        /// Reads the part of history that is missing.
        case loadRest
    }

    public let text: String
    public let isError: Bool
    public let action: Action?

    public init(text: String, isError: Bool, action: Action? = nil) {
        self.text = text
        self.isError = isError
        self.action = action
    }
}

public extension NetworkTranscriptTurn {
    /// What a running Turn does now. `nil` while it only waits for an answer of the user.
    var activity: String? {
        guard phase == .running else { return nil }
        if isStopping { return "Stopping…" }
        if isStopPending { return "Waiting to stop…" }
        return pendingPermissions.isEmpty ? "Working…" : nil
    }

    /// `nil` for a running Turn and for a completed Turn.
    var notice: NetworkTurnNotice? {
        switch phase {
        case .running, .ended(.completed):
            nil
        case .ended(.cancelled):
            NetworkTurnNotice(text: "Cancelled", isError: false)
        case .ended(.endedUnspecified):
            NetworkTurnNotice(text: "The Executor stopped without a reason. The answer can be incomplete.", isError: false)
        case .ended(.insertionUnknown):
            NetworkTurnNotice(
                text: "Result not known. The holder can’t confirm whether the Executor received this message. Check the result before you send it again.",
                isError: true
            )
        case .ended(.unavailable):
            NetworkTurnNotice(text: "Result not known. The holder could not read how this Turn ended.", isError: true)
        case let .ended(.failed(reasonCode, message)):
            NetworkTurnNotice(text: message ?? reasonCode.map { "The Turn failed (\($0))." } ?? "The Turn failed.", isError: true)
        case .endNotLoaded:
            NetworkTurnNotice(text: "The end of this Turn is not loaded.", isError: false, action: .loadRest)
        case let .refused(error):
            NetworkTurnNotice(text: error.localizedDescription, isError: true, action: error.isRetryable ? .tryAgain : nil)
        case let .observationLost(error):
            NetworkTurnNotice(
                text: "Result not known. This Turn may still be running. \(error.localizedDescription)",
                isError: true, action: .checkAgain
            )
        }
    }
}
