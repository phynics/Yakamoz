import Foundation

/// One window owns the destinations. Turn models and drafts stay in the shared store.
public struct NetworkPanes: Equatable, Sendable {
    public enum Pane: Sendable { case first, second }

    public private(set) var first: NetworkSidebarSelection?
    public private(set) var second: NetworkObjectKey?
    public private(set) var lastSecond: NetworkObjectKey?
    public private(set) var active: Pane = .first

    public init() {}

    public var primaryTimeline: NetworkObjectKey? {
        if case let .timeline(key) = first { return key }
        return nil
    }

    public var activeTimeline: NetworkObjectKey? { active == .second ? second : primaryTimeline }
    public var canToggle: Bool { second != nil || lastSecond != nil }

    /// A link to a visible Timeline focuses its pane. Explicit sidebar selection
    /// can still move it into the primary pane.
    public mutating func follow(_ destination: NetworkSidebarSelection) {
        if case let .timeline(key) = destination, key.objectID == second?.objectID {
            activate(.second)
        } else {
            select(destination)
        }
    }

    public mutating func select(_ destination: NetworkSidebarSelection?) {
        first = destination
        active = .first
        guard let id = primaryTimeline?.objectID else { return }
        if second?.objectID == id { second = nil }
        if lastSecond?.objectID == id { lastSecond = nil }
    }

    public mutating func openBeside(_ key: NetworkObjectKey) {
        guard key.objectID != primaryTimeline?.objectID else { return }
        lastSecond = key
        second = key
        active = .second
    }

    public mutating func activate(_ pane: Pane) {
        active = second == nil ? .first : pane
    }

    public mutating func toggle() {
        if second != nil {
            second = nil
            active = .first
        } else if let lastSecond {
            openBeside(lastSecond)
        }
    }

    public mutating func close(_ keys: [NetworkObjectKey]) {
        let ids = Set(keys.map(\.objectID))
        if let lastSecond, ids.contains(lastSecond.objectID) { self.lastSecond = nil }
        if let second, ids.contains(second.objectID) {
            self.second = nil
            active = .first
        }
        if let key = primaryTimeline, ids.contains(key.objectID) {
            select(second.map(NetworkSidebarSelection.timeline))
        }
    }

    /// A provider ID can change without changing the underlying Timeline, draft or active pane.
    public mutating func refresh(_ current: (NetworkObjectKey) -> NetworkObjectKey) {
        if let key = primaryTimeline { first = .timeline(current(key)) }
        second = second.map(current)
        lastSecond = lastSecond.map(current)
    }
}
