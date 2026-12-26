import Foundation

/// A notification can describe the destination, never the prompt, answer, or request.
public struct NetworkApprovalAlerts {
    public struct Alert: Sendable {
        public let id: String
        public let timeline: String
        public let runtime: String
    }

    public struct Change: Sendable {
        public let count: Int
        public let post: [Alert]
        public let remove: [String]
    }

    /// The same request can disappear while the Node is offline. Remember its first
    /// appearance for the lifetime of the model, without retaining closed Timelines.
    private struct SeenRequest {
        weak var model: NetworkTimelineModel?
    }
    private var seen: [NetworkAttentionEntry.ID: SeenRequest] = [:]
    private let prefix: String
    private var pending: [NetworkAttentionEntry.ID: NetworkObjectKey] = [:]
    private var notifications: [NetworkAttentionEntry.ID: String] = [:]

    public init(profile: String? = nil) {
        prefix = (profile ?? "me.atkn.Yakamoz") + ".approval."
    }

    /// The dev profile shares the bundle identifier and notification center with the app.
    /// Check the entire suffix so a longer profile name can never match a shorter one.
    public func priorNotifications(in identifiers: [String]) -> [String] {
        identifiers.filter { $0.hasPrefix(prefix) && UUID(uuidString: String($0.dropFirst(prefix.count))) != nil }
    }

    public mutating func update(
        _ requests: [NetworkAttentionEntry], allowed: Bool, isActive: Bool
    ) -> Change {
        seen = seen.filter { $0.value.model != nil }
        pending = Dictionary(uniqueKeysWithValues: requests.map { ($0.id, $0.item.id) })
        var remove = [String]()
        for (id, notification) in notifications where !allowed || pending[id] == nil {
            remove.append(notification)
            notifications[id] = nil
        }
        var post = [Alert]()
        for entry in requests where seen[entry.id]?.model !== entry.model {
            seen[entry.id] = SeenRequest(model: entry.model)
            if let old = notifications.removeValue(forKey: entry.id) { remove.append(old) }
            guard allowed, !isActive, !entry.isAnswerSent else { continue }
            let id = prefix + UUID().uuidString
            notifications[entry.id] = id
            post.append(Alert(id: id, timeline: entry.item.timeline.title, runtime: entry.item.runtime?.name ?? "Runtime"))
        }
        return Change(count: pending.count, post: post, remove: remove)
    }

    public func destination(for notification: String) -> NetworkObjectKey? {
        guard let id = notifications.first(where: { $0.value == notification })?.key else { return nil }
        return pending[id]
    }

    /// Returns nil when a new window is needed.
    public static func window(for timeline: UUID, frontToBack: [UUID?]) -> Int? {
        frontToBack.firstIndex(of: timeline) ?? frontToBack.indices.first
    }
}
