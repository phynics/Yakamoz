import Foundation
@testable import YakamozNetwork

/// A Node in memory. A test scripts it by adding updates: each update goes into the
/// replay log, and also to live observers unless the test asks to lose it.
@MainActor
final class ScriptedTurnTransport: NetworkTurnTransport, NetworkHistoryTransport {
    enum Call: Equatable {
        case observe(String)
        case run(String, prompt: String)
        case replay(String, after: Int)
        case cancel(String)
        case answer(String, approved: Bool)
        case history(NetworkHistoryAnchor)
    }

    nonisolated let maximumPromptBytes = 1400
    private(set) var calls: [Call] = []
    /// `run` throws these, one per call, before it waits for the Turn's end.
    var runFailures: [NetworkCallError] = []
    var replayFailures: [NetworkCallError] = []
    /// `turnUpdates` throws these, one per call.
    var observeFailures: [NetworkCallError] = []
    var historyResults: [Result<NetworkHistoryPage, NetworkCallError>] = []
    /// While `true`, a history read waits after it was counted in `calls`.
    var holdsHistory = false
    /// While `true`, a replay waits after it was counted in `calls`.
    var holdsReplay = false
    /// While `true`, a cancellation waits after it was counted in `calls`.
    var holdsCancel = false
    var holdsAnswer = false
    var replayPageSize = 100
    var cancelResult: Result<Bool, NetworkCallError> = .success(true)
    var answerResult: Result<Void, NetworkCallError> = .success(())

    private var log: [String: [NetworkTurnUpdate]] = [:]
    private var observers: [String: AsyncThrowingStream<NetworkTurnUpdate, any Error>.Continuation] = [:]

    func emit(_ update: NetworkTurnUpdate, for turnID: String, loseLive: Bool = false, isStored: Bool = true) {
        if isStored { log[turnID, default: []].append(update) }
        guard !loseLive else { return }
        observers[turnID]?.yield(update)
        if update.outcome != nil { observers[turnID]?.finish() }
    }

    func loseObservation(of turnID: String) {
        observers.removeValue(forKey: turnID)?.finish(throwing: NetworkCallError(reasonCode: "providerOffline", isRetryable: true))
    }

    func runCount(_ turnID: String) -> Int {
        calls.count { if case .run(turnID, _) = $0 { true } else { false } }
    }

    /// Waits until the client made `call`.
    func wait(for call: Call) async throws {
        try await eventually("the call \(call)") { self.calls.contains(call) }
    }

    func runTurn(_ address: NetworkTurnAddress, prompt: String) async throws {
        calls.append(.run(address.clientTurnID, prompt: prompt))
        if !runFailures.isEmpty { throw runFailures.removeFirst() }
        while log[address.clientTurnID]?.last?.outcome == nil { try await Task.sleep(for: .milliseconds(5)) }
    }

    func turnUpdates(_ address: NetworkTurnAddress) async throws -> AsyncThrowingStream<NetworkTurnUpdate, any Error> {
        calls.append(.observe(address.clientTurnID))
        if !observeFailures.isEmpty { throw observeFailures.removeFirst() }
        let (stream, continuation) = AsyncThrowingStream<NetworkTurnUpdate, any Error>.makeStream()
        observers[address.clientTurnID] = continuation
        return stream
    }

    func replayTurn(_ address: NetworkTurnAddress, after cursor: Int) async throws -> NetworkTurnReplayPage {
        calls.append(.replay(address.clientTurnID, after: cursor))
        while holdsReplay { try await Task.sleep(for: .milliseconds(5)) }
        if !replayFailures.isEmpty { throw replayFailures.removeFirst() }
        let rest = (log[address.clientTurnID] ?? []).filter { $0.sequence > cursor }
        let page = Array(rest.prefix(replayPageSize))
        return NetworkTurnReplayPage(updates: page, nextCursor: rest.count > page.count ? page.last?.sequence : nil)
    }

    func cancelTurn(_ address: NetworkTurnAddress) async throws -> Bool {
        calls.append(.cancel(address.clientTurnID))
        while holdsCancel { try await Task.sleep(for: .milliseconds(5)) }
        return try cancelResult.get()
    }

    func answerPermission(_ permissionID: String, approved: Bool, in address: NetworkTurnAddress) async throws {
        calls.append(.answer(permissionID, approved: approved))
        let result = answerResult
        while holdsAnswer { try await Task.sleep(for: .milliseconds(5)) }
        try result.get()
    }

    func history(timelineID: UUID, from anchor: NetworkHistoryAnchor) async throws -> NetworkHistoryPage {
        calls.append(.history(anchor))
        while holdsHistory { try await Task.sleep(for: .milliseconds(5)) }
        return try historyResults.isEmpty ? NetworkHistoryPage(entries: []) : historyResults.removeFirst().get()
    }
}
