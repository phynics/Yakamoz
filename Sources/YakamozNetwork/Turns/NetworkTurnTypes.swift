import Foundation

/// The Timeline and Turn IDs survive a restart. Discovery pins individual
/// subscriptions and responses to the provider that confirmed the Turn.
public struct NetworkTurnAddress: Hashable, Sendable {
    public let timelineID: UUID
    public let clientTurnID: String

    /// Background checks know the exact provider that confirmed this running Turn.
    public let providerID: String?

    public init(timelineID: UUID, clientTurnID: String, providerID: String? = nil) {
        self.providerID = providerID
        self.timelineID = timelineID
        self.clientTurnID = clientTurnID
    }
}

/// How a Turn ended, from a terminal update or from history.
public enum NetworkTurnOutcome: Sendable, Equatable {
    case completed
    case cancelled
    /// The Runtime stopped and gave no reason.
    case endedUnspecified
    /// Nobody knows whether the Runtime received the prompt. Never offer a resend.
    case insertionUnknown
    case unavailable
    /// History holds no reason for a failure, so `reasonCode` and `message` can be `nil`.
    case failed(reasonCode: String?, message: String?)
}

public struct NetworkTurnTool: Sendable, Equatable, Identifiable {
    public enum Status: String, Sendable { case pending, inProgress = "in_progress", completed, failed, unknown }

    public let id: String
    public var title: String?
    public var status: Status
    public var content: String?

    public init(id: String, title: String? = nil, status: Status, content: String? = nil) {
        self.id = id
        self.title = title
        self.status = status
        self.content = content
    }
}

public struct NetworkTurnPermission: Sendable, Equatable, Identifiable {
    public enum Status: String, Sendable {
        case pending, selected, denied, unavailable, connectionLost = "connection_lost", unknown
    }

    /// The correlation ID. It is unique only inside its Turn.
    public let id: String
    public let toolCallID: String
    public let title: String
    public var status: Status

    public init(id: String, toolCallID: String, title: String, status: Status) {
        self.id = id
        self.toolCallID = toolCallID
        self.title = title
        self.status = status
    }
}

public struct NetworkTurnPlan: Sendable, Equatable, Identifiable {
    public struct Entry: Sendable, Equatable {
        public let content: String
        public let priority: String
        public let status: String

        public init(content: String, priority: String, status: String) {
            self.content = content
            self.priority = priority
            self.status = status
        }
    }

    public let id: String
    public let entries: [Entry]
    public let isTruncated: Bool

    public init(id: String, entries: [Entry], isTruncated: Bool = false) {
        self.id = id
        self.entries = entries
        self.isTruncated = isTruncated
    }
}

/// One update of a Turn. One update can carry several parts: a retention snapshot holds
/// text, tools, permissions and plans together.
public struct NetworkTurnUpdate: Sendable, Equatable {
    public enum Text: Sendable, Equatable {
        case append(String)
        /// Replaces all assistant text received so far.
        case replace(String)
    }

    public let sequence: Int
    public var text: Text?
    public var thought: String?
    public var plans: [NetworkTurnPlan]
    public var tools: [NetworkTurnTool]
    public var permissions: [NetworkTurnPermission]
    /// Set only by the Turn's terminal update.
    public var outcome: NetworkTurnOutcome?

    public init(
        sequence: Int,
        text: Text? = nil,
        thought: String? = nil,
        plans: [NetworkTurnPlan] = [],
        tools: [NetworkTurnTool] = [],
        permissions: [NetworkTurnPermission] = [],
        outcome: NetworkTurnOutcome? = nil
    ) {
        self.sequence = sequence
        self.text = text
        self.thought = thought
        self.plans = plans
        self.tools = tools
        self.permissions = permissions
        self.outcome = outcome
    }
}

/// One page of a replay. Pass `nextCursor` unchanged to read the next page.
public struct NetworkTurnReplayPage: Sendable, Equatable {
    public let updates: [NetworkTurnUpdate]
    public let nextCursor: Int?

    public init(updates: [NetworkTurnUpdate], nextCursor: Int? = nil) {
        self.updates = updates
        self.nextCursor = nextCursor
    }
}

/// A failed network call.
public struct NetworkCallError: Error, Sendable, Equatable, LocalizedError {
    public let reasonCode: String
    public let isRetryable: Bool
    public let detail: String

    public init(reasonCode: String, isRetryable: Bool = false, detail: String = "") {
        self.reasonCode = reasonCode
        self.isRetryable = isRetryable
        self.detail = detail
    }

    /// Whether the Node can have run the call although it failed here. Only replay can
    /// then tell what happened to a Turn.
    public var leavesOutcomeUnknown: Bool {
        ["callTimedOut", "callCancelled", "transportFailure", "providerOffline", "observationEnded", "notConnected"]
            .contains(reasonCode)
    }

    /// Whether the call never reached the Node because the network does not offer the target
    /// now. A Node that restarts causes this for a short time.
    public var isTargetMissing: Bool {
        ["timelineUnavailable", "timelineAmbiguous", "runtimeInstanceUnavailable", "callNotSent", "notRunning"]
            .contains(reasonCode)
    }

    public var errorDescription: String? {
        switch reasonCode {
        case "timelineBusy": "Another Turn is running on this Timeline. Try again when it ends."
        case "turnConflict": "This Turn ID was already used for a different message."
        case "timelineQuarantined": "The Node found a damaged journal for this Timeline. It is read-only."
        case "turnCapacityExceeded": "The Node has too many waiting Turns. Try again in a moment."
        case "promptTooLong": "The message is too long to send. \(detail)"
        case "providerOffline": "The Node that owns this Timeline is offline."
        case "notConnected": "Yakamoz is not connected to the network."
        case "callTimedOut": "The Node did not answer in time."
        case "timelineUnavailable": "This Timeline is not on the network now."
        case "timelineAmbiguous": "More than one Node offers this Timeline."
        case "projectNotAllowed": "The operator of the Node does not allow this folder."
        case "projectUnavailable": "This folder does not exist on the Node."
        case "projectInvalid": "The project must be an absolute folder path."
        case "runtimeInstanceUnavailable": "The Runtime of this Timeline is not available."
        default: detail.isEmpty ? "The Node refused the request (\(reasonCode))." : detail
        }
    }
}

/// The calls one Turn needs. Production is `LiveGnosticClientTransport`.
public protocol NetworkTurnTransport: Sendable {
    /// The largest prompt the Node accepts, in UTF-8 bytes.
    var maximumPromptBytes: Int { get }

    /// Returns when the Turn ends. A repeated call with the same address and prompt attaches
    /// to the same Turn and never runs it twice. Throws ``NetworkCallError``.
    func runTurn(_ address: NetworkTurnAddress, prompt: String) async throws

    /// Finishes normally only after the terminal update, and throws ``NetworkCallError``
    /// when observation is lost.
    func turnUpdates(_ address: NetworkTurnAddress) async throws -> AsyncThrowingStream<NetworkTurnUpdate, any Error>

    func replayTurn(_ address: NetworkTurnAddress, after cursor: Int) async throws -> NetworkTurnReplayPage

    /// `true` means the Node accepted the request, not that the Runtime stopped.
    func cancelTurn(_ address: NetworkTurnAddress) async throws -> Bool

    func answerPermission(_ permissionID: String, approved: Bool, in address: NetworkTurnAddress) async throws
}
