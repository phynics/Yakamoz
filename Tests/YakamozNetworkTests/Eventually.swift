import Foundation

struct EventuallyTimeout: Error, CustomStringConvertible {
    let description: String
}

/// Polls `condition` until it holds. It throws after `limit`, so a broken test fails with
/// a clear message and does not hang.
@MainActor
func eventually(
    _ what: String,
    limit: Duration = .seconds(5),
    _ condition: @MainActor () -> Bool
) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now + limit
    while !condition() {
        guard clock.now < deadline else { throw EventuallyTimeout(description: "Timed out waiting for \(what)") }
        try await Task.sleep(for: .milliseconds(5))
    }
}
