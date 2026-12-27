import Foundation
import Observation

/// One Turn in the transcript.
public struct NetworkTranscriptTurn: Sendable, Equatable, Identifiable {
    public enum Phase: Sendable, Equatable {
        case running
        case ended(NetworkTurnOutcome)
        /// It ended, but a history read failed before its end.
        /// ``NetworkTimelineModel/loadLater()`` continues there.
        case endNotLoaded
        /// The Node did not start it. ``NetworkTimelineModel/retry(_:)`` sends it again.
        case refused(NetworkCallError)
        case observationLost(NetworkCallError)
    }

    /// The client Turn ID.
    public let id: String
    public let prompt: String
    public let segments: [NetworkTurnSegment]
    public let tools: [NetworkTurnTool]
    public let plans: [NetworkTurnPlan]
    /// Decisions replace the request in place. Only a running Turn can still ask.
    public let permissions: [NetworkTurnPermission]
    public var pendingPermissions: [NetworkTurnPermission] {
        permissions.filter { $0.status == .pending }
    }
    public let phase: Phase
    public let startedAt: Date
    /// The Node accepted a cancellation, and the Runtime did not stop yet.
    public let isStopping: Bool
    /// The user stopped it, but the Node did not accept that yet. The model asks again.
    public var isStopPending = false
}

/// The transcript and the actions of one open or observed Timeline.
///
/// The model outlives its view: closing or switching the view never stops a Turn.
@MainActor
@Observable
public final class NetworkTimelineModel {
    private struct FollowedTurn {
        let prompt: String
        /// The message, if this client sent it. A prompt from history can be cut, and the
        /// Node refuses the same Turn ID with a different message.
        let sentPrompt: String?
        let startedAt: Date
        /// The last Turn in the transcript when this one started.
        var previousID: String?
        /// Different for each time that the user sends the message.
        let sendID = UUID()
        var isStopping = false
        var isStopPending = false
        var state = NetworkTurnState()
        /// An old request cannot be answered while checking a lost Turn again.
        var waitingForReplay = false
        var needsRunningCheck = false
        var providerID: String?
        var end: NetworkTurnRunEnd?

        var stop: NetworkTurnStop { isStopPending ? .pending : isStopping ? .accepted : .notRequested }
    }

    public let timelineID: UUID
    public private(set) var history = NetworkHistory()
    public private(set) var isLoadingHistory = false
    /// `false` until one read succeeded. Before that, an empty history means nothing.
    public private(set) var hasLoadedHistory = false
    /// The message that the user did not send yet.
    public var draft = "" {
        didSet { if draft.isEmpty { resendWarning = nil } }
    }
    public private(set) var resendWarning: String?
    public private(set) var lastContact: Date?
    private var historyRevision = 0

    /// A partial page cannot tell us the ordinal of the last Turn.
    public var lastSeenTurn: String? {
        let turns = history.turns
        guard let last = turns.last else { return nil }
        if history.hasOlder || turns.first?.answerIsCut == true {
            return "Last seen at Turn \(last.id.prefix(8))."
        }
        return "Last seen at Turn \(turns.count)."
    }

    /// Always recheck the draft when a menu or button fires. Another pane may have edited it.
    @discardableResult
    public func prepareResend(_ id: String) -> Bool {
        guard !isDetached, draft.isEmpty, let turn = turns.first(where: { $0.id == id }),
              turn.phase == .ended(.cancelled), !turn.prompt.isEmpty else { return false }
        draft = turn.prompt
        resendWarning = "The first try may already have changed files."
        return true
    }

    /// Grows each time the user sends a message, so that the transcript can show it.
    public private(set) var sendCount = 0
    public var errorMessage: String? { actionError ?? historyError }
    public var maximumPromptBytes: Int { transport.maximumPromptBytes }
    public func dismissError() {
        if actionError != nil { actionError = nil } else { historyError = nil }
    }

    private var actionError: String?
    private var historyError: String?
    /// Followed Turns by client Turn ID. A Turn stays here after it ends, because history
    /// holds no tools, thoughts, plans or failure reasons.
    private var followed: [String: FollowedTurn] = [:]
    private var followedOrder: [String] = []
    /// Every Turn that history held once. When history lacks one now, that Turn is older than
    /// the loaded part, not newer. (A running Turn is always the newest.)
    private var recorded: Set<String> = []

    private let transport: any NetworkTurnTransport & NetworkHistoryTransport
    private let runner: NetworkTurnRunner
    private let makeTurnID: () -> String
    private var tasks: [String: Task<Void, Never>] = [:]
    /// Repeat a stop that the Node did not accept yet, by client Turn ID.
    private var stopTasks: [String: Task<Void, Never>] = [:]
    private let stopRepeatDelay: Duration
    /// How long to repeat a stop after the runner gave up. A Node that reads a long journal can
    /// still admit the Turn in that time.
    private let lateStopLimit: Duration
    private var lastRead: Task<Void, Never>?
    private var isDetached = false
    private var observationGeneration = 0
    private var recheck: (() -> Void)?
    /// The transport may still be finding the owner of this Timeline when a replay arrives.
    private enum Answer {
        case sending
        case sent(ContinuousClock.Instant)
    }
    private var answered: [String: [String: Answer]] = [:]

    public init(
        timelineID: UUID,
        transport: any NetworkTurnTransport & NetworkHistoryTransport,
        policy: NetworkTurnRunner.Policy = .init(),
        makeTurnID: @escaping () -> String = { UUID().uuidString.lowercased() }
    ) {
        self.timelineID = timelineID
        self.transport = transport
        self.makeTurnID = makeTurnID
        stopRepeatDelay = policy.retryDelay
        lateStopLimit = policy.silence * 8
        runner = NetworkTurnRunner(transport: transport, policy: policy)
    }

    // MARK: - Transcript

    /// History first, then the followed Turns history does not have yet. A Turn that the Node
    /// refused never gets into history, so it goes to the place where it was sent.
    public var turns: [NetworkTranscriptTurn] {
        let past = history.turns
        let known = Set(past.map(\.id))
        let isNew: (String) -> Bool = { [recorded, tasks] in !recorded.contains($0) || tasks[$0] != nil }
        var rows = past.map(merge)
        for id in followedOrder where !known.contains(id) && isNew(id) {
            guard let turn = followed[id] else { continue }
            rows.insert(row(id: id, prompt: turn.prompt, turn: turn), at: position(of: turn, in: rows))
        }
        return rows
    }

    private func position(of turn: FollowedTurn, in rows: [NetworkTranscriptTurn]) -> Int {
        switch turn.end {
        case .refused, .observationLost:
            // The clock of the Node can differ from ours, so the time decides only between the
            // Turns that came after `previousID`.
            let start = rows.firstIndex { $0.id == turn.previousID }.map { $0 + 1 } ?? 0
            return rows[start...].firstIndex { $0.startedAt > turn.startedAt } ?? rows.endIndex
        case .finished, .detached, nil:
            return rows.endIndex
        }
    }

    public var isBusy: Bool { !tasks.isEmpty }

    /// A hold can end before discovery reattaches to a running Turn. Do not
    /// let the absence of an observer make the Timeline look idle.
    public var waitingForTurnStatus: Bool {
        guard let latest = history.turns.last, latest.isRunning else { return false }
        return tasks[latest.id] == nil && followed[latest.id]?.state.isFinished != true
    }

    func followedWhileRunning(_ turnID: String) -> Bool { followed[turnID] != nil }

    func askedAt(_ permission: NetworkTurnPermission, in turnID: String) -> Date? {
        followed[turnID]?.state.permissionArrivals[permission.id]
    }

    private func merge(_ past: NetworkHistoryTurn) -> NetworkTranscriptTurn {
        guard let turn = followed[past.id] else {
            return NetworkTranscriptTurn(
                id: past.id, prompt: past.prompt,
                segments: past.answer.isEmpty ? [] : [.text(past.answer)],
                tools: [], plans: [], permissions: [],
                phase: past.outcome.map { .ended($0) } ?? (past.isRunning ? .running : .endNotLoaded),
                startedAt: past.timestamp, isStopping: false
            )
        }
        let prompt = past.prompt.utf8.count > turn.prompt.utf8.count ? past.prompt : turn.prompt
        return row(id: past.id, prompt: prompt, turn: turn, past: past)
    }

    /// - Parameter past: The same Turn from history.
    private func row(id: String, prompt: String, turn: FollowedTurn, past: NetworkHistoryTurn? = nil) -> NetworkTranscriptTurn {
        let state = turn.state
        // The live text can hold a draft that the Runtime replaced later. History is exact
        // when it holds the end and the start. A page can start inside a Turn, and when the
        // live text has no end either, the longer one shows more.
        var segments = state.segments
        if let past, past.outcome != nil, past.answer != state.text,
           !past.answerIsCut || (!state.isFinished && past.answer.utf8.count > state.text.utf8.count) {
            segments.removeAll { if case .text = $0 { true } else { false } }
            if !past.answer.isEmpty { segments.append(.text(past.answer)) }
        }
        // The live outcome comes first, because only it has the reason of a failure.
        let phase: NetworkTranscriptTurn.Phase = if let outcome = state.outcome ?? past?.outcome {
            .ended(outcome)
        } else {
            switch turn.end {
            case let .refused(error): .refused(error)
            case let .observationLost(error): .observationLost(error)
            case .finished: .endNotLoaded
            case .detached, nil: .running
            }
        }
        let running = phase == .running
        let canAsk = running && !turn.needsRunningCheck && !turn.waitingForReplay && !isDetached
        return NetworkTranscriptTurn(
            id: id, prompt: prompt, segments: segments, tools: state.tools,
            plans: state.plans, permissions: state.permissions.filter { canAsk || $0.status != .pending },
            phase: phase,
            // The page that showed a Turn of another client first can start inside that Turn.
            startedAt: turn.sentPrompt == nil ? past?.timestamp ?? turn.startedAt : turn.startedAt,
            isStopping: turn.isStopping && running, isStopPending: turn.isStopPending && running
        )
    }

    /// The Node can restart while its old advertisement remains in the catalog.
    /// Keep drafts and decisions. A previous pending request needs new evidence.
    func suspendPermissions(recheck: @escaping () -> Void) {
        self.recheck = recheck
        observationGeneration += 1
        for id in followedOrder {
            guard let turn = followed[id], !turn.state.isFinished else { continue }
            guard tasks[id] != nil || !turn.state.pendingPermissions.isEmpty else { continue }
            // With no response yet there is no permission to revalidate. Stop the start
            // attempts too, so reconnect can only observe what the holder actually recorded.
            followed[id]?.needsRunningCheck = turn.sentPrompt == nil || turn.state.cursor > 0
            followed[id]?.waitingForReplay = true
            tasks.removeValue(forKey: id)?.cancel()
            followed[id]?.end = .observationLost(NetworkCallError(reasonCode: "providerOffline", isRetryable: true))
        }
    }

    /// The one-entry read is enough to subscribe and replay. Opening the chat
    /// later loads normal history without replacing this model or its draft.
    func observeRunning(_ entry: NetworkHistoryEntry, providerID: String) {
        let id = entry.clientTurnID
        guard !isDetached, entry.turnIsRunning, case let .prompt(prompt) = entry.content,
              tasks[id] == nil, followed[id]?.state.isFinished != true,
              !history.turns.contains(where: { $0.id == id && $0.outcome != nil }) else { return }
        if followed[id]?.needsRunningCheck == true {
            // The replacement may reuse the Turn ID with an empty replay or
            // lower sequence numbers. No cached permission counts as evidence.
            followed[id]?.state = NetworkTurnState()
            followed[id]?.needsRunningCheck = false
        }
        start(id, prompt: nil, shownPrompt: prompt, startedAt: entry.timestamp, providerID: providerID)
        followed[id]?.waitingForReplay = true
    }

    // MARK: - History

    /// Loads the newest Turns and follows one that is already running.
    public func loadNewest() async {
        await inOrder { await self.readNewest() }
    }

    public func loadOlder() async {
        await inOrder { await self.readBack(toStartOf: self.history.turns.first?.id) }
    }

    /// Reads what happened since the last read and keeps the older pages. It also follows a
    /// running Turn that was lost. Call it when the Timeline appears or comes back.
    @discardableResult
    public func refresh() async -> Bool {
        var confirmed = false
        await inOrder {
            let before = self.historyRevision
            let generation = self.observationGeneration
            await self.readLater(followsLostTurns: true)
            confirmed = generation == self.observationGeneration && self.historyRevision != before && self.historyError == nil
        }
        return confirmed
    }

    /// Reads what followed the last loaded entry, for example after a Turn ended.
    public func loadLater() async {
        await inOrder { await self.readLater() }
    }

    /// Runs one read after the other. Two reads at the same time use the same cursor, and
    /// then a page appears twice or a part is missing.
    private func inOrder(_ read: @escaping @MainActor () async -> Void) async {
        isLoadingHistory = true
        let previous = lastRead
        let task = Task {
            await previous?.value
            await read()
        }
        lastRead = task
        await task.value
        if lastRead == task { isLoadingHistory = false }
    }

    private func readNewest() async {
        guard await read(.newest, { $0.replace(with: $1) }) else { return }
        followRunningTurns()
        await readBack(toStartOf: history.turns.last?.id)
    }

    /// Reads until the Turn has its start. One page can be smaller than one Turn, and only an
    /// older Turn in front of it proves that nothing is missing.
    private func readBack(toStartOf turnID: String?) async {
        while history.hasOlder, let cursor = history.startCursor, history.turns.first?.id == turnID {
            guard await read(.before(cursor), { $0.prepend($1) }) else { return }
        }
    }

    private func followRunningTurns() {
        for turn in history.turns where turn.isRunning && followed[turn.id]?.state.isFinished != true { follow(turn) }
    }

    private func readLater(followsLostTurns: Bool = false) async {
        guard var cursor = history.endCursor else { return await readNewest() }
        while true {
            var next: String?
            let isRead = await read(.after(cursor)) {
                $0.append($1)
                next = $1.hasMore ? $1.endCursor : nil
            }
            if isRead, next == nil, followsLostTurns { return followRunningTurns() }
            guard let next else { break }
            cursor = next
        }
        // Another client can have started a Turn. A Turn that was followed before is not
        // followed again here, because this also runs after a loss, and a lost one would then
        // repeat without an end.
        for turn in history.turns where turn.isRunning && followed[turn.id] == nil { follow(turn) }
    }

    /// Returns `false` when nothing was read.
    private func read(
        _ anchor: NetworkHistoryAnchor,
        _ update: (inout NetworkHistory, NetworkHistoryPage) -> Void
    ) async -> Bool {
        do {
            guard !isDetached else { return false }
            let generation = observationGeneration
            // Discovery confirmed these Turns in history before the read. A
            // missing one belongs on an older page once its live task ends.
            // Turns discovered during the read may be newer than the response.
            let observed = anchor == .newest ? followedOrder.filter { followed[$0]?.providerID != nil } : []
            let page = try await transport.history(timelineID: timelineID, from: anchor)
            guard !isDetached, generation == observationGeneration else { return false }
            update(&history, page)
            recorded.formUnion(observed)
            recorded.formUnion(page.entries.map(\.clientTurnID))
            lastContact = .now
            historyRevision += 1
            hasLoadedHistory = true
            historyError = nil
            return true
        } catch let error as NetworkCallError where error.reasonCode == "historyCursorInvalid" && anchor != .newest {
            // Replace only once the new page arrives. A second disconnect must leave
            // the previous transcript readable, even though its cursor is stale.
            await readNewest()
            return false
        } catch {
            historyError = error.localizedDescription
            return false
        }
    }

    private func follow(_ turn: NetworkHistoryTurn) {
        // A history read can end after `detach()`.
        guard tasks[turn.id] == nil, !isDetached, followed[turn.id]?.needsRunningCheck != true else { return }
        start(turn.id, prompt: nil, shownPrompt: turn.prompt, startedAt: turn.timestamp)
    }

    // MARK: - Turns

    /// Returns `false` and keeps the draft when it is too long.
    @discardableResult
    public func sendDraft() -> Bool {
        guard !waitingForTurnStatus, send(draft) else { return false }
        draft = ""
        return true
    }

    /// Returns `false` when the message is too long.
    @discardableResult
    public func send(_ prompt: String) -> Bool {
        guard !isDetached else { return false }
        let bytes = prompt.utf8.count
        guard bytes <= transport.maximumPromptBytes else {
            actionError = NetworkCallError(
                reasonCode: "promptTooLong",
                detail: "It has \(bytes) bytes and the limit is \(transport.maximumPromptBytes)."
            ).localizedDescription
            return false
        }
        actionError = nil
        sendCount += 1
        start(makeTurnID(), prompt: prompt, shownPrompt: prompt)
        return true
    }

    /// Only an explicit refusal allows another send. Checking a lost Turn is read-only.
    public func retry(_ turnID: String) {
        guard !isDetached, tasks[turnID] == nil, let turn = followed[turnID] else { return }
        if turn.needsRunningCheck {
            recheck?()
            // Check Again is an explicit read, even on an unopened Timeline.
            // An idle Node has no running Turn for discovery to reattach to.
            Task { await self.refresh() }
            return
        }
        switch turn.end {
        case .refused:
            // The Node knows nothing of it, so it starts as a new Turn at the end.
            followed[turnID] = nil
            followedOrder.removeAll { $0 == turnID }
            // It moves to the end, and the Turns that came after it stay where they are.
            for id in followedOrder where followed[id]?.previousID == turnID { followed[id]?.previousID = turn.previousID }
            sendCount += 1
            start(turnID, prompt: turn.prompt, shownPrompt: turn.prompt)
        case .observationLost:
            // Checking is read-only. With no update, even admission is uncertain.
            if turn.state.cursor == 0 { Task { await self.refresh() } }
            else { start(turnID, prompt: nil, shownPrompt: turn.prompt) }
        case .finished, .detached, nil: break
        }
    }

    /// Asks the Node to stop the Turn. The Turn ends when its terminal update arrives.
    ///
    /// The Node also answers `false` when it did not admit the Turn yet, so without an outcome
    /// the stop stays pending: it is sent again, and the message is not.
    public func cancel(_ turnID: String) async {
        guard !isDetached, let sendID = followed[turnID]?.sendID, followed[turnID]?.isStopping == false else { return }
        actionError = nil
        followed[turnID]?.isStopping = true
        followed[turnID]?.isStopPending = true
        var problem = "The Node could not stop the Turn yet."
        var isAccepted = false
        do {
            isAccepted = try await transport.cancelTurn(address(turnID))
        } catch {
            problem = "The Node did not confirm the cancellation. \(error.localizedDescription)"
        }
        // The user can send a refused message again while the call runs, and a repeated stop can
        // be accepted first.
        guard !isDetached, followed[turnID]?.sendID == sendID, followed[turnID]?.isStopPending == true else { return }
        if isAccepted, tasks[turnID] != nil {
            followed[turnID]?.isStopPending = false
            return
        }
        followed[turnID]?.isStopping = false
        if case .ended = turns.first(where: { $0.id == turnID })?.phase {
            followed[turnID]?.isStopPending = false
            actionError = "The Turn had already ended."
        } else if tasks[turnID] != nil {
            actionError = "\(problem) Yakamoz tries again."
        }
        repeatStop(turnID)
    }

    /// Sends a pending stop again until the Node accepts it. After the runner gave up, it goes on
    /// for ``lateStopLimit``.
    private func repeatStop(_ turnID: String) {
        guard !isDetached, stopTasks[turnID] == nil, followed[turnID]?.isStopPending == true else { return }
        stopTasks[turnID] = Task { [weak self, stopRepeatDelay, lateStopLimit] in
            var giveUp: ContinuousClock.Instant?
            repeat {
                try? await Task.sleep(for: stopRepeatDelay)
                if self?.tasks[turnID] != nil {
                    giveUp = nil
                } else if giveUp == nil {
                    giveUp = .now + lateStopLimit
                }
            } while await self?.sendPendingStop(turnID, isLate: giveUp.map { $0 < .now } ?? false) == true
        }
    }

    /// Returns `false` when there is no more pending stop.
    private func sendPendingStop(_ turnID: String, isLate: Bool) async -> Bool {
        guard !Task.isCancelled, !isLate, let turn = followed[turnID], turn.isStopPending, !turn.state.isFinished,
              !history.turns.contains(where: { $0.id == turnID && $0.outcome != nil })
        else {
            stopTasks[turnID] = nil
            return false
        }
        // The user pressed Stop again, and that call is on its way.
        guard !turn.isStopping else { return true }
        let isAccepted = await (try? transport.cancelTurn(address(turnID))) == true
        guard isAccepted, followed[turnID]?.sendID == turn.sendID, followed[turnID]?.isStopPending == true else { return true }
        if tasks[turnID] != nil {
            followed[turnID]?.isStopPending = false
            followed[turnID]?.isStopping = true
            actionError = nil
        } else {
            // The Node admitted the Turn after the runner gave up. History shows how it ended, or
            // that it still runs, and then the model follows it again.
            await refresh()
        }
        return true
    }

    public func answer(_ permission: NetworkTurnPermission, in turnID: String, approved: Bool) async {
        guard let turn = turns.first(where: { $0.id == turnID }),
              turn.pendingPermissions.contains(where: { $0.id == permission.id })
        else { return }
        guard answered[turnID]?[permission.id] == nil else { return }
        answered[turnID, default: [:]][permission.id] = .sending
        actionError = nil
        do {
            try await transport.answerPermission(permission.id, approved: approved, in: address(turnID))
            // A final update may already have removed this entry while the call ran.
            if isSendingAnswer(permission, in: turnID) {
                answered[turnID]?[permission.id] = .sent(.now)
            }
        } catch {
            guard isSendingAnswer(permission, in: turnID) else { return }
            answered[turnID]?[permission.id] = nil
            if turns.first(where: { $0.id == turnID })?.pendingPermissions.contains(permission) == true {
                actionError = error.localizedDescription
            }
        }
    }

    public func isSendingAnswer(_ permission: NetworkTurnPermission, in turnID: String) -> Bool {
        if case .sending = answered[turnID]?[permission.id] { true } else { false }
    }

    /// Whether the transport sent the answer and no later replay showed the request still pending.
    public func isAnswerSent(_ permission: NetworkTurnPermission, in turnID: String) -> Bool {
        if case .sent = answered[turnID]?[permission.id] { true } else { false }
    }

    /// A lost connection can lose an answer without an error. A request that is still pending
    /// in a replay from after the answer can be answered again: the Node ignores a second
    /// answer to a request that is no longer pending.
    private func offerPermissionsAgain(in turnID: String, answeredBefore replayStart: ContinuousClock.Instant) {
        guard !Task.isCancelled else { return }
        followed[turnID]?.waitingForReplay = false
        guard let sent = answered[turnID] else { return }
        answered[turnID] = sent.filter { _, answer in
            switch answer {
            case .sending: true
            case .sent(let time): time >= replayStart
            }
        }
    }

    /// Stops following every Turn, for good. The Turns keep running on their Node.
    public func detach() {
        isDetached = true
        for task in tasks.values { task.cancel() }
        for task in stopTasks.values { task.cancel() }
        tasks = [:]
    }

    private func address(_ turnID: String) -> NetworkTurnAddress {
        NetworkTurnAddress(timelineID: timelineID, clientTurnID: turnID, providerID: followed[turnID]?.providerID)
    }

    private func start(
        _ turnID: String, prompt: String?, shownPrompt: String, startedAt: Date = .now, providerID: String? = nil
    ) {
        if followed[turnID] == nil {
            followed[turnID] = FollowedTurn(
                prompt: shownPrompt, sentPrompt: prompt, startedAt: startedAt, previousID: turns.last?.id
            )
            followedOrder.append(turnID)
        }
        if let providerID { followed[turnID]?.providerID = providerID }
        let mayHaveStarted = if case .observationLost = followed[turnID]?.end { true } else { recorded.contains(turnID) }
        if case .observationLost = followed[turnID]?.end { followed[turnID]?.waitingForReplay = true }
        followed[turnID]?.end = nil
        // An accepted stop had no effect that we know of, so ask again. The message stays unsent.
        if followed[turnID]?.isStopping == true { followed[turnID]?.isStopPending = true }
        followed[turnID]?.isStopping = false
        let state = followed[turnID]?.state ?? NetworkTurnState()
        let address = address(turnID)
        let runner = runner
        tasks[turnID] = Task { [weak self] in
            let end = await runner.follow(
                address, prompt: prompt, from: state, mayHaveStarted: mayHaveStarted,
                stop: { [weak self] in await self?.followed[turnID]?.stop ?? .notRequested },
                onReplay: { [weak self] start in await self?.offerPermissionsAgain(in: turnID, answeredBefore: start) }
            ) { [weak self] state in
                await self?.update(turnID, state)
            }
            guard !Task.isCancelled else { return }
            self?.finish(turnID, end)
            // Discovery never loads a full transcript for an unopened Timeline.
            guard address.providerID == nil || self?.hasLoadedHistory == true else { return }
            switch end {
            case .finished, .observationLost: await self?.loadLater()
            case .refused, .detached: break
            }
        }
        repeatStop(turnID)
    }

    private func update(_ turnID: String, _ state: NetworkTurnState) async {
        guard !Task.isCancelled else { return }
        let isQuiet = followed[turnID]?.state == state && !state.isFinished
        if !isQuiet { lastContact = .now }
        followed[turnID]?.state = state
        if let sent = answered[turnID] {
            answered[turnID] = sent.filter { id, _ in state.pendingPermissions.contains { $0.id == id } }
        }
        guard isQuiet, followed[turnID]?.providerID == nil || hasLoadedHistory else { return }
        // Replay had nothing new. After a restart, the Node has no terminal update for the
        // Turn, and only history knows that it ended.
        await loadLater()
        guard !Task.isCancelled, history.turns.contains(where: { $0.id == turnID && $0.outcome != nil }) else { return }
        tasks[turnID]?.cancel()
        finish(turnID, .finished)
    }

    private func finish(_ turnID: String, _ end: NetworkTurnRunEnd) {
        followed[turnID]?.end = end
        tasks[turnID] = nil
        // The Turn now shows how it ended, so the message of a pending stop is no longer true.
        if followed[turnID]?.isStopPending == true, followed[turnID]?.isStopping == false { actionError = nil }
    }
}
