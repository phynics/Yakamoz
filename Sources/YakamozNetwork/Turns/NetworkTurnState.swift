import Foundation

/// One ordered part of a Turn's answer.
public enum NetworkTurnSegment: Sendable, Equatable {
    case text(String)
    case thought(String)
    /// The ID of an entry in ``NetworkTurnState/tools``.
    case tool(String)
}

/// Everything known about one Turn, folded from live and replayed updates.
///
/// The rules come from Gnostic's "Observe a Turn and reconnect" recipe. The cursor never
/// moves past a gap: a live update that skips a sequence waits in `buffered` until replay
/// fills the hole.
public struct NetworkTurnState: Sendable, Equatable {
    /// The highest sequence applied.
    public private(set) var cursor = 0
    public private(set) var segments: [NetworkTurnSegment] = []
    public private(set) var tools: [NetworkTurnTool] = []
    public private(set) var plans: [NetworkTurnPlan] = []
    public private(set) var permissions: [NetworkTurnPermission] = []
    public private(set) var outcome: NetworkTurnOutcome?
    /// Only live delivery establishes a local time, even if replay fills a gap first.
    private(set) var permissionArrivals: [String: Date] = [:]
    private var buffered: [Int: NetworkTurnUpdate] = [:]

    public init() {}

    /// Whether replay must fill a hole before the buffered updates can be applied.
    public var hasGap: Bool { !buffered.isEmpty }
    public var isFinished: Bool { outcome != nil }

    public var text: String {
        segments.reduce(into: "") { result, segment in
            if case let .text(value) = segment { result += value }
        }
    }

    /// Requests the user can still answer. A finished Turn has none.
    public var pendingPermissions: [NetworkTurnPermission] {
        isFinished ? [] : permissions.filter { $0.status == .pending }
    }

    public mutating func receiveLive(_ update: NetworkTurnUpdate, at arrival: Date = .now) {
        guard !isFinished, update.sequence > cursor else { return }
        for request in update.permissions where request.status == .pending {
            if permissionArrivals[request.id] == nil && !permissions.contains(where: { $0.id == request.id }) {
                permissionArrivals[request.id] = arrival
            }
        }
        guard update.sequence == cursor + 1 else {
            buffered[update.sequence] = update
            return
        }
        apply(update)
        applyBuffered()
    }

    /// Applies one replay page. Replay can skip sequences, because the Node folds old
    /// updates into a snapshot.
    public mutating func receiveReplay(_ updates: [NetworkTurnUpdate]) {
        for update in updates where !isFinished && update.sequence > cursor {
            apply(update)
        }
        applyBuffered()
    }

    /// Call this after a complete replay. The Node stores each update before it sends it, so
    /// an update that is still missing is no longer available.
    public mutating func skipGap() {
        for update in buffered.values.sorted(by: { $0.sequence < $1.sequence }) where !isFinished {
            apply(update)
        }
        buffered = [:]
    }

    /// Ends the Turn when a call told the outcome and no terminal update exists.
    public mutating func end(_ outcome: NetworkTurnOutcome) {
        if self.outcome == nil { self.outcome = outcome }
        buffered = [:]
    }

    private mutating func applyBuffered() {
        buffered = buffered.filter { $0.key > cursor }
        while !isFinished, let next = buffered.removeValue(forKey: cursor + 1) {
            apply(next)
        }
        if isFinished { buffered = [:] }
    }

    private mutating func apply(_ update: NetworkTurnUpdate) {
        cursor = update.sequence
        if let thought = update.thought, !thought.isEmpty { appendThought(thought) }
        switch update.text {
        case let .append(value) where !value.isEmpty: appendText(value)
        case let .replace(value): replaceText(value)
        case .append, nil: break
        }
        for plan in update.plans { upsert(plan) }
        for tool in update.tools { upsert(tool) }
        for permission in update.permissions { upsert(permission) }
        if let outcome = update.outcome { self.outcome = outcome }
    }

    private mutating func appendText(_ value: String) {
        if case let .text(existing)? = segments.last {
            segments[segments.count - 1] = .text(existing + value)
        } else {
            segments.append(.text(value))
        }
    }

    private mutating func appendThought(_ value: String) {
        if case let .thought(existing)? = segments.last {
            segments[segments.count - 1] = .thought(existing + value)
        } else {
            segments.append(.thought(value))
        }
    }

    private mutating func replaceText(_ value: String) {
        let isText: (NetworkTurnSegment) -> Bool = { if case .text = $0 { true } else { false } }
        let index = segments.firstIndex(where: isText)
        segments.removeAll(where: isText)
        guard !value.isEmpty else { return }
        segments.insert(.text(value), at: index ?? segments.endIndex)
    }

    /// A later state can omit the title and the content, so keep what is known.
    private mutating func upsert(_ tool: NetworkTurnTool) {
        guard let index = tools.firstIndex(where: { $0.id == tool.id }) else {
            tools.append(tool)
            segments.append(.tool(tool.id))
            return
        }
        tools[index].status = tool.status
        if let title = tool.title { tools[index].title = title }
        if let content = tool.content { tools[index].content = content }
    }

    private mutating func upsert(_ plan: NetworkTurnPlan) {
        if let index = plans.firstIndex(where: { $0.id == plan.id }) {
            plans[index] = plan
        } else {
            plans.append(plan)
        }
    }

    private mutating func upsert(_ permission: NetworkTurnPermission) {
        if let index = permissions.firstIndex(where: { $0.id == permission.id }) {
            permissions[index].status = permission.status
        } else {
            permissions.append(permission)
        }
    }
}
