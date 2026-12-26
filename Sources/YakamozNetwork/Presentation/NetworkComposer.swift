public struct NetworkDraftSize {
    let bytes: Int
    let limit: Int

    public init(_ text: String, limit: Int) {
        bytes = text.utf8.count
        self.limit = limit
    }

    public var isOverLimit: Bool { bytes > limit }

    public var label: String? {
        guard bytes >= limit - limit / 5 else { return nil }
        return "\(bytes) of \(limit) bytes" + (isOverLimit ? " — Message too long" : "")
    }
}

public enum NetworkChatNotice: Equatable {
    case locked(String)
    case action(String)

    public init?(blocked: String?, quarantined: Bool, error: String?) {
        if let blocked { self = .locked(blocked) }
        else if quarantined { self = .locked("The Node found a damaged journal for this Timeline. It is read-only.") }
        else if let error { self = .action(error) }
        else { return nil }
    }

    public var reason: String? {
        if case let .locked(text) = self { return text }
        return nil
    }
}
