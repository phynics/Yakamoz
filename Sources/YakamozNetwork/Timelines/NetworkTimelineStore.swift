import Foundation
import Observation

/// Keeps one ``NetworkTimelineModel`` for each open or observed Timeline, so that a Turn and its
/// transcript survive navigation.
@MainActor
@Observable
public final class NetworkTimelineStore {
    private let transport: any NetworkTurnTransport & NetworkHistoryTransport
    private var models: [UUID: NetworkTimelineModel] = [:]

    private var visible: [UUID: UUID] = [:]
    private var seen: [UUID: SeenTurn] = [:]

    public init(transport: any NetworkTurnTransport & NetworkHistoryTransport) {
        self.transport = transport
    }

    public func model(for timelineID: UUID) -> NetworkTimelineModel {
        if let model = models[timelineID] { return model }
        let model = NetworkTimelineModel(timelineID: timelineID, transport: transport)
        models[timelineID] = model
        return model
    }

    func suspendPermissions(for ids: Set<UUID>, recheck: @escaping () -> Void) {
        for id in ids { models[id]?.suspendPermissions(recheck: recheck) }
    }

    func isFollowing(_ id: UUID) -> Bool { models[id]?.isBusy == true }

    /// Forgets the Timeline. Its Turns keep running on their Node.
    public func close(_ timelineID: UUID) {
        seen[timelineID] = nil
        models.removeValue(forKey: timelineID)?.detach()
    }

    /// A different network can use the same IDs. No draft, observer or read
    /// mark from the old network may be reused there.
    public func reset() {
        for model in models.values { model.detach() }
        models.removeAll()
        visible.removeAll()
        seen.removeAll()
    }

    /// The front window reports its visible Timeline, and clears it on losing focus.
    /// While visible every update counts as seen. Record the last one on departure,
    /// so that the next decision on the same Turn still gets its own mark.
    public func setVisibleTimeline(_ id: UUID?, in window: UUID) {
        if let old = visible[window], old != id {
            seen[old] = models[old]?.turns.last.map(SeenTurn.init)
        }
        visible[window] = id
    }

    private struct SeenTurn {
        let id: String
        let ended: Bool
        let undecided: Set<String>

        init(_ turn: NetworkTranscriptTurn) {
            id = turn.id
            if case .ended = turn.phase { ended = true } else { ended = false }
            undecided = Set(turn.permissions.compactMap {
                $0.status == .unavailable || $0.status == .connectionLost ? $0.id : nil
            })
        }
    }

    public func activity(for item: NetworkTimelineItem) -> NetworkTimelineActivity {
        let model = models[item.id.objectID]
        let turns = model?.turns ?? []
        return activity(for: item, model: model, turns: turns)
    }

    public func followedCount(on node: NetworkNode) -> Int {
        Set(node.timelines.map(\.key.objectID)).reduce(0) { total, id in
            total + (models[id]?.turns.count { $0.phase == .running } ?? 0)
        }
    }

    public func runningSince(_ item: NetworkTimelineItem) -> Date? {
        guard !item.isAmbiguous else { return nil }
        return models[item.id.objectID]?.turns.last(where: { $0.phase == .running })?.startedAt
    }

    private func activity(
        for item: NetworkTimelineItem, model: NetworkTimelineModel?, turns: [NetworkTranscriptTurn]
    ) -> NetworkTimelineActivity {
        if case .incompatible = item.status { return .incompatible }
        if item.status == .offline { return .offline }
        if item.isAmbiguous { return .limited }
        let limited = item.status != .live || item.runtime?.backendHealth == .failed || item.runtime == nil
        guard let model, let turn = turns.last else { return limited ? .limited : .quiet }

        // A second send can be refused while the first Turn still needs a decision.
        var waiting = false
        for running in turns where running.phase == .running {
            for request in running.pendingPermissions {
                if !model.isAnswerSent(request, in: running.id) { return .waiting(answerSent: false) }
                waiting = true
            }
        }
        if waiting { return .waiting(answerSent: true) }
        switch turn.phase {
        case .refused: return .attention(.refused)
        case .observationLost: return .attention(.lost)
        default: break
        }

        let current = SeenTurn(turn)
        let prior = seen[model.timelineID].flatMap { $0.id == turn.id ? $0 : nil }
        let away = !visible.values.contains(model.timelineID)
        let unread = away && current.ended && prior?.ended != true && model.followedWhileRunning(turn.id)
        if unread && turn.notice?.isError == true { return .attention(.failed) }
        if away && !current.undecided.isSubset(of: prior?.undecided ?? []) { return .attention(.undecided) }
        if turn.phase == .running { return .running }
        if limited { return .limited }
        return unread ? .finished : .quiet
    }

    /// Preserve sidebar order, even when a request is answered. Reading this projection
    /// never opens a new Timeline or initiates a network call.
    public func attention(in content: NetworkSidebarContent) -> NetworkAttention {
        var page = NetworkAttention()
        var included = Set<UUID>()
        for item in content.timelines {
            guard !item.isAmbiguous, let model = models[item.id.objectID] else { continue }
            let turns = model.turns
            guard let latest = turns.last else { continue }
            let activity = activity(for: item, model: model, turns: turns)
            guard activity != .offline, activity != .incompatible, included.insert(model.timelineID).inserted else { continue }
            func entry(_ turn: NetworkTranscriptTurn, _ request: NetworkTurnPermission? = nil) -> NetworkAttentionEntry {
                NetworkAttentionEntry(
                    item: item, model: model, turn: turn, activity: activity, permission: request,
                    askedAt: request.flatMap { model.askedAt($0, in: turn.id) },
                    isAnswerSent: request.map { model.isAnswerSent($0, in: turn.id) } ?? false
                )
            }
            switch activity {
            case .waiting:
                for turn in turns where turn.phase == .running {
                    page.approvals.append(contentsOf: turn.pendingPermissions.map { entry(turn, $0) })
                }
            case .attention: page.issues.append(entry(latest))
            case .running: page.running.append(entry(latest))
            default: break
            }
        }
        return page
    }
}
