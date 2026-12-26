import Foundation
import Observation

/// One raw event that this client saw on the broker. For people only: the network can drop
/// events, so the app never bases a decision on them.
public struct NetworkWireEvent: Sendable, Equatable, Codable {
    public let kind: String
    public let sourceID: String?
    public let correlationID: String?
    public let objectType: String?
    public let objectID: UUID?
    public let channelID: String?
    /// At most 1,800 bytes. The Gnostic client cuts longer payloads.
    public let payload: String

    public init(
        kind: String, sourceID: String? = nil, correlationID: String? = nil, objectType: String? = nil,
        objectID: UUID? = nil, channelID: String? = nil, payload: String
    ) {
        self.kind = kind
        self.sourceID = sourceID
        self.correlationID = correlationID
        self.objectType = objectType
        self.objectID = objectID
        self.channelID = channelID
        self.payload = payload
    }

    /// Preserve the envelope and the original payload, including a partial JSON payload.
    public var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    /// The payload with indentation when it is JSON, else unchanged.
    public var readablePayload: String {
        guard let object = try? JSONSerialization.jsonObject(with: Data(payload.utf8)),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return payload }
        return String(decoding: data, as: UTF8.self)
    }
}

/// What a Node says about one Timeline.
public struct NetworkTimelineDiagnostics: Sendable, Equatable {
    /// `live`, `resumable`, `lost` or `ambiguous`; `nil` when the Node does not say.
    public let sessionState: String?
    public let contextWasLost: Bool
    public let sessionMessage: String?
    public let journalState: String?
    public let journalMessage: String?

    public init(
        sessionState: String?, contextWasLost: Bool, sessionMessage: String?,
        journalState: String?, journalMessage: String?
    ) {
        self.sessionState = sessionState
        self.contextWasLost = contextWasLost
        self.sessionMessage = sessionMessage
        self.journalState = journalState
        self.journalMessage = journalMessage
    }
}

public protocol NetworkInspectionTransport: Sendable {
    /// The events of the current connection. The stream does not end when that connection
    /// closes, so cancel the iteration. Throws when there is no connection.
    func wireEvents() async throws -> AsyncStream<NetworkWireEvent>
    func nodeDiagnostics(providerID: String) async throws -> NetworkNodeDiagnostics
    func timelineDiagnostics(_ timelineID: UUID) async throws -> NetworkTimelineDiagnostics
}

/// The newest raw events, in memory only.
@MainActor
@Observable
public final class NetworkWireLog {
    public struct Row: Identifiable, Sendable, Equatable {
        public let id: Int
        public let time: Date
        public let event: NetworkWireEvent
    }

    public enum Scope: Hashable, Sendable {
        case everything
        case timeline(UUID)
        case node(Set<String>)

        func includes(_ event: NetworkWireEvent) -> Bool {
            switch self {
            case .everything: true
            case let .node(providers): event.sourceID.map(providers.contains) == true
            case let .timeline(id): event.objectID == id || NetworkTurnHint(event)?.timelineID == id
            }
        }
    }

    public static let capacity = 500

    public var scope: Scope = .everything
    private var frozen: [Row]?
    public var isPaused: Bool {
        get { frozen != nil }
        set {
            if newValue != isPaused { frozen = newValue ? rows : nil }
        }
    }

    public private(set) var rows: [Row] = []
    /// Empty means every kind.
    public var kinds: Set<String> = []
    /// Matches the source, the object, the channel or the payload.
    public var search = ""

    private var nextID = 0

    public init() {}

    public var visibleRows: [Row] {
        (frozen ?? rows).filter { row in
            guard scope.includes(row.event) else { return false }
            guard kinds.isEmpty || kinds.contains(row.event.kind) else { return false }
            guard !search.isEmpty else { return true }
            let event = row.event
            return [event.sourceID, event.objectID?.uuidString, event.channelID, event.payload]
                .contains { $0?.localizedCaseInsensitiveContains(search) == true }
        }
    }

    public func append(_ event: NetworkWireEvent, at time: Date = .now) {
        rows.append(Row(id: nextID, time: time, event: event))
        nextID += 1
        if rows.count > Self.capacity { rows.removeFirst(rows.count - Self.capacity) }
    }

    public func clear() {
        rows = []
        if isPaused { frozen = [] }
    }

    /// Records until the task is cancelled.
    public func record(from transport: any NetworkInspectionTransport) async {
        guard let events = try? await transport.wireEvents() else { return }
        for await event in events {
            guard !Task.isCancelled else { return }
            append(event)
        }
    }
}
