import Foundation
import Testing
@testable import YakamozNetwork

@Suite("Network Timeline model", .timeLimit(.minutes(1)))
@MainActor
struct NetworkTimelineModelTests {
    private let transport = ScriptedTurnTransport()
    private let model: NetworkTimelineModel

    init() {
        var ids = ["one", "two", "three"].makeIterator()
        model = NetworkTimelineModel(
            timelineID: UUID(), transport: transport,
            policy: .init(silence: .seconds(60), maximumAttempts: 2, retryDelay: .milliseconds(5)),
            makeTurnID: { ids.next() ?? "extra" }
        )
    }

    private func entry(_ id: String, _ content: NetworkHistoryEntry.Content, running: Bool = false) -> NetworkHistoryEntry {
        NetworkHistoryEntry(clientTurnID: id, content: content, timestamp: .now, turnIsRunning: running)
    }

    @Test func `joins the parts of one Turn across two pages`() async {
        transport.historyResults = [
            .success(.init(entries: [entry("a", .answer("world")), entry("a", .outcome(.completed))], startCursor: "s", endCursor: "e", hasMore: true)),
            .success(.init(entries: [entry("a", .prompt("hi")), entry("a", .answer("hello "))], startCursor: "s0")),
        ]
        await model.loadNewest()
        await model.loadOlder()
        #expect(model.turns.map(\.prompt) == ["hi"])
        #expect(model.turns[0].segments == [.text("hello world")])
        #expect(transport.calls == [.history(.newest), .history(.before("s"))])
    }

    @Test func `sends, ends and does not show the Turn twice`() async throws {
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        #expect(model.turns.map(\.phase) == [.running])
        transport.historyResults = [.success(.init(entries: [entry("one", .prompt("hi")), entry("one", .answer("ok")), entry("one", .outcome(.completed))]))]
        transport.emit(.init(sequence: 1, text: .append("draft ok")), for: "one")
        transport.emit(.init(sequence: 2, tools: [.init(id: "t", title: "Read", status: .completed)]), for: "one")
        transport.emit(.init(sequence: 3, outcome: .completed), for: "one")
        try await eventually("history") { model.history.entries.count == 3 }
        #expect(model.turns.count == 1)
        // The text is the journal's; the tool is known only from live updates.
        #expect(model.turns[0].segments == [.tool("t"), .text("ok")])
        #expect(!model.isBusy)
    }

    @Test func `follows a Turn that history shows as running`() async throws {
        transport.historyResults = [.success(.init(entries: [entry("other", .prompt("from the CLI"), running: true)]))]
        await model.loadNewest()
        try await transport.wait(for: .replay("other", after: 0))
        #expect(transport.runCount("other") == 0)
        transport.emit(.init(sequence: 1, text: .append("hello")), for: "other")
        try await eventually("the live text") { model.turns.first?.segments == [.text("hello")] }
        #expect(model.turns[0].prompt == "from the CLI")
    }

    @Test func `retries a refused Turn with the same ID`() async throws {
        transport.runFailures = [NetworkCallError(reasonCode: "timelineBusy", isRetryable: true)]
        model.send("hi")
        try await eventually("the refusal") { if case .refused = model.turns.first?.phase { true } else { false } }
        model.retry("one")
        try await eventually("the second run") { transport.runCount("one") == 2 }
        #expect(model.turns.count == 1)
        #expect(model.turns[0].phase == .running)
    }

    @Test func `history ends a Turn that the client lost`() async throws {
        let offline = NetworkCallError(reasonCode: "providerOffline")
        transport.runFailures = [offline]
        transport.replayFailures = [offline, offline]
        model.send("hi")
        try await eventually("the loss") { model.turns.first?.phase == .observationLost(offline) && !model.isLoadingHistory }
        transport.historyResults = [.success(.init(entries: [
            entry("one", .prompt("hi")), entry("one", .answer("ok")), entry("one", .outcome(.completed)),
        ]))]
        await model.loadNewest()
        #expect(model.turns.map(\.phase) == [.ended(.completed)])
        #expect(model.turns[0].segments == [.text("ok")])
    }

    @Test func `refuses a prompt that is too long`() {
        #expect(!model.send(String(repeating: "é", count: 701)))
        #expect(model.errorMessage?.contains("1402 bytes") == true)
        #expect(model.turns.isEmpty)
    }

    @Test func `a pending permission does not hold back the end`() async throws {
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        transport.emit(.init(sequence: 1, permissions: [.init(id: "1", toolCallID: "t", title: "Run", status: .pending)]), for: "one")
        try await eventually("the request") { model.turns[0].pendingPermissions.count == 1 }
        let permission = model.turns[0].pendingPermissions[0]
        transport.emit(.init(sequence: 2, outcome: .cancelled), for: "one")
        try await eventually("the end") { !model.isBusy }
        await model.answer(permission, in: "one", approved: true)
        #expect(!transport.calls.contains(.answer("1", approved: true)))
    }

    @Test func `reads the newest history again when the cursor is stale`() async {
        transport.historyResults = [
            .success(.init(entries: [entry("old", .prompt("a"))], startCursor: "s", hasMore: true)),
            .failure(NetworkCallError(reasonCode: "historyCursorInvalid")),
            .success(.init(entries: [entry("new", .prompt("b"))])),
        ]
        await model.loadNewest()
        await model.loadOlder()
        #expect(model.turns.map(\.id) == ["new"])
        #expect(model.errorMessage == nil)
    }

    private func whole(_ id: String) -> [NetworkHistoryEntry] {
        [entry(id, .prompt("ask \(id)")), entry(id, .answer("answer \(id)")), entry(id, .outcome(.completed))]
    }

    /// Sends one message and ends it. `page` is what history then says.
    private func finishTurn(_ id: String, prompt: String = "hi", page: NetworkHistoryPage) async throws {
        model.send(prompt)
        try await transport.wait(for: .run(id, prompt: prompt))
        transport.historyResults = [.success(page)]
        transport.emit(.init(sequence: 1, text: .append("a long answer")), for: id)
        transport.emit(.init(sequence: 2, outcome: .completed), for: id)
        try await eventually("history") { model.history.turns.contains { $0.id == id } && !model.isLoadingHistory }
    }

    @Test func `a page that starts inside a Turn does not cut the live Turn`() async throws {
        // No start cursor, so the model cannot read the rest.
        try await finishTurn("one", page: .init(entries: [entry("one", .answer("answer")), entry("one", .outcome(.completed))], hasMore: true))
        #expect(model.turns.map(\.prompt) == ["hi"])
        #expect(model.turns[0].segments == [.text("a long answer")])
    }

    @Test func `a cut answer does not replace a longer live text that has no end`() async throws {
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        transport.emit(.init(sequence: 1, text: .append("a long ans")), for: "one")
        try await eventually("the live text") { model.turns.first?.segments == [.text("a long ans")] }
        transport.historyResults = [.success(.init(entries: [entry("one", .answer("wer")), entry("one", .outcome(.completed))], hasMore: true))]
        await model.loadNewest()
        #expect(model.turns.map(\.phase) == [.ended(.completed)])
        #expect(model.turns[0].segments == [.text("a long ans")])
    }

    @Test func `a history read that ends after detach follows nothing`() async throws {
        transport.historyResults = [.success(.init(entries: [entry("other", .prompt("from the CLI"), running: true)]))]
        transport.holdsHistory = true
        let reading = Task { await model.loadNewest() }
        try await transport.wait(for: .history(.newest))
        model.detach()
        transport.holdsHistory = false
        await reading.value
        #expect(!model.isBusy)
    }

    @Test func `reads back until the newest Turn has its start`() async {
        transport.historyResults = [
            .success(.init(entries: [entry("b", .answer("3")), entry("b", .outcome(.completed))], startCursor: "s2", hasMore: true)),
            .success(.init(entries: [entry("b", .prompt("part")), entry("b", .answer("2"))], startCursor: "s1", hasMore: true)),
            .success(.init(entries: [entry("a", .outcome(.completed)), entry("b", .prompt("first "))], startCursor: "s0", hasMore: true)),
        ]
        await model.loadNewest()
        #expect(model.turns.last?.prompt == "first part")
        #expect(model.turns.last?.segments == [.text("23")])
        #expect(transport.calls == [.history(.newest), .history(.before("s2")), .history(.before("s1"))])
    }

    @Test func `an older Turn does not move below newer ones after a reload`() async throws {
        try await finishTurn("one", page: .init(entries: whole("one"), endCursor: "e"))
        transport.historyResults = [.success(.init(entries: whole("x") + whole("y"), startCursor: "s", hasMore: true))]
        await model.loadNewest()
        #expect(model.turns.map(\.id) == ["x", "y"])
        transport.historyResults = [.success(.init(entries: whole("one")))]
        await model.loadOlder()
        #expect(model.turns.map(\.id) == ["one", "x", "y"])
    }

    @Test func `reads history one page after the other`() async throws {
        transport.historyResults = [.success(.init(entries: whole("b1") + whole("b2"), startCursor: "s", endCursor: "e", hasMore: true))]
        await model.loadNewest()
        transport.historyResults = [
            .success(.init(entries: whole("a"), startCursor: "s0")),
            .success(.init(entries: whole("c"), endCursor: "e2")),
        ]
        transport.holdsHistory = true
        let reads = [Task { await model.loadOlder() }, Task { await model.loadLater() }, Task { await model.loadOlder() }]
        try await transport.wait(for: .history(.before("s")))
        try await Task.sleep(for: .milliseconds(50))
        #expect(transport.calls.count == 2)
        #expect(model.isLoadingHistory)
        transport.holdsHistory = false
        for read in reads { await read.value }
        #expect(model.turns.map(\.id) == ["a", "b1", "b2", "c"])
        #expect(transport.calls == [.history(.newest), .history(.before("s")), .history(.after("e"))])
        #expect(!model.isLoadingHistory)
    }

    @Test func `follows a Turn that another client started meanwhile`() async throws {
        try await finishTurn("one", page: .init(entries: whole("one") + [entry("other", .prompt("next"), running: true)], endCursor: "e"))
        try await transport.wait(for: .replay("other", after: 0))
        #expect(model.isBusy)
    }

    @Test func `checking a lost Turn reads history without submitting the prompt again`() async throws {
        let offline = NetworkCallError(reasonCode: "providerOffline")
        transport.runFailures = [offline]
        transport.replayFailures = [offline, offline]
        model.send("hi")
        try await eventually("the loss") { !model.isBusy }
        try await eventually("finished checking history") { !model.isLoadingHistory }
        let count = transport.runCount("one")
        model.draft = "work on this next"
        transport.historyResults = [.success(.init(entries: whole("one")))]
        model.retry("one")
        try await eventually("checked the result") { model.turns.first?.phase == .ended(.completed) }
        #expect(transport.runCount("one") == count)
        #expect(model.draft == "work on this next")
    }

    @Test func returningHolderCanConfirmAnUnacknowledgedTurnWithoutAnotherSend() async throws {
        model.send("first")
        try await transport.wait(for: .run("one", prompt: "first"))
        model.suspendPermissions(recheck: {})
        model.draft = "keep this draft"
        #expect(!model.isBusy)
        transport.historyResults = [.success(.init(entries: [entry("one", .prompt("first"), running: true)]))]
        await model.refresh()
        try await transport.wait(for: .replay("one", after: 0))
        #expect(transport.runCount("one") == 1)
        #expect(model.draft == "keep this draft")
        model.detach()
    }

    @Test func returningHistoryDoesNotAuthorizeSendingBeforeThePendingTurnIsChecked() async throws {
        let running = entry("other", .prompt("pending"), running: true)
        transport.historyResults = [.success(.init(entries: [running], endCursor: "e"))]
        await model.loadNewest()
        try await transport.wait(for: .replay("other", after: 0))
        model.suspendPermissions(recheck: {})
        model.draft = "next"
        transport.historyResults = [.success(.init(entries: []))]
        #expect(await model.refresh())
        #expect(model.waitingForTurnStatus)
        #expect(!model.sendDraft())
        #expect(model.draft == "next")
        #expect(model.sendCount == 0)
        transport.historyResults = [.success(.init(entries: [entry("other", .outcome(.completed))]))]
        #expect(await model.refresh())
        #expect(!model.waitingForTurnStatus)
        #expect(model.draft == "next")
        #expect(model.sendCount == 0)
    }

    @Test func staleCursorAndFailedReloadPreserveTheVisibleHistory() async {
        transport.historyResults = [.success(.init(entries: whole("first"), endCursor: "old"))]
        await model.loadNewest()
        let previous = model.history
        transport.historyResults = [.failure(.init(reasonCode: "historyCursorInvalid")), .failure(.init(reasonCode: "providerOffline"))]
        #expect(await model.refresh() == false)
        #expect(model.history == previous)
        #expect(model.errorMessage != nil)
    }

    @Test func resendOnlyPreparesAnEmptyDraftAfterAConfirmedInterruption() async {
        transport.historyResults = [.success(.init(entries: [entry("a", .prompt("my message")), entry("a", .outcome(.cancelled))]))]
        await model.loadNewest()
        model.draft = "my next message"
        #expect(!model.prepareResend("a"))
        #expect(model.draft == "my next message")
        model.draft = ""
        #expect(!model.prepareResend("unknown"))
        #expect(model.prepareResend("a"))
        #expect(model.draft == "my message")
        #expect(model.resendWarning != nil)
        #expect(model.sendCount == 0)
        #expect(transport.runCount("a") == 0)
        model.draft = ""
        #expect(model.resendWarning == nil)
    }

    @Test func `an ended Turn offers no permission`() async throws {
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        transport.emit(.init(sequence: 1, permissions: [.init(id: "1", toolCallID: "t", title: "Run", status: .pending)]), for: "one")
        try await eventually("the request") { model.turns[0].pendingPermissions.count == 1 }
        transport.historyResults = [.success(.init(entries: [entry("one", .prompt("hi")), entry("one", .outcome(.insertionUnknown))]))]
        await model.loadNewest()
        #expect(model.turns[0].phase == .ended(.insertionUnknown))
        #expect(model.turns[0].pendingPermissions.isEmpty)
    }

    @Test func `history ends a followed Turn that has no terminal update`() async throws {
        let model = NetworkTimelineModel(
            timelineID: UUID(), transport: transport,
            policy: .init(silence: .milliseconds(20), maximumAttempts: 2, retryDelay: .milliseconds(5))
        )
        transport.historyResults = [.success(.init(entries: [entry("other", .prompt("a"), running: true)], endCursor: "e"))]
        await model.loadNewest()
        transport.historyResults = [.success(.init(entries: [entry("other", .outcome(.insertionUnknown))]))]
        try await eventually("the end") { !model.isBusy }
        #expect(model.turns.map(\.phase) == [.ended(.insertionUnknown)])
    }

    @Test func `tells an empty history from one that did not load`() async {
        transport.historyResults = [.failure(NetworkCallError(reasonCode: "callTimedOut"))]
        await model.loadNewest()
        #expect(!model.hasLoadedHistory)
        #expect(model.errorMessage != nil)
        await model.loadNewest()
        #expect(model.hasLoadedHistory)
        #expect(model.errorMessage == nil)
    }

    @Test func `stops only once and only when the terminal update arrives`() async throws {
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        await model.cancel("one")
        await model.cancel("one")
        #expect(transport.calls.count { $0 == .cancel("one") } == 1)
        #expect(model.turns[0].phase == .running)
        #expect(model.turns[0].isStopping)
        transport.emit(.init(sequence: 1, outcome: .cancelled), for: "one")
        try await eventually("the end") { model.turns[0].phase == .ended(.cancelled) }
        #expect(!model.turns[0].isStopping)
    }

    @Test(arguments: [Result<Bool, NetworkCallError>.success(false), .failure(.init(reasonCode: "callTimedOut"))])
    func `a cancellation without effect can be repeated`(result: Result<Bool, NetworkCallError>) async throws {
        transport.cancelResult = result
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        await model.cancel("one")
        #expect(!model.turns[0].isStopping)
        #expect(model.errorMessage != nil)
        transport.cancelResult = .success(true)
        await model.cancel("one")
        #expect(model.turns[0].isStopping)
        #expect(model.errorMessage == nil)
    }

    @Test func `a permission is answered once, and again only after a failure`() async throws {
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        transport.emit(.init(sequence: 1, permissions: [.init(id: "1", toolCallID: "t", title: "Run", status: .pending)]), for: "one")
        try await eventually("the request") { model.turns[0].pendingPermissions.count == 1 }
        let permission = model.turns[0].pendingPermissions[0]
        transport.answerResult = .failure(.init(reasonCode: "callTimedOut"))
        await model.answer(permission, in: "one", approved: true)
        #expect(model.errorMessage != nil)
        transport.answerResult = .success(())
        await model.answer(permission, in: "one", approved: true)
        #expect(model.errorMessage == nil)
        // The Node did not update the request yet.
        await model.answer(permission, in: "one", approved: false)
        #expect(transport.calls.count { $0 == .answer("1", approved: true) } == 2)
        #expect(!transport.calls.contains(.answer("1", approved: false)))
    }

    @Test func `the time of a Turn from another client counts from its first entry`() async throws {
        let start = Date(timeIntervalSince1970: 1000)
        let later = Date(timeIntervalSince1970: 2000)
        transport.historyResults = [
            .success(.init(
                entries: [.init(clientTurnID: "b", content: .prompt("part two"), timestamp: later, turnIsRunning: true)],
                startCursor: "s", hasMore: true
            )),
            .success(.init(entries: [.init(clientTurnID: "b", content: .prompt("part one, "), timestamp: start, turnIsRunning: true)])),
        ]
        await model.loadNewest()
        #expect(model.turns.map(\.startedAt) == [start])
    }

    // MARK: - Reconnect

    /// Sends a message and waits until its Turn asks for a permission.
    private func requestPermission(in model: NetworkTimelineModel) async throws -> (turnID: String, permission: NetworkTurnPermission) {
        model.send("hi")
        let turnID = try #require(model.turns.last?.id)
        try await transport.wait(for: .run(turnID, prompt: "hi"))
        transport.emit(.init(sequence: 1, permissions: [.init(id: "1", toolCallID: "t", title: "Run", status: .pending)]), for: turnID)
        try await eventually("the request") { model.turns.last?.pendingPermissions.count == 1 }
        return try (turnID, #require(model.turns.last?.pendingPermissions.first))
    }

    private var answerCount: Int { transport.calls.count { $0 == .answer("1", approved: true) } }

    @Test(arguments: [
        (NetworkTurnPermission.Status.selected, "Approved: Run"),
        (.denied, "Denied: Run"),
        (.unavailable, "Ended without a decision: Run"),
        (.connectionLost, "Connection lost before a decision: Run"),
    ])
    func `the final state from the Node replaces even a late answer`(
        status: NetworkTurnPermission.Status, line: String
    ) async throws {
        let (id, request) = try await requestPermission(in: model)
        await model.answer(request, in: id, approved: true)
        #expect(model.isAnswerSent(request, in: id))
        var result = request
        result.status = status
        transport.emit(.init(sequence: 2, permissions: [result]), for: id)
        try await eventually("the decision") { model.turns[0].pendingPermissions.isEmpty }
        #expect(!model.isAnswerSent(request, in: id))
        #expect(model.turns[0].permissions.compactMap(\.decision) == [line])
        transport.emit(.init(sequence: 3, outcome: .completed), for: id)
        try await eventually("the end") { !model.isBusy }
        #expect(model.turns[0].permissions == [result])
    }

    @Test(arguments: [true, false])
    func `a transport return cannot hide a decision received during the call`(succeeds: Bool) async throws {
        let (id, request) = try await requestPermission(in: model)
        transport.holdsAnswer = true
        if !succeeds { transport.answerResult = .failure(.init(reasonCode: "callTimedOut")) }
        let answer = Task { await model.answer(request, in: id, approved: true) }
        try await transport.wait(for: .answer(request.id, approved: true))
        var result = request
        result.status = .unavailable
        transport.emit(.init(sequence: 2, permissions: [result]), for: id)
        try await eventually("the decision") { model.turns[0].permissions == [result] }
        transport.holdsAnswer = false
        await answer.value
        #expect(model.errorMessage == nil)
        #expect(!model.isAnswerSent(request, in: id))
        model.detach()
    }

    @Test func `losing a Turn withdraws its pending request until a new replay confirms it`() async throws {
        let (id, request) = try await requestPermission(in: model)
        transport.observeFailures = [.init(reasonCode: "providerOffline")]
        transport.loseObservation(of: id)
        try await eventually("the loss") { !model.isBusy }
        #expect(model.turns[0].pendingPermissions.isEmpty)
        await model.answer(request, in: id, approved: true)
        #expect(answerCount == 0)
        transport.holdsReplay = true
        model.retry(id)
        try await transport.wait(for: .replay(id, after: 1))
        #expect(model.turns[0].pendingPermissions.isEmpty)
        transport.holdsReplay = false
        try await eventually("the renewed request") { model.turns[0].pendingPermissions == [request] }
        model.detach()
    }

    @Test func `a permission that is still pending after a new attach can be answered again`() async throws {
        let (turnID, permission) = try await requestPermission(in: model)
        #expect(!model.isAnswerSent(permission, in: turnID))
        await model.answer(permission, in: turnID, approved: true)
        await model.answer(permission, in: turnID, approved: true)
        #expect(answerCount == 1)
        #expect(model.isAnswerSent(permission, in: turnID))

        transport.loseObservation(of: turnID)
        try await eventually("the active buttons") { !model.isAnswerSent(permission, in: turnID) }
        await model.answer(permission, in: turnID, approved: true)
        #expect(answerCount == 2)
        #expect(model.isAnswerSent(permission, in: turnID))
    }

    @Test func `a permission that is still pending after a complete replay can be answered again`() async throws {
        let model = NetworkTimelineModel(
            timelineID: UUID(), transport: transport,
            policy: .init(silence: .milliseconds(100), maximumAttempts: 2, retryDelay: .milliseconds(5))
        )
        let (turnID, permission) = try await requestPermission(in: model)
        await model.answer(permission, in: turnID, approved: true)
        try await eventually("the active buttons") { !model.isAnswerSent(permission, in: turnID) }
        await model.answer(permission, in: turnID, approved: true)
        #expect(answerCount == 2)
        model.detach()
    }

    @Test func `replay cannot reopen a request while the answer is still being sent`() async throws {
        let (id, request) = try await requestPermission(in: model)
        transport.holdsAnswer = true
        let first = Task { await model.answer(request, in: id, approved: true) }
        try await transport.wait(for: .answer(request.id, approved: true))
        // A live update from the new subscription can reach the model only after
        // its initial replay and the callback that reopens unanswered requests.
        transport.loseObservation(of: id)
        try await transport.wait(for: .replay(id, after: 1))
        transport.emit(.init(sequence: 2, text: .append("live")), for: id, isStored: false)
        try await eventually("resumed delivery") { model.turns[0].segments == [.text("live")] }
        #expect(model.isSendingAnswer(request, in: id))
        #expect(!model.isAnswerSent(request, in: id))
        let otherWindow = Task { await model.answer(request, in: id, approved: false) }
        transport.holdsAnswer = false
        await otherWindow.value
        await first.value
        #expect(!transport.calls.contains(.answer(request.id, approved: false)))
        #expect(!model.isSendingAnswer(request, in: id))
        #expect(model.isAnswerSent(request, in: id))
        model.detach()
    }

    @Test func `a replay that started before the answer does not offer the permission again`() async throws {
        let (turnID, permission) = try await requestPermission(in: model)
        transport.holdsReplay = true
        transport.loseObservation(of: turnID)
        try await transport.wait(for: .replay(turnID, after: 1))
        await model.answer(permission, in: turnID, approved: true)
        transport.emit(.init(sequence: 2, text: .append("x")), for: turnID, loseLive: true)
        transport.holdsReplay = false
        try await eventually("the replay") { model.turns[0].segments == [.text("x")] }
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.isAnswerSent(permission, in: turnID))
    }

    /// Loads two pages: `a` is the older one.
    private func loadTwoPages() async {
        transport.historyResults = [
            .success(.init(entries: whole("b"), startCursor: "s", endCursor: "e", hasMore: true)),
            .success(.init(entries: whole("a"), startCursor: "s0")),
        ]
        await model.loadNewest()
        await model.loadOlder()
    }

    @Test func `a refresh keeps older pages and adds what happened in between`() async {
        await model.refresh()
        #expect(transport.calls == [.history(.newest)])
        await loadTwoPages()
        transport.historyResults = [
            .success(.init(entries: whole("c"), startCursor: "s1", endCursor: "e1", hasMore: true)),
            .success(.init(entries: whole("d"), startCursor: "s2", endCursor: "e2")),
        ]
        await model.refresh()
        #expect(model.turns.map(\.id) == ["a", "b", "c", "d"])
        // A second window on the same Timeline.
        await model.refresh()
        #expect(model.turns.map(\.id) == ["a", "b", "c", "d"])
        #expect(transport.calls.suffix(3) == [.history(.after("e")), .history(.after("e1")), .history(.after("e2"))])
    }

    @Test func `a refresh with a stale cursor reads the newest page`() async {
        await loadTwoPages()
        transport.historyResults = [
            .failure(NetworkCallError(reasonCode: "historyCursorInvalid")),
            .success(.init(entries: whole("z"))),
        ]
        await model.refresh()
        #expect(model.turns.map(\.id) == ["z"])
        #expect(transport.calls.suffix(2) == [.history(.after("e")), .history(.newest)])
        #expect(model.errorMessage == nil)
    }

    @Test func `a refresh follows a lost Turn again and keeps older pages`() async throws {
        transport.historyResults = [
            .success(.init(entries: whole("b") + [entry("other", .prompt("next"), running: true)], startCursor: "s", endCursor: "e", hasMore: true)),
            .success(.init(entries: whole("a"))),
        ]
        await model.loadNewest()
        await model.loadOlder()
        try await transport.wait(for: .replay("other", after: 0))
        let offline = NetworkCallError(reasonCode: "providerOffline")
        transport.observeFailures = [offline, offline]
        transport.loseObservation(of: "other")
        try await eventually("the loss") { model.turns.last?.phase == .observationLost(offline) && !model.isLoadingHistory }
        // Without a refresh, nothing attaches again.
        #expect(!model.isBusy)

        await model.refresh()
        #expect(model.isBusy)
        #expect(model.turns.map(\.id) == ["a", "b", "other"])
        transport.emit(.init(sequence: 1, text: .append("hello")), for: "other")
        try await eventually("the live text") { model.turns.last?.segments == [.text("hello")] }
    }

    @Test func `a refresh that fails keeps the history`() async {
        await loadTwoPages()
        transport.historyResults = [.failure(NetworkCallError(reasonCode: "callTimedOut"))]
        await model.refresh()
        #expect(model.turns.map(\.id) == ["a", "b"])
        #expect(model.errorMessage != nil)
    }

    // MARK: - Stop before the Node admitted the Turn

    private func model(silence: Duration = .seconds(60), retryDelay: Duration) -> NetworkTimelineModel {
        NetworkTimelineModel(
            timelineID: UUID(), transport: transport,
            policy: .init(silence: silence, maximumAttempts: 5, retryDelay: retryDelay), makeTurnID: { "one" }
        )
    }

    private func isRefused(_ turn: NetworkTranscriptTurn?) -> Bool {
        if case .refused = turn?.phase { true } else { false }
    }

    @Test func `a stop that came too early takes effect when the Node admits the Turn`() async throws {
        transport.cancelResult = .success(false)
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        await model.cancel("one")
        #expect(model.errorMessage?.contains("already ended") == false)
        #expect(model.turns[0].activity == "Waiting to stop…")
        transport.cancelResult = .success(true)
        try await eventually("the accepted stop") { model.turns[0].isStopping }
        #expect(model.errorMessage == nil)
        let count = transport.calls.count { $0 == .cancel("one") }
        try await Task.sleep(for: .milliseconds(50))
        #expect(transport.calls.count { $0 == .cancel("one") } == count)
        transport.emit(.init(sequence: 1, outcome: .cancelled), for: "one")
        try await eventually("the end") { model.turns[0].phase == .ended(.cancelled) }
    }

    @Test func `a stopped message that the Node never got is not sent again`() async throws {
        let model = model(silence: .milliseconds(200), retryDelay: .milliseconds(20))
        transport.cancelResult = .success(false)
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        await model.cancel("one")
        try await eventually("the end of the wait") { !model.isBusy }
        #expect(transport.runCount("one") == 1)
        #expect(model.turns[0].notice?.action == .checkAgain)
        #expect(model.errorMessage == nil)
        model.retry("one")
        try await eventually("read-only check") { transport.calls.contains(.history(.newest)) }
        #expect(transport.runCount("one") == 1)
        model.detach()
    }

    @Test func `a message that was stopped before it was sent is never sent`() async throws {
        let model = model(retryDelay: .milliseconds(200))
        transport.cancelResult = .failure(.init(reasonCode: "notConnected"))
        transport.observeFailures = [NetworkCallError(reasonCode: "notConnected")]
        model.send("hi")
        try await transport.wait(for: .observe("one"))
        await model.cancel("one")
        try await eventually("the end or the run") { !model.isBusy || transport.runCount("one") > 0 }
        #expect(transport.runCount("one") == 0)
        #expect(isRefused(model.turns[0]))
        model.detach()
    }

    @Test func `a lost start is not repeated after a stop, but its Turn is still found and stopped`() async throws {
        let model = model(retryDelay: .milliseconds(100))
        transport.cancelResult = .success(false)
        transport.runFailures = [NetworkCallError(reasonCode: "callTimedOut")]
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        await model.cancel("one")
        try await eventually("the second attach") { transport.calls.count { $0 == .observe("one") } == 2 }
        transport.cancelResult = .success(true)
        try await eventually("the accepted stop") { model.turns[0].isStopping }
        #expect(transport.runCount("one") == 1)
        transport.emit(.init(sequence: 1, outcome: .cancelled), for: "one")
        try await eventually("the end") { model.turns[0].phase == .ended(.cancelled) }
    }

    @Test func `a lost start is not repeated after the Node accepted a stop`() async throws {
        let model = model(silence: .milliseconds(60), retryDelay: .milliseconds(20))
        transport.runFailures = [NetworkCallError(reasonCode: "callTimedOut")]
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        await model.cancel("one")
        #expect(model.turns[0].isStopping)
        // The Node says nothing more, for example because it restarted.
        try await eventually("the end of the wait") { !model.isBusy }
        #expect(transport.runCount("one") == 1)
        guard case .observationLost = model.turns[0].phase else {
            Issue.record("\(model.turns[0].phase)")
            return
        }
        // To look for it again is not to send it again.
        model.retry("one")
        try await eventually("the end of the second wait") { !model.isBusy }
        #expect(transport.runCount("one") == 1)
        model.detach()
    }

    @Test func `a Turn that the Node admits long after a stop is stopped too`() async throws {
        let model = model(silence: .milliseconds(100), retryDelay: .milliseconds(20))
        transport.cancelResult = .success(false)
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        await model.cancel("one")
        try await eventually("the end of the wait") { !model.isBusy }
        #expect(model.turns[0].notice?.action == .checkAgain)
        // No refresh from outside: the Timeline stays open and its Node stays available.
        transport.historyResults = [.success(.init(entries: [entry("one", .prompt("hi")), entry("one", .outcome(.cancelled))], endCursor: "e"))]
        transport.cancelResult = .success(true)
        try await eventually("the stop of the late Turn") { model.turns[0].phase == .ended(.cancelled) }
        #expect(transport.runCount("one") == 1)
        let cancels = transport.calls.count { $0 == .cancel("one") }
        try await Task.sleep(for: .milliseconds(80))
        #expect(transport.calls.count { $0 == .cancel("one") } == cancels)
        model.detach()
    }

    @Test func `the answer to an old stop says nothing about a new try`() async throws {
        transport.runFailures = [NetworkCallError(reasonCode: "timelineBusy", isRetryable: true)]
        transport.holdsReplay = true
        transport.holdsCancel = true
        transport.cancelResult = .success(false)
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        let stop = Task { await model.cancel("one") }
        try await transport.wait(for: .cancel("one"))
        transport.holdsReplay = false
        try await eventually("the refusal") { isRefused(model.turns[0]) }
        model.retry("one")
        try await eventually("the second run") { transport.runCount("one") == 2 }
        transport.holdsCancel = false
        await stop.value
        #expect(model.errorMessage == nil)
        #expect(model.turns[0].activity == "Working…")
        model.detach()
    }

    @Test func `a stopped Turn that history shows as running later is stopped then`() async throws {
        let model = model(silence: .milliseconds(100), retryDelay: .milliseconds(20))
        transport.cancelResult = .success(false)
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        await model.cancel("one")
        try await eventually("the end of the wait") { !model.isBusy }
        transport.cancelResult = .success(true)
        transport.historyResults = [.success(.init(entries: [entry("one", .prompt("hi"), running: true)], endCursor: "e"))]
        await model.refresh()
        try await eventually("the accepted stop") { model.turns[0].isStopping }
        #expect(transport.runCount("one") == 1)
        model.detach()
    }

    @Test func `says that the Turn already ended only when it did`() async throws {
        transport.cancelResult = .success(false)
        transport.holdsCancel = true
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        let stop = Task { await model.cancel("one") }
        try await transport.wait(for: .cancel("one"))
        transport.emit(.init(sequence: 1, outcome: .completed), for: "one")
        try await eventually("the end") { !model.isBusy }
        transport.holdsCancel = false
        await stop.value
        #expect(model.errorMessage == "The Turn had already ended.")
    }

    // MARK: - Incomplete history

    @Test func `a Turn whose end did not load is not running and can be loaded`() async throws {
        transport.historyResults = [.success(.init(entries: whole("a"), endCursor: "e"))]
        await model.loadNewest()
        model.send("hi")
        try await transport.wait(for: .run("one", prompt: "hi"))
        transport.historyResults = [
            .success(.init(entries: [entry("other", .prompt("long")), entry("other", .answer("part "))], endCursor: "e1", hasMore: true)),
            .failure(NetworkCallError(reasonCode: "callTimedOut")),
        ]
        transport.emit(.init(sequence: 1, outcome: .completed), for: "one")
        try await eventually("the failed read") { model.errorMessage != nil && !model.isLoadingHistory }
        #expect(!model.isBusy)
        #expect(model.turns.map(\.id) == ["a", "other", "one"])
        #expect(!model.turns.contains { $0.phase == .running })
        #expect(model.turns[1].notice != nil)

        transport.historyResults = [.success(.init(
            entries: [entry("other", .answer("two")), entry("other", .outcome(.completed))] + whole("one"), endCursor: "e2"
        ))]
        await model.loadLater()
        #expect(transport.calls.last == .history(.after("e1")))
        #expect(model.turns.map(\.phase) == [.ended(.completed), .ended(.completed), .ended(.completed)])
        #expect(model.turns[1].segments == [.text("part two")])
        #expect(model.errorMessage == nil)
    }

    // MARK: - Order of refused Turns

    /// - Parameter skew: How far the clock of the Node is ahead.
    @Test(arguments: [0, 3600, -3600])
    func `a refused Turn stays before the Turns that were sent later`(skew: TimeInterval) async throws {
        func past(_ id: String) -> [NetworkHistoryEntry] {
            whole(id).map { .init(clientTurnID: id, content: $0.content, timestamp: .now + skew) }
        }
        transport.historyResults = [.success(.init(entries: past("first"), endCursor: "e"))]
        await model.loadNewest()
        let other = past("other")
        transport.runFailures = [NetworkCallError(reasonCode: "timelineBusy", isRetryable: true)]
        model.send("A")
        try await eventually("the refusal") { isRefused(model.turns.last) }
        #expect(model.turns.map(\.id) == ["first", "one"])
        try await finishTurn("two", prompt: "B", page: .init(entries: other + past("two"), endCursor: "e1"))
        // Only a clock that is ahead puts the Turn of the other client after the refused one.
        #expect(model.turns.map(\.id) == (skew > 0 ? ["first", "one", "other", "two"] : ["first", "other", "one", "two"]))

        // A Turn that is sent again is the newest one, and the transcript shows it.
        #expect(model.sendCount == 2)
        model.retry("one")
        #expect(model.turns.last?.id == "one")
        #expect(model.sendCount == 3)
    }

    @Test func `a refused Turn keeps its place when an older one is sent again`() async throws {
        let busy = NetworkCallError(reasonCode: "timelineBusy", isRetryable: true)
        transport.historyResults = [.success(.init(entries: whole("first"), endCursor: "e"))]
        await model.loadNewest()
        transport.runFailures = [busy, busy]
        model.send("A")
        try await eventually("the first refusal") { isRefused(model.turns.last) }
        model.send("B")
        try await eventually("the second refusal") { model.turns.count == 3 && isRefused(model.turns.last) }
        model.retry("one")
        #expect(model.turns.map(\.id) == ["first", "two", "one"])
        try await eventually("the second run") { transport.runCount("one") == 2 }
        transport.historyResults = [.success(.init(entries: whole("one"), endCursor: "e1"))]
        transport.emit(.init(sequence: 1, outcome: .completed), for: "one")
        try await eventually("history") { model.history.turns.count == 2 }
        #expect(model.turns.map(\.id) == ["first", "two", "one"])
    }

    // MARK: - Draft

    @Test func `each Timeline keeps its own draft`() {
        let store = NetworkTimelineStore(transport: transport)
        let (first, second) = (UUID(), UUID())
        store.model(for: first).draft = "one"
        store.model(for: second).draft = "two"
        #expect(store.model(for: first).draft == "one")
        #expect(store.model(for: second).draft == "two")
    }

    @Test func `only a sent draft is removed`() {
        let tooLong = String(repeating: "a", count: 1401)
        model.draft = tooLong
        #expect(!model.sendDraft())
        #expect(model.draft == tooLong)
        model.draft = "hi"
        #expect(model.sendDraft())
        #expect(model.draft.isEmpty)
        #expect(model.turns.map(\.prompt) == ["hi"])
    }
}
