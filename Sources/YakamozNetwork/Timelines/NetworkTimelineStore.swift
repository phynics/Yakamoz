import Foundation

/// Keeps one ``NetworkTimelineModel`` for each opened Timeline, so that a Turn and its
/// transcript survive navigation.
@MainActor
public final class NetworkTimelineStore {
    private let transport: any NetworkTurnTransport & NetworkHistoryTransport
    private var models: [UUID: NetworkTimelineModel] = [:]

    public init(transport: any NetworkTurnTransport & NetworkHistoryTransport) {
        self.transport = transport
    }

    public func model(for timelineID: UUID) -> NetworkTimelineModel {
        if let model = models[timelineID] { return model }
        let model = NetworkTimelineModel(timelineID: timelineID, transport: transport)
        models[timelineID] = model
        return model
    }

    /// Forgets the Timeline. Its Turns keep running on their Node.
    public func close(_ timelineID: UUID) {
        models.removeValue(forKey: timelineID)?.detach()
    }

    /// A different network can use the same IDs. No draft, observer or read
    /// mark from the old network may be reused there.
    public func reset() {
        for model in models.values { model.detach() }
        models.removeAll()
    }
}
