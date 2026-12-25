import Foundation

/// Why the runner stopped.
public enum NetworkTurnRunEnd: Sendable, Equatable {
    /// The state holds the Turn's outcome.
    case finished
    /// The Node did not start the Turn. The same address and prompt can be sent again.
    case refused(NetworkCallError)
    /// Yakamoz lost sight of the Turn. It can still be running, so attach again later.
    case observationLost(NetworkCallError)
    /// The surrounding task was cancelled. The Turn keeps running on its Node.
    case detached
}

/// What became of the user's wish to stop a Turn. After it, the message is never sent again.
public enum NetworkTurnStop: Sendable, Equatable {
    case notRequested
    /// The Node did not accept it yet.
    case pending
    case accepted
}

/// Follows one Turn until its terminal update: subscribes, runs, fills gaps from replay,
/// and attaches again after a loss.
public struct NetworkTurnRunner: Sendable {
    public struct Policy: Sendable {
        /// Replay when nothing arrived for this long.
        public var silence: Duration
        /// How often to attach again without any progress.
        public var maximumAttempts: Int
        public var retryDelay: Duration

        public init(silence: Duration = .seconds(15), maximumAttempts: Int = 5, retryDelay: Duration = .seconds(2)) {
            self.silence = silence
            self.maximumAttempts = maximumAttempts
            self.retryDelay = retryDelay
        }
    }

    private enum Signal: Sendable {
        case update(NetworkTurnUpdate)
        case observationEnded(NetworkCallError?)
        case runEnded(NetworkCallError?)
        case silence
    }

    private let transport: any NetworkTurnTransport
    private let policy: Policy

    public init(transport: any NetworkTurnTransport, policy: Policy = Policy()) {
        self.transport = transport
        self.policy = policy
    }

    /// - Parameters:
    ///   - prompt: The message to send, or `nil` to observe a Turn that already runs.
    ///   - state: What is already known. Pass the last state to continue after a loss.
    ///   - mayHaveStarted: `true` after ``NetworkTurnRunEnd/observationLost(_:)``.
    ///   - stop: Whether the user stopped the Turn. Then the message is not sent, also not again.
    ///   - onReplay: Called after a complete replay, and after `onChange`, with the time at
    ///     which the replay started. The state then holds all that the Node knew at that time.
    ///   - onChange: Called after every change of the state.
    public func follow(
        _ address: NetworkTurnAddress,
        prompt: String?,
        from state: NetworkTurnState = NetworkTurnState(),
        mayHaveStarted: Bool = false,
        stop: @escaping @Sendable () async -> NetworkTurnStop = { .notRequested },
        onReplay: @escaping @Sendable (ContinuousClock.Instant) async -> Void = { _ in },
        onChange: @escaping @Sendable (NetworkTurnState) async -> Void
    ) async -> NetworkTurnRunEnd {
        var state = state
        var mayHaveStarted = mayHaveStarted
        var failures = 0
        while true {
            let cursorBefore = state.cursor
            do {
                return try await attach(
                    address, prompt: prompt, mayHaveStarted: &mayHaveStarted,
                    state: &state, stop: stop, onReplay: onReplay, onChange: onChange
                )
            } catch {
                if Task.isCancelled { return .detached }
                failures = state.cursor > cursorBefore ? 1 : failures + 1
                guard failures < policy.maximumAttempts else { return .observationLost(Self.callError(error)) }
                do { try await Task.sleep(for: policy.retryDelay) } catch { return .detached }
            }
        }
    }

    /// Throws when it is useful to attach again.
    ///
    /// - Parameter mayHaveStarted: An earlier call can have started the Turn. Becomes `true`
    ///   when this one makes the call, and not when it fails before.
    private func attach(
        _ address: NetworkTurnAddress,
        prompt: String?,
        mayHaveStarted: inout Bool,
        state: inout NetworkTurnState,
        stop: @Sendable () async -> NetworkTurnStop,
        onReplay: @Sendable (ContinuousClock.Instant) async -> Void,
        onChange: @Sendable (NetworkTurnState) async -> Void
    ) async throws -> NetworkTurnRunEnd {
        // Subscribe first, so that no update is lost between replay and live.
        let updates = try await transport.turnUpdates(address)
        let isStopped = await stop() != .notRequested
        if isStopped, prompt != nil, !mayHaveStarted { return .refused(Self.stoppedBeforeStart) }
        let (signals, inbox) = AsyncStream<Signal>.makeStream(bufferingPolicy: .unbounded)
        let transport = transport
        let silence = policy.silence

        let live = Task {
            do {
                for try await update in updates { inbox.yield(.update(update)) }
                inbox.yield(.observationEnded(nil))
            } catch {
                inbox.yield(.observationEnded(Self.callError(error)))
            }
        }
        let startRun: @Sendable () -> Task<Void, Never> = {
            Task {
                guard let prompt else { return }
                do {
                    try await transport.runTurn(address, prompt: prompt)
                    inbox.yield(.runEnded(nil))
                } catch {
                    if !Task.isCancelled { inbox.yield(.runEnded(Self.callError(error))) }
                }
            }
        }
        var isRepeatedRun = mayHaveStarted
        var isWaitingForStop = false
        mayHaveStarted = true
        var run = isStopped ? nil : startRun()
        let clock = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: silence)
                inbox.yield(.silence)
            }
        }
        defer {
            live.cancel()
            run?.cancel()
            clock.cancel()
            inbox.finish()
        }

        if prompt == nil || isStopped || state.cursor > 0 {
            let replayStart = try await drainReplay(address, into: &state)
            await onChange(state)
            if state.isFinished { return .finished }
            await onReplay(replayStart)
        }

        for await signal in signals {
            var replayStart: ContinuousClock.Instant?
            switch signal {
            case let .update(update):
                state.receiveLive(update)
                if state.hasGap { replayStart = try await drainReplay(address, into: &state) }
            case .silence:
                replayStart = try await drainReplay(address, into: &state)
                let stop = await stop()
                if state.cursor == 0, prompt != nil, stop != .notRequested {
                    // The Node knows no such Turn. One more silence gives a slow Node time to
                    // admit it. Then it did not get the message, or it accepted the stop and
                    // forgot the Turn, for example in a restart.
                    if isWaitingForStop {
                        return stop == .pending ? .refused(Self.stoppedBeforeStart) : .observationLost(Self.stopNotReported)
                    }
                    isWaitingForStop = true
                } else if state.cursor == 0 {
                    // The network can lose the call, and the Node then never hears of the Turn.
                    // The same call again starts the Turn or attaches to it.
                    run?.cancel()
                    isRepeatedRun = true
                    run = startRun()
                }
            case .observationEnded(nil), .runEnded(nil):
                replayStart = try await drainReplay(address, into: &state)
            case let .observationEnded(error?):
                throw error
            case let .runEnded(error?):
                // A failed Turn also fails `run`, so ask replay before calling it a refusal.
                replayStart = try? await drainReplay(address, into: &state)
                if state.isFinished { break }
                if error.leavesOutcomeUnknown || (isRepeatedRun && error.isTargetMissing) { throw error }
                switch error.reasonCode {
                // A Node that restarted during the Turn answers with these codes, and it has
                // no terminal update.
                case "insertionUnknown": state.end(.insertionUnknown)
                case "turnCancelled": state.end(.cancelled)
                case "replayUnavailable": return .observationLost(error)
                default: return state.cursor == 0 ? .refused(error) : .observationLost(error)
                }
            }
            await onChange(state)
            if state.isFinished { return .finished }
            if let replayStart { await onReplay(replayStart) }
        }
        throw CancellationError()
    }

    /// Returns the time at which the replay started.
    private func drainReplay(_ address: NetworkTurnAddress, into state: inout NetworkTurnState) async throws -> ContinuousClock.Instant {
        let start = ContinuousClock.now
        var cursor: Int? = state.cursor
        while let after = cursor {
            let page = try await transport.replayTurn(address, after: after)
            state.receiveReplay(page.updates)
            cursor = page.nextCursor
        }
        state.skipGap()
        return start
    }

    private static let stoppedBeforeStart = NetworkCallError(
        reasonCode: "stoppedBeforeStart", isRetryable: true, detail: "You stopped this message before the Node started it."
    )

    private static let stopNotReported = NetworkCallError(
        reasonCode: "stopNotReported", isRetryable: true, detail: "The Node accepted the stop, but it did not report the end of the Turn."
    )

    private static func callError(_ error: any Error) -> NetworkCallError {
        error as? NetworkCallError ?? NetworkCallError(reasonCode: "transportFailure", isRetryable: true, detail: error.localizedDescription)
    }
}
