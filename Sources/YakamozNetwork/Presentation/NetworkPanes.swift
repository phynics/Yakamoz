import Foundation

/// One window owns the destinations. Turn models and drafts stay in the shared store.
public struct NetworkPanes: Equatable, Sendable {
    public enum Pane: Sendable { case first, second }
    public enum Direction: Sendable { case back, forward }
    public enum Move: Sendable { case moved, unavailable, otherPane }
    public enum Position: Equatable, Sendable {
        case latest
        case turn(String)
    }

    private struct Visit: Equatable, Sendable {
        var page: NetworkSidebarSelection
        var position: Position = .latest

        var timeline: NetworkObjectKey? {
            if case let .timeline(key) = page { return key }
            return nil
        }
    }

    private struct Reader: Equatable, Sendable {
        var current: Visit?
        var past: [Visit] = []
        var future: [Visit] = []

        func next(_ direction: Direction) -> Visit? {
            direction == .back ? past.last : future.last
        }

        mutating func visit(_ destination: Visit?) {
            guard let destination else { self = Reader(); return }
            if current?.page == destination.page { return }
            if let current { past.append(current) }
            if past.count > 50 { past.removeFirst() }
            future.removeAll()
            current = destination
        }

        mutating func move(_ direction: Direction, to visit: Visit) {
            if direction == .back {
                past.removeLast()
                if let current { future.append(current) }
            } else {
                future.removeLast()
                if let current { past.append(current) }
            }
            current = visit
        }

        mutating func discard(_ ids: Set<UUID>) {
            func matches(_ visit: Visit) -> Bool {
                guard let key = visit.timeline else { return false }
                return ids.contains(key.objectID)
            }
            past.removeAll(where: matches)
            future.removeAll(where: matches)
            if let current, matches(current) { self.current?.position = .latest }
        }
    }

    private var primary = Reader()
    private var beside = Reader()
    private var split = false
    public private(set) var active: Pane = .first

    public init() {}

    public var first: NetworkSidebarSelection? { primary.current?.page }
    public var primaryTimeline: NetworkObjectKey? { primary.current?.timeline }
    public var lastSecond: NetworkObjectKey? { beside.current?.timeline }
    public var second: NetworkObjectKey? { split ? lastSecond : nil }
    public var activeTimeline: NetworkObjectKey? { active == .second ? second : primaryTimeline }
    public var canToggle: Bool { lastSecond != nil }
    public var canReturnFromAttention: Bool { first == .attention && primary.past.last?.timeline != nil }

    public func position(in pane: Pane) -> Position {
        (pane == .first ? primary : beside).current?.position ?? .latest
    }

    /// Ignore scroll events from a view that is leaving the hierarchy.
    public mutating func setPosition(_ position: Position, in pane: Pane, for id: UUID) {
        guard (pane == .first ? primaryTimeline : second)?.objectID == id else { return }
        if pane == .first { primary.current?.position = position }
        else { beside.current?.position = position }
    }

    public func canMove(_ direction: Direction, in pane: Pane? = nil) -> Bool {
        ((pane ?? active) == .first ? primary : beside).next(direction) != nil
    }

    /// Resolve before popping. A peer may have restarted or the saved Turn may be gone.
    public mutating func move(
        _ direction: Direction,
        resolving resolve: (NetworkSidebarSelection, Position) -> NetworkSidebarSelection? = { page, _ in page }
    ) -> Move {
        guard var visit = (active == .first ? primary : beside).next(direction),
              let page = resolve(visit.page, visit.position) else { return .unavailable }
        visit.page = page
        if let key = visit.timeline, key.objectID == (active == .first ? second : primaryTimeline)?.objectID {
            return .otherPane
        }
        if active == .first {
            primary.move(direction, to: visit)
            if let key = visit.timeline, key.objectID == lastSecond?.objectID { beside = Reader() }
        } else {
            beside.move(direction, to: visit)
        }
        return .moved
    }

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
        active = .first
        if case let .timeline(key) = destination, key.objectID == lastSecond?.objectID {
            primary.visit(Visit(page: .timeline(key), position: position(in: .second)))
            beside = Reader()
            split = false
        } else {
            primary.visit(destination.map { Visit(page: $0) })
        }
    }

    public mutating func openBeside(_ key: NetworkObjectKey) {
        guard key.objectID != primaryTimeline?.objectID else { return }
        beside.visit(Visit(page: .timeline(key)))
        split = true
        active = .second
    }

    public mutating func activate(_ pane: Pane) {
        active = second == nil ? .first : pane
    }

    public mutating func toggle() {
        guard canToggle else { return }
        split.toggle()
        active = split ? .second : .first
    }

    public mutating func discardHistory(for ids: Set<UUID>) {
        primary.discard(ids)
        beside.discard(ids)
    }

    public mutating func close(_ keys: [NetworkObjectKey]) {
        let ids = Set(keys.map(\.objectID))
        discardHistory(for: ids)
        if let lastSecond, ids.contains(lastSecond.objectID) {
            beside = Reader()
            split = false
            active = .first
        }
        if let key = primaryTimeline, ids.contains(key.objectID) {
            primary = split ? beside : Reader()
            if split { beside = Reader() }
            split = false
            active = .first
        }
    }

    /// Hidden visits resolve lazily. A provider restart must not create a visit.
    public mutating func refresh(_ current: (NetworkObjectKey) -> NetworkObjectKey) {
        if let key = primaryTimeline { primary.current?.page = .timeline(current(key)) }
        if let key = lastSecond { beside.current?.page = .timeline(current(key)) }
    }
}
