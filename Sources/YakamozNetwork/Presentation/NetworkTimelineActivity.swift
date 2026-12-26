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
