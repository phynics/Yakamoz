import Foundation

/// Where one history read starts. Cursors are opaque.
public enum NetworkHistoryAnchor: Sendable, Equatable {
    case newest
    case before(String)
    case after(String)
}

public struct NetworkHistoryEntry: Sendable, Equatable {
    public enum Content: Sendable, Equatable {
        case prompt(String)
        case answer(String)
        case outcome(NetworkTurnOutcome)
    }

    public let clientTurnID: String
    public let content: Content
    public let timestamp: Date
    public let turnIsRunning: Bool

    public init(clientTurnID: String, content: Content, timestamp: Date, turnIsRunning: Bool = false) {
        self.clientTurnID = clientTurnID
        self.content = content
        self.timestamp = timestamp
        self.turnIsRunning = turnIsRunning
    }
}

/// One page, oldest entry first. Use `hasMore`, never the entry count, to decide whether
/// another page exists.
public struct NetworkHistoryPage: Sendable, Equatable {
    public let entries: [NetworkHistoryEntry]
    public let startCursor: String?
    public let endCursor: String?
    public let hasMore: Bool
    public let isQuarantined: Bool

    public init(
        entries: [NetworkHistoryEntry],
        startCursor: String? = nil,
        endCursor: String? = nil,
        hasMore: Bool = false,
        isQuarantined: Bool = false
    ) {
        self.entries = entries
        self.startCursor = startCursor
        self.endCursor = endCursor
        self.hasMore = hasMore
        self.isQuarantined = isQuarantined
    }
}

public protocol NetworkHistoryTransport: Sendable {
    /// Throws ``NetworkCallError`` with `historyCursorInvalid` when the cursor is stale:
    /// discard every entry and read `newest` again.
    func history(timelineID: UUID, from anchor: NetworkHistoryAnchor) async throws -> NetworkHistoryPage
}

/// One Turn as history tells it.
public struct NetworkHistoryTurn: Sendable, Equatable, Identifiable {
    /// The client Turn ID.
    public let id: String
    public var prompt: String
    public var answer: String
    public var outcome: NetworkTurnOutcome?
    public var isRunning: Bool
    public var timestamp: Date

    /// Whether the loaded part starts inside the answer. The prompt always comes first.
    public var answerIsCut: Bool { prompt.isEmpty }
}

/// The loaded part of a Timeline's history. Long text spans several entries, so it is
/// joined here.
public struct NetworkHistory: Sendable, Equatable {
    public private(set) var entries: [NetworkHistoryEntry] = []
    public private(set) var startCursor: String?
    public private(set) var endCursor: String?
    public private(set) var hasOlder = false
    public private(set) var isQuarantined = false

    public init() {}

    public mutating func replace(with page: NetworkHistoryPage) {
        entries = page.entries
        startCursor = page.startCursor
        endCursor = page.endCursor
        hasOlder = page.hasMore
        isQuarantined = page.isQuarantined
    }

    public mutating func prepend(_ page: NetworkHistoryPage) {
        entries = page.entries + entries
        startCursor = page.startCursor ?? startCursor
        hasOlder = page.hasMore
    }

    public mutating func append(_ page: NetworkHistoryPage) {
        entries += page.entries
        endCursor = page.endCursor ?? endCursor
        startCursor = startCursor ?? page.startCursor
        isQuarantined = page.isQuarantined
    }

    public var turns: [NetworkHistoryTurn] {
        var result: [NetworkHistoryTurn] = []
        for entry in entries {
            if result.last?.id != entry.clientTurnID {
                result.append(NetworkHistoryTurn(
                    id: entry.clientTurnID, prompt: "", answer: "", outcome: nil,
                    isRunning: entry.turnIsRunning, timestamp: entry.timestamp
                ))
            }
            let index = result.count - 1
            switch entry.content {
            case let .prompt(text): result[index].prompt += text
            case let .answer(text): result[index].answer += text
            case let .outcome(outcome):
                result[index].outcome = outcome
                result[index].isRunning = false
            }
        }
        return result
    }
}

/// Creates and renames Timelines.
public protocol NetworkTimelineActions: Sendable {
    /// The absolute folders in which a Runtime may work. An empty list means that the
    /// operator allows no project folder.
    func projectRoots(runtimeInstanceID: UUID) async throws -> [String]

    /// - Parameter projectPath: An absolute folder, or `nil` for a scratch folder.
    /// - Returns: The ID of the new Timeline.
    func createTimeline(title: String, runtimeInstanceID: UUID, projectPath: String?) async throws -> UUID

    func renameTimeline(_ timelineID: UUID, to title: String) async throws
}
