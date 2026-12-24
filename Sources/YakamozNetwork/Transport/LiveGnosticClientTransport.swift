import Foundation
import GnosticClient
import GnosticProtocol
import Logging
import YakamozCore

/// The production ``GnosticClientTransport``, wrapping `GnosticConsumerSession`.
///
/// **This is the only file in `Sources/` that imports a Gnostic module.** Every
/// upstream type (`GnosticConsumerSession`, `GnosticBrokerSettings`,
/// `NetworkCatalogEntry`, `NetworkCatalogChange`, `NetworkDynamicValue`) is mapped
/// into the module-local value types here, so no Gnostic symbol crosses into
/// `YakamozCore` or the app target.
///
/// `GnosticConsumerSession` owns the Axoloty transport, subscription, and catalog;
/// this adapter forwards its `catalogUpdates()` stream as ``GnosticTransportEvent``
/// values and seeds the current snapshot after subscribing.
@MainActor
public final class LiveGnosticClientTransport: GnosticClientTransport {
    private var continuation: AsyncStream<GnosticTransportEvent>.Continuation?
    private var session: GnosticConsumerSession?
    private var turnClient: GnosticTurnClient?
    private var workspaceClient: GnosticWorkspaceClient?
    private var observers: [UUID: AsyncThrowingStream<NetworkTurnUpdate, any Error>.Continuation] = [:]
    private var forwardTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    /// Counts connect and disconnect calls, so that a slow `connect` can see that a later
    /// call replaced it.
    private var attempt = 0

    public init() {}

    public func events() async -> AsyncStream<GnosticTransportEvent> {
        continuation?.finish()
        // Unbounded: a dropped advertisement would leave the browser wrong until the next one.
        let pair = AsyncStream<GnosticTransportEvent>.makeStream(bufferingPolicy: .unbounded)
        continuation = pair.continuation
        return pair.stream
    }

    public func connect(_ configuration: NetworkBrokerConfiguration) async throws {
        // Take the number before the suspension, or two calls at the same time get the same.
        attempt += 1
        let attempt = attempt
        await endSession()
        guard attempt == self.attempt else { throw Self.replacedError }

        let broker = GnosticBrokerSettings(
            host: configuration.host,
            port: configuration.port,
            namespace: configuration.namespace,
            transport: .mqtt,
            username: configuration.username,
            password: configuration.password
        )

        let session: GnosticConsumerSession
        let turnClient: GnosticTurnClient
        let workspaceClient: GnosticWorkspaceClient
        do {
            session = try GnosticConsumerSession(broker: broker, identityName: configuration.identity)
            try await session.start()
            // The default `promptTimeout` is longer than the longest Turn of a Node. A shorter
            // wait reports a timeout for a Turn that is still running.
            turnClient = try session.turnClient(timeout: .seconds(5))
            workspaceClient = try session.workspaceClient(timeout: .seconds(5))
        } catch {
            throw GnosticTransportError.connectionFailed(String(describing: error))
        }
        guard attempt == self.attempt else {
            await session.stop()
            throw Self.replacedError
        }

        self.session = session
        self.turnClient = turnClient
        self.workspaceClient = workspaceClient

        // Subscribe before reading the objects that advertised earlier, so that none is missed.
        let updates = await session.catalogUpdates()
        let existing = await session.networkObjects(includeIncompatible: true)
        // The later call stopped this session, but its objects are still readable.
        guard attempt == self.attempt else { throw Self.replacedError }
        startForwarding(updates)
        startMonitoring(session)
        for entry in existing {
            if let object = Self.map(entry) {
                continuation?.yield(.discovered(object))
            }
        }
    }

    public func disconnect() async {
        attempt += 1
        await endSession()
    }

    private static let replacedError = GnosticTransportError.connectionFailed("Another connection replaced this one.")

    private func endSession() async {
        forwardTask?.cancel()
        forwardTask = nil
        monitorTask?.cancel()
        monitorTask = nil
        turnClient = nil
        workspaceClient = nil
        // Clear the property before the suspension, so that two callers never stop the same
        // session or lose a new one.
        let previous = session
        session = nil
        continuation?.yield(.catalogReset)
        // A stopped session leaves its Turn streams open and silent.
        for observer in observers.values {
            observer.finish(throwing: NetworkCallError(reasonCode: "observationEnded", isRetryable: true))
        }
        observers = [:]
        await previous?.stop()
    }

    /// A Gnostic session never reconnects, and it reports a loss only as a flag.
    private func startMonitoring(_ session: GnosticConsumerSession) {
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, session.hasLostConnection else { continue }
                self?.continuation?.yield(.connectionLost(reason: "The broker connection closed."))
                return
            }
        }
    }

    public func discover() async throws {
        guard let session else { throw GnosticTransportError.notConnected }
        do {
            try await session.discover()
        } catch {
            throw GnosticTransportError.connectionFailed(String(describing: error))
        }
    }

    public func runTurn(_ request: GnosticTurnRequest) async throws -> AsyncStream<GnosticTurnEvent> {
        guard session != nil, let turnClient else { throw GnosticTransportError.notConnected }
        let providerID = request.timelineKey.providerID
        let pair = AsyncStream<GnosticTurnEvent>.makeStream(bufferingPolicy: .bufferingNewest(256))

        let task = Task {
            do {
                // Subscribe before running so no live update is missed (Gnostic's
                // documented consumer sequence).
                let updates = try await turnClient.updates(
                    for: request.clientTurnID,
                    timelineID: request.timelineID,
                    providerID: providerID
                )
                async let runResult = turnClient.run(
                    message: request.message,
                    timelineID: request.timelineID,
                    clientTurnID: request.clientTurnID,
                    providerID: providerID
                )

                var sawTerminal = false
                for try await update in updates {
                    for event in Self.map(update) {
                        pair.continuation.yield(event)
                        if event.isTerminal { sawTerminal = true }
                    }
                }

                do {
                    _ = try await runResult
                } catch {
                    if !sawTerminal {
                        pair.continuation.yield(.failed(
                            message: Self.message(for: error),
                            retryable: true
                        ))
                        sawTerminal = true
                    }
                }
                if !sawTerminal {
                    // The channel subscription ended without a terminal update
                    // (disconnect, provider eviction, retention compaction). Surface a
                    // recoverable failure instead of letting the UI hang on a stream.
                    pair.continuation.yield(.failed(
                        message: "The connection ended before the turn completed.",
                        retryable: true
                    ))
                }
                pair.continuation.finish()
            } catch {
                pair.continuation.yield(.failed(message: Self.message(for: error), retryable: true))
                pair.continuation.finish()
            }
        }
        pair.continuation.onTermination = { _ in task.cancel() }
        return pair.stream
    }

    public func respondToPermission(
        correlationID: String,
        approved: Bool,
        request: GnosticTurnRequest
    ) async throws {
        guard let turnClient else { throw GnosticTransportError.notConnected }
        let providerID = request.timelineKey.providerID
        let response = TurnPermissionResponse(
            correlationID: correlationID,
            timelineID: request.timelineID,
            clientTurnID: request.clientTurnID,
            approved: approved
        )
        try turnClient.respond(to: response, providerID: providerID)
    }

    public func workspaceAttachment(workspaceID: UUID) async throws -> GnosticWorkspaceAttachment {
        guard let workspaceClient else { throw GnosticTransportError.notConnected }
        return Self.map(await workspaceClient.attachmentStatus(workspaceID: workspaceID))
    }

    public func workspaceEffectiveStatus(workspaceID: UUID) async throws -> GnosticWorkspaceEffective {
        guard let workspaceClient else { throw GnosticTransportError.notConnected }
        return Self.map(await workspaceClient.effectiveStatus(workspaceID: workspaceID))
    }

    public func attachWorkspace(workspaceID: UUID, to timelineID: UUID, approved: Bool) async throws {
        guard approved else { throw GnosticTransportError.workspaceApprovalRequired }
        guard let workspaceClient else { throw GnosticTransportError.notConnected }
        do {
            try await workspaceClient.attach(
                workspaceID: workspaceID,
                to: timelineID,
                approved: true
            )
        } catch {
            throw GnosticTransportError.workspaceUnavailable(Self.message(for: error))
        }
    }

    public func detachWorkspace(workspaceID: UUID, from timelineID: UUID) async throws {
        guard let workspaceClient else { throw GnosticTransportError.notConnected }
        do {
            try await workspaceClient.detach(workspaceID: workspaceID, from: timelineID)
        } catch {
            throw GnosticTransportError.workspaceUnavailable(Self.message(for: error))
        }
    }

    private func startForwarding(_ updates: AsyncStream<NetworkCatalogChange>) {
        forwardTask = Task { [weak self] in
            for await change in updates {
                guard let self else { return }
                self.forward(change)
            }
        }
    }

    private func forward(_ change: NetworkCatalogChange) {
        switch change {
        case let .advertised(entry):
            if let object = Self.map(entry) {
                continuation?.yield(.discovered(object))
            }
        case let .deadvertised(objectID, providerID):
            continuation?.yield(.deadvertised(NetworkObjectKey(objectID: objectID, providerID: providerID)))
        case let .providerEvicted(providerID):
            continuation?.yield(.providerEvicted(providerID: providerID))
        }
    }

    // MARK: - Gnostic -> module-local mapping

    /// Maps one turn update into zero or more module-local events.
    ///
    /// Internal rather than private so `LiveGnosticClientTransportMappingTests` can pin the
    /// vocabulary against recorded `TurnUpdate` fixtures without a broker.
    static func map(_ update: TurnUpdate) -> [GnosticTurnEvent] {
        switch update.updateKind {
        case .assistantText:
            return update.text.map { [.textDelta($0)] } ?? []
        case .assistantTextSnapshot:
            return update.text.map { [.textSnapshot($0)] } ?? []
        case .toolCall, .toolState:
            let states = update.toolStates.isEmpty
                ? [update.toolState].compactMap(\.self)
                : update.toolStates
            return states.map { state in
                .toolState(GnosticTurnToolState(
                    toolCallID: state.toolCallID,
                    title: state.title,
                    status: GnosticTurnToolState.Status(rawValue: state.status),
                    content: state.content
                ))
            }
        case .permissionState:
            let states = update.permissionStates.isEmpty
                ? [update.permissionState].compactMap(\.self)
                : update.permissionStates
            return states.map { state in
                .permission(GnosticTurnPermissionRequest(
                    correlationID: state.correlationID,
                    toolCallID: state.toolCallID,
                    title: state.title,
                    status: GnosticTurnPermissionRequest.Status(rawValue: state.status)
                ))
            }
        case .completion:
            return [.completed]
        case .cancellation:
            return [.cancelled]
        case .error:
            return [.failed(
                message: update.text.flatMap { $0.isEmpty ? nil : $0 }
                    ?? update.reasonCode
                    ?? "The Ascendant reported a turn failure.",
                retryable: update.retryable ?? false
            )]
        case .thought, .plan, nil:
            return []
        }
    }

    private static func message(for error: Error) -> String {
        (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    /// Maps Gnostic's attachment status into the module-local refusal vocabulary.
    static func map(_ status: WorkspaceAttachmentStatus) -> GnosticWorkspaceAttachment {
        switch status {
        case let .available(providerID, uri):
            .available(providerID: providerID, uri: uri)
        case .unavailable:
            .unavailable
        case .malformed:
            .malformed
        case .ambiguous:
            .ambiguous
        case .unsupported:
            .unsupported
        }
    }

    /// Maps Gnostic's effective status into the module-local value, failing closed
    /// to `.unavailable` for a status this build does not know.
    static func map(_ status: GnosticWorkspaceEffectiveStatus) -> GnosticWorkspaceEffective {
        switch status {
        case .available:
            .available
        case .unavailable:
            .unavailable
        case .unsupported:
            .unsupported
        @unknown default:
            .unavailable
        }
    }

    /// Maps one catalog entry, or returns `nil` for a type the browser does not list.
    ///
    /// Internal rather than private so `LiveGnosticClientTransportMappingTests` can pin the
    /// mapping against recorded `NetworkCatalogEntry` fixtures without a broker.
    static func map(_ entry: NetworkCatalogEntry) -> DiscoveredNetworkObject? {
        if entry.objectType == GnosticObjectType.runtimeInstance {
            return .ascendant(runtimeInstance(from: entry))
        }
        if entry.objectType == GnosticObjectType.timeline {
            return .timeline(timeline(from: entry))
        }
        if entry.objectType == GnosticObjectType.workspace {
            return .workspace(workspace(from: entry))
        }
        if entry.objectType == GnosticObjectType.workspaceTool {
            // Workspace tools augment their workspace; the browser does not list them.
            return nil
        }
        Log.network.debug("network object type not mapped: \(entry.objectType)")
        return nil
    }

    /// Maps a Runtime instance onto the Ascendant UI model until #39 replaces that model.
    private static func runtimeInstance(from entry: NetworkCatalogEntry) -> NetworkAscendant {
        let snapshot = entry.runtimeInstance
        return NetworkAscendant(
            key: key(for: entry),
            name: snapshot?.name ?? entry.name,
            summary: "",
            capabilities: [],
            backendHealth: NetworkBackendHealth(reported: snapshot?.health.rawValue),
            backendKind: snapshot?.runtimeKind,
            backendVersion: snapshot?.runtimeVersion,
            provenance: NetworkProvenance(providerID: entry.providerID, nodeID: snapshot?.nodeID),
            compatibility: compatibility(for: entry)
        )
    }

    private static func timeline(from entry: NetworkCatalogEntry) -> NetworkTimelineRef {
        let snapshot = entry.timeline
        return NetworkTimelineRef(
            key: key(for: entry),
            title: snapshot?.title ?? entry.name,
            isArchived: snapshot?.isArchived ?? false,
            isPrivate: snapshot?.isPrivate ?? false,
            attachedAscendantID: snapshot?.runtimeInstanceID,
            attachedWorkspaceIDs: snapshot?.attachedWorkspaceIDs ?? [],
            provenance: NetworkProvenance(providerID: entry.providerID, nodeID: snapshot?.nodeID),
            compatibility: compatibility(for: entry)
        )
    }

    private static func workspace(from entry: NetworkCatalogEntry) -> NetworkWorkspaceRef {
        let descriptor = entry.workspace
        return NetworkWorkspaceRef(
            key: key(for: entry),
            uri: descriptor?.uri ?? entry.name,
            trustLevel: NetworkWorkspaceTrustLevel(reported: descriptor?.trustLevel.rawValue),
            status: NetworkWorkspaceStatus(reported: descriptor?.status.rawValue),
            effectiveStatus: NetworkWorkspaceEffectiveStatus(
                reported: descriptor?.effectiveStatus.rawValue ?? entry.effectiveStatus?.rawValue
            ),
            toolNames: descriptor?.tools.map(\.name) ?? [],
            provenance: NetworkProvenance(providerID: entry.providerID),
            compatibility: compatibility(for: entry)
        )
    }

    private static func key(for entry: NetworkCatalogEntry) -> NetworkObjectKey {
        NetworkObjectKey(objectID: entry.objectID, providerID: entry.providerID)
    }

    private static func compatibility(for entry: NetworkCatalogEntry) -> NetworkCompatibility {
        NetworkCompatibility(protocolMajor: entry.protocolMajor, isCompatible: entry.isProtocolCompatible)
    }
}

// MARK: - Turns and history

extension LiveGnosticClientTransport: NetworkTurnTransport, NetworkHistoryTransport {
    public nonisolated var maximumPromptBytes: Int { GnosticWirePayload.maximumTurnMessageBytes }

    public func runTurn(_ address: NetworkTurnAddress, prompt: String) async throws {
        let client = try requireTurnClient()
        try await Self.mappingErrors {
            _ = try await client.run(message: prompt, timelineID: address.timelineID, clientTurnID: address.clientTurnID)
        }
    }

    public func turnUpdates(_ address: NetworkTurnAddress) async throws -> AsyncThrowingStream<NetworkTurnUpdate, any Error> {
        let client = try requireTurnClient()
        let updates = try await Self.mappingErrors {
            try await client.updates(for: address.clientTurnID, timelineID: address.timelineID)
        }
        guard client === turnClient else { throw NetworkCallError(reasonCode: "notConnected") }
        let (stream, continuation) = AsyncThrowingStream<NetworkTurnUpdate, any Error>.makeStream()
        let task = Task {
            do {
                for try await update in updates { continuation.yield(Self.turnUpdate(update)) }
                continuation.finish()
            } catch {
                continuation.finish(throwing: Self.callError(error))
            }
        }
        let id = UUID()
        observers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            task.cancel()
            Task { @MainActor in self?.observers[id] = nil }
        }
        return stream
    }

    public func replayTurn(_ address: NetworkTurnAddress, after cursor: Int) async throws -> NetworkTurnReplayPage {
        let client = try requireTurnClient()
        let page = try await Self.mappingErrors {
            try await client.replay(timelineID: address.timelineID, clientTurnID: address.clientTurnID, afterSequence: cursor)
        }
        return NetworkTurnReplayPage(updates: page.updates.map(Self.turnUpdate), nextCursor: page.nextSequence)
    }

    public func cancelTurn(_ address: NetworkTurnAddress) async throws -> Bool {
        let client = try requireTurnClient()
        return try await Self.mappingErrors {
            try await client.cancel(timelineID: address.timelineID, clientTurnID: address.clientTurnID)
        }
    }

    public func answerPermission(_ permissionID: String, approved: Bool, in address: NetworkTurnAddress) async throws {
        let client = try requireTurnClient()
        // The answer names its provider, so read the current owner from the catalog.
        let owners = Set(await session?.networkObjects().filter { $0.timeline?.id == address.timelineID }.map(\.providerID) ?? [])
        guard owners.count == 1, let owner = owners.first else {
            throw NetworkCallError(reasonCode: owners.isEmpty ? "timelineUnavailable" : "timelineAmbiguous")
        }
        guard client === turnClient else { throw NetworkCallError(reasonCode: "notConnected") }
        try await Self.mappingErrors {
            try client.respond(
                to: TurnPermissionResponse(
                    correlationID: permissionID,
                    timelineID: address.timelineID,
                    clientTurnID: address.clientTurnID,
                    approved: approved
                ),
                providerID: owner
            )
        }
    }

    public func history(timelineID: UUID, from anchor: NetworkHistoryAnchor) async throws -> NetworkHistoryPage {
        guard let session else { throw NetworkCallError(reasonCode: "notConnected") }
        let page = try await Self.mappingErrors {
            let start: TimelineHistoryAnchor = switch anchor {
            case .newest: .newest
            case let .before(cursor): .before(cursor: cursor)
            case let .after(cursor): .after(cursor: cursor)
            }
            return try await session.timelineClient(timeout: .seconds(10)).history(timelineID: timelineID, from: start)
        }
        return NetworkHistoryPage(
            entries: page.entries.compactMap(Self.historyEntry),
            startCursor: page.startCursor,
            endCursor: page.endCursor,
            hasMore: page.hasMore,
            isQuarantined: page.journalState == .quarantined
        )
    }

    private func requireTurnClient() throws -> GnosticTurnClient {
        guard let turnClient else { throw NetworkCallError(reasonCode: "notConnected") }
        return turnClient
    }

    private static func mappingErrors<Value>(_ operation: () async throws -> Value) async throws -> Value {
        do { return try await operation() } catch { throw callError(error) }
    }

    static func callError(_ error: any Error) -> NetworkCallError {
        switch error {
        case let error as NetworkCallError:
            return error
        case let error as GnosticTurnClientError:
            if case let .callFailed(reasonCode, _, retryable, message) = error {
                return NetworkCallError(reasonCode: reasonCode, isRetryable: retryable, detail: message ?? "")
            }
            return targetError(error.reasonCode, error.localizedDescription)
        case let error as GnosticTimelineClientError:
            if case let .callFailed(reasonCode, _, retryable, message) = error {
                return NetworkCallError(reasonCode: reasonCode, isRetryable: retryable, detail: message ?? "")
            }
            return targetError(error.reasonCode, error.localizedDescription)
        case let error as GnosticWirePayload.Error:
            return NetworkCallError(reasonCode: "payloadRejected", detail: error.localizedDescription)
        case is CancellationError:
            return NetworkCallError(reasonCode: "callCancelled")
        default:
            return NetworkCallError(reasonCode: "transportFailure", isRetryable: true, detail: error.localizedDescription)
        }
    }

    /// The call never left this client. The target can appear again a moment later.
    private static func targetError(_ reasonCode: String, _ detail: String) -> NetworkCallError {
        let error = NetworkCallError(reasonCode: reasonCode, detail: detail)
        return NetworkCallError(reasonCode: reasonCode, isRetryable: error.isTargetMissing, detail: detail)
    }

    static func turnUpdate(_ update: TurnUpdate) -> NetworkTurnUpdate {
        var result = NetworkTurnUpdate(
            sequence: update.sequence,
            plans: (update.plans + [update.plan].compactMap(\.self)).map { plan in
                NetworkTurnPlan(
                    id: plan.planID,
                    entries: plan.entries.map { .init(content: $0.content, priority: $0.priority, status: $0.status) },
                    isTruncated: plan.truncated
                )
            },
            tools: (update.toolStates.isEmpty ? [update.toolState].compactMap(\.self) : update.toolStates).map { tool in
                NetworkTurnTool(id: tool.toolCallID, title: tool.title, status: .init(rawValue: tool.status) ?? .unknown, content: tool.content)
            },
            permissions: (update.permissionStates.isEmpty ? [update.permissionState].compactMap(\.self) : update.permissionStates).map { permission in
                NetworkTurnPermission(
                    id: permission.correlationID,
                    toolCallID: permission.toolCallID,
                    title: permission.title,
                    status: .init(rawValue: permission.status) ?? .unknown
                )
            }
        )
        switch update.updateKind {
        case .assistantText: result.text = update.text.map { .append($0) }
        case .assistantTextSnapshot: result.text = .replace(update.text ?? "")
        case .thought: result.thought = update.text
        default: break
        }
        if update.terminal { result.outcome = outcome(update) }
        return result
    }

    private static func outcome(_ update: TurnUpdate) -> NetworkTurnOutcome {
        switch (update.updateKind, update.reasonCode) {
        case (_, TurnTerminalOutcome.insertionUnknown.rawValue): .insertionUnknown
        case (_, TurnTerminalOutcome.endedUnspecified.rawValue): .endedUnspecified
        case (.completion, _): .completed
        case (.cancellation, _): .cancelled
        default: .failed(reasonCode: update.reasonCode, message: update.text)
        }
    }

    /// Returns `nil` for an entry kind from a newer Node.
    static func historyEntry(_ entry: TimelineHistoryEntry) -> NetworkHistoryEntry? {
        let content: NetworkHistoryEntry.Content
        switch entry.entryKind {
        case .prompt: content = .prompt(entry.text ?? "")
        case .assistantText: content = .answer(entry.text ?? "")
        case .outcome: content = .outcome(outcome(entry.outcome))
        case nil: return nil
        }
        return NetworkHistoryEntry(
            clientTurnID: entry.clientTurnID, content: content,
            timestamp: entry.timestamp, turnIsRunning: entry.turnIsRunning
        )
    }

    private static func outcome(_ outcome: TurnTerminalOutcome?) -> NetworkTurnOutcome {
        switch outcome {
        case .completed: .completed
        case .cancelled: .cancelled
        case .endedUnspecified, nil: .endedUnspecified
        case .insertionUnknown: .insertionUnknown
        case .unavailable: .unavailable
        case .failed: .failed(reasonCode: nil, message: nil)
        }
    }
}

// MARK: - Timelines

extension LiveGnosticClientTransport: NetworkTimelineActions {
    public func projectRoots(runtimeInstanceID: UUID) async throws -> [String] {
        guard let session else { throw NetworkCallError(reasonCode: "notConnected") }
        return try await Self.mappingErrors {
            try await session.timelineClient(timeout: .seconds(10)).projectRoots(runtimeInstanceID: runtimeInstanceID)
        }
    }

    public func createTimeline(title: String, runtimeInstanceID: UUID, projectPath: String?) async throws -> UUID {
        guard let session else { throw NetworkCallError(reasonCode: "notConnected") }
        return try await Self.mappingErrors {
            try await session.timelineClient(timeout: .seconds(30)).create(
                title: title,
                runtimeInstanceID: runtimeInstanceID,
                project: projectPath.map { .local($0) } ?? .scratch
            ).timelineID
        }
    }

    public func renameTimeline(_ timelineID: UUID, to title: String) async throws {
        guard let session else { throw NetworkCallError(reasonCode: "notConnected") }
        try await Self.mappingErrors {
            _ = try await session.timelineClient(timeout: .seconds(10)).update(timelineID: timelineID, title: title)
        }
    }
}
