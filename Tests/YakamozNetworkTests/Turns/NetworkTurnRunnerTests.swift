import Foundation
import Testing
@testable import YakamozNetwork

@Suite("Network Turn runner", .timeLimit(.minutes(1)))
@MainActor
struct NetworkTurnRunnerTests {
    private let transport = ScriptedTurnTransport()
    private let address = NetworkTurnAddress(timelineID: UUID(), clientTurnID: "turn")
    private let last = LastState()

    @MainActor final class LastState { var state = NetworkTurnState() }

    private func follow(
        prompt: String? = "hi",
        from state: NetworkTurnState = .init(),
        silence: Duration = .seconds(60),
        attempts: Int = 3
    ) -> Task<NetworkTurnRunEnd, Never> {
        let runner = NetworkTurnRunner(
            transport: transport,
            policy: .init(silence: silence, maximumAttempts: attempts, retryDelay: .milliseconds(5))
        )
        let (address, last) = (address, last)
        return Task { await runner.follow(address, prompt: prompt, from: state) { state in await MainActor.run { last.state = state } } }
    }

    @Test func `subscribes before it runs and ends with the terminal update`() async throws {
        let turn = follow()
        try await transport.wait(for: .run("turn", prompt: "hi"))
        #expect(transport.calls.first == .observe("turn"))
        transport.emit(.init(sequence: 1, text: .append("ok")), for: "turn")
        transport.emit(.init(sequence: 2, outcome: .completed), for: "turn")
        #expect(await turn.value == .finished)
        #expect(last.state.text == "ok")
    }

    @Test func `fills a lost live update from replay`() async throws {
        let turn = follow()
        try await transport.wait(for: .run("turn", prompt: "hi"))
        transport.emit(.init(sequence: 1, text: .append("a")), for: "turn")
        transport.emit(.init(sequence: 2, text: .append("b")), for: "turn", loseLive: true)
        transport.emit(.init(sequence: 3, text: .append("c")), for: "turn")
        transport.emit(.init(sequence: 4, outcome: .completed), for: "turn")
        #expect(await turn.value == .finished)
        #expect(last.state.text == "abc")
    }

    @Test func `reads every replay page`() async throws {
        transport.replayPageSize = 2
        for sequence in 1 ... 7 { transport.emit(.init(sequence: sequence, text: .append("\(sequence)")), for: "turn") }
        transport.emit(.init(sequence: 8, outcome: .completed), for: "turn")
        #expect(await follow(prompt: nil).value == .finished)
        #expect(last.state.text == "1234567")
        #expect(transport.runCount("turn") == 0)
    }

    @Test func `finds the end by replay when live goes silent`() async throws {
        let turn = follow(prompt: nil, silence: .milliseconds(30))
        try await transport.wait(for: .replay("turn", after: 0))
        transport.emit(.init(sequence: 1, outcome: .completed), for: "turn", loseLive: true)
        #expect(await turn.value == .finished)
    }

    @Test func `sends the message again when nothing arrives`() async throws {
        let turn = follow(silence: .milliseconds(30))
        try await eventually("the second run") { transport.runCount("turn") >= 2 }
        transport.emit(.init(sequence: 1, text: .append("ok")), for: "turn")
        try await eventually("the text") { last.state.text == "ok" }
        let runs = transport.runCount("turn")
        try await Task.sleep(for: .milliseconds(100))
        #expect(transport.runCount("turn") == runs)
        transport.emit(.init(sequence: 2, outcome: .completed), for: "turn")
        #expect(await turn.value == .finished)
    }

    @Test func `reports a refused run and does not repeat it`() async {
        let busy = NetworkCallError(reasonCode: "timelineBusy", isRetryable: true)
        transport.runFailures = [busy]
        #expect(await follow().value == .refused(busy))
        #expect(transport.runCount("turn") == 1)
    }

    @Test func `attaches again after a lost connection with the same Turn ID`() async throws {
        let turn = follow()
        try await transport.wait(for: .run("turn", prompt: "hi"))
        transport.emit(.init(sequence: 1, text: .append("a")), for: "turn")
        transport.loseObservation(of: "turn")
        transport.emit(.init(sequence: 2, text: .append("b")), for: "turn")
        try await transport.wait(for: .replay("turn", after: 1))
        transport.emit(.init(sequence: 3, outcome: .completed), for: "turn")
        #expect(await turn.value == .finished)
        #expect(last.state.text == "ab")
        #expect(transport.calls.count { $0 == .observe("turn") } == 2)
    }

    @Test func `treats a run timeout as unknown, not as a refusal`() async throws {
        transport.runFailures = [NetworkCallError(reasonCode: "callTimedOut")]
        let turn = follow()
        // Replay is still empty, so only the error decides between a refusal and a new attach.
        try await eventually("the second run") { transport.runCount("turn") == 2 }
        transport.emit(.init(sequence: 1, outcome: .completed), for: "turn")
        #expect(await turn.value == .finished)
    }

    @Test func `a Timeline that is missing after a lost run is not a refusal`() async throws {
        transport.runFailures = [NetworkCallError(reasonCode: "providerOffline"), NetworkCallError(reasonCode: "timelineUnavailable")]
        let turn = follow()
        try await eventually("the third run") { transport.runCount("turn") == 3 }
        transport.emit(.init(sequence: 1, outcome: .completed), for: "turn")
        #expect(await turn.value == .finished)
    }

    @Test func `a Timeline that is missing at the first run is a refusal`() async {
        let missing = NetworkCallError(reasonCode: "timelineUnavailable")
        transport.runFailures = [missing]
        #expect(await follow().value == .refused(missing))
    }

    @Test func `a Timeline that is missing at the first run is a refusal, also after a failed subscription`() async {
        transport.observeFailures = [NetworkCallError(reasonCode: "notConnected")]
        transport.runFailures = [NetworkCallError(reasonCode: "timelineUnavailable")]
        #expect(await follow().value == .refused(NetworkCallError(reasonCode: "timelineUnavailable")))
        #expect(transport.runCount("turn") == 1)
    }

    @Test(arguments: [("insertionUnknown", NetworkTurnOutcome.insertionUnknown), ("turnCancelled", .cancelled)])
    func `the Node tells the end of a Turn that a restart cut off`(code: String, outcome: NetworkTurnOutcome) async {
        transport.runFailures = [NetworkCallError(reasonCode: code)]
        #expect(await follow().value == .finished)
        #expect(last.state.outcome == outcome)
    }

    @Test func `an unavailable replay is a loss, because the Turn ran`() async {
        let error = NetworkCallError(reasonCode: "replayUnavailable")
        transport.runFailures = [error]
        #expect(await follow().value == .observationLost(error))
    }

    @Test func `continues after a gap that replay cannot fill`() async throws {
        let turn = follow(prompt: nil)
        try await transport.wait(for: .replay("turn", after: 0))
        transport.emit(.init(sequence: 1500, text: .append("late")), for: "turn", isStored: false)
        transport.emit(.init(sequence: 1501, outcome: .completed), for: "turn", isStored: false)
        #expect(await turn.value == .finished)
        #expect(last.state.text == "late")
    }

    @Test func `finds the end in replay after a run timeout`() async throws {
        transport.runFailures = [NetworkCallError(reasonCode: "callTimedOut")]
        transport.emit(.init(sequence: 1, text: .append("done")), for: "turn", loseLive: true)
        transport.emit(.init(sequence: 2, outcome: .completed), for: "turn", loseLive: true)
        #expect(await follow().value == .finished)
        #expect(last.state.text == "done")
    }

    @Test func `gives up after the allowed attempts without progress`() async {
        let offline = NetworkCallError(reasonCode: "providerOffline")
        transport.runFailures = [offline, offline, offline]
        transport.replayFailures = [offline, offline, offline]
        #expect(await follow().value == .observationLost(offline))
        #expect(transport.runCount("turn") == 3)
    }

    @Test func `cancelling the task detaches and does not cancel the Turn`() async throws {
        let turn = follow()
        try await transport.wait(for: .run("turn", prompt: "hi"))
        turn.cancel()
        #expect(await turn.value == .detached)
        #expect(!transport.calls.contains(.cancel("turn")))
    }
}
