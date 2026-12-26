import Foundation

public enum NetworkAttentionReason: Sendable, Equatable {
    case refused, lost, failed, undecided
}

/// A single state, shared by the sidebar and Attention. Unreachable Timelines never
/// show a ticking clock or an actionable permission.
public enum NetworkTimelineActivity: Sendable, Equatable {
    case incompatible, offline
    case waiting(answerSent: Bool)
    case attention(NetworkAttentionReason)
    case running, limited, finished, quiet

    public var label: String {
        switch self {
        case .incompatible: "Incompatible"
        case .offline: "Offline"
        case .waiting(false): "Waits for approval"
        case .waiting(true): "Answer sent"
        case .attention(.refused): "Turn refused"
        case .attention(.lost): "Lost connection to Turn"
        case .attention(.failed): "Turn failed"
        case .attention(.undecided): "Permission ended without a decision"
        case .running: "Running"
        case .limited: "Limited"
        case .finished: "Finished while you were away"
        case .quiet: "Available"
        }
    }
}

/// One card. A correlation ID is unique only within a Turn, and a Turn ID only
/// within its Timeline. Neither answering nor reconnecting changes this identity.
public struct NetworkAttentionEntry: Identifiable, Sendable {
    public struct ID: Hashable, Sendable {
        public let timelineID: UUID
        public let turnID: String
        public let permissionID: String?
    }

    public var id: ID {
        ID(timelineID: item.id.objectID, turnID: turn.id, permissionID: permission?.id)
    }

    public let item: NetworkTimelineItem
    public let model: NetworkTimelineModel
    public let turn: NetworkTranscriptTurn
    public let activity: NetworkTimelineActivity
    public let permission: NetworkTurnPermission?
    public let askedAt: Date?
    public let isAnswerSent: Bool

    /// An approximate age, never a deadline. Replay does not include an arrival date.
    public func ageInSeconds(at now: Date) -> Int? {
        askedAt.map { max(0, Int(now.timeIntervalSince($0))) / 10 * 10 }
    }
}

public struct NetworkAttention: Sendable {
    public internal(set) var approvals: [NetworkAttentionEntry] = []
    public internal(set) var issues: [NetworkAttentionEntry] = []
    public internal(set) var running: [NetworkAttentionEntry] = []

    public init() {}
}
