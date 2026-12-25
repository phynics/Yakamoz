import Foundation
import Observation

/// The part of a growing text that the view shows. It limits how often the view draws,
/// because each change parses and lays out the complete answer again.
@MainActor
@Observable
public final class StreamedText {
    public private(set) var shown: String
    @ObservationIgnored private var latest: String
    @ObservationIgnored private var wait: Task<Void, Never>?
    @ObservationIgnored private let interval: Duration

    public init(_ text: String, interval: Duration = .milliseconds(200)) {
        shown = text
        latest = text
        self.interval = interval
    }

    /// Shows the text at once, or after the interval when a change was shown a moment ago.
    /// The last text always arrives.
    public func receive(_ text: String) {
        latest = text
        guard wait == nil else { return }
        show()
    }

    private func show() {
        guard shown != latest else { return wait = nil }
        shown = latest
        wait = Task { [weak self, interval] in
            try? await Task.sleep(for: interval)
            self?.show()
        }
    }
}
