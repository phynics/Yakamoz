import Foundation
import GnosticClient
import GnosticProtocol
import Logging

/// The production ``GnosticClientTransport``, wrapping `GnosticConsumerSession`.
///
/// **This is the only file in `Sources/` that imports a Gnostic module.** Every
/// upstream type (`GnosticConsumerSession`, `GnosticBrokerSettings`,
/// `NetworkCatalogEntry`, `NetworkCatalogChange`, `NetworkDynamicValue`) is mapped
/// into the module-local value types here, so no Gnostic symbol crosses into
/// the app target.
///
/// `GnosticConsumerSession` owns the Axoloty transport, subscription, and catalog;
/// this adapter forwards its `catalogUpdates()` stream as ``GnosticTransportEvent``
/// values and seeds the current snapshot after subscribing.
@MainActor
public final class LiveGnosticClientTransport: GnosticClientTransport {
    private var continuation: AsyncStream<GnosticTransportEvent>.Continuation?
    private var session: GnosticConsumerSession?
    private var turnClient: GnosticTurnClient?
    private let discoveryReads = NetworkDiscoveryReads()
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
            transport: configuration.transport == .zenoh ? .zenoh : .mqtt,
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
            throw Self.connectionError(error, configuration)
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
        startMonitoring(session, endpoint: configuration.transport.endpoint)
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
    private func startMonitoring(_ session: GnosticConsumerSession, endpoint: String) {
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, session.hasLostConnection else { continue }
                self?.continuation?.yield(.connectionLost(reason: "The \(endpoint) connection closed."))
                return
            }
        }
    }

    public func discover() async throws {
        guard let session else { throw GnosticTransportError.notConnected }
        do {
            try await session.discover()
        } catch {
            throw GnosticTransportError.connectionFailed(Self.message(for: error))
        }
    }

    private var ambiguousTimelineIDs: Set<UUID> = []

    public func setAmbiguousTimelineIDs(_ ids: Set<UUID>) {
        ambiguousTimelineIDs = ids
    }

    private func requireUniqueTimeline(_ id: UUID) throws {
        if ambiguousTimelineIDs.contains(id) { throw NetworkCallError(reasonCode: "timelineAmbiguous") }
    }

    public func listTimelines(on node: NetworkProvenance) async throws -> [NetworkTimelineRef] {
        guard let session else { throw NetworkCallError(reasonCode: "notConnected") }
        let list = try await discoveryReads.read(on: node.providerID) {
            try await Self.mappingErrors {
                try await session.timelineClient().list(providerID: node.providerID)
            }
        }
        guard session === self.session else { throw NetworkCallError(reasonCode: "notConnected") }
        return list.map { Self.map($0, on: node) }
    }

    static func map(_ status: TimelineStatus, on node: NetworkProvenance) -> NetworkTimelineRef {
        NetworkTimelineRef(
            key: NetworkObjectKey(objectID: status.timelineID, providerID: node.providerID),
            title: status.title,
            isArchived: status.isArchived,
            isPrivate: status.isPrivate,
            runtimeInstanceID: status.runtimeInstanceID,
            attachedWorkspaceIDs: status.attachedWorkspaceIDs,
            provenance: node,
            compatibility: NetworkCompatibility(
                protocolMajor: status.protocolMajor,
                isCompatible: status.protocolMajor == NetworkCompatibility.supportedProtocolMajor
            )
        )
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
        try requireUniqueTimeline(timelineID)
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
        try requireUniqueTimeline(timelineID)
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

    private static func message(for error: Error) -> String {
        (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    /// Gnostic reports a refused login as `brokerUnreachable`, so the text names both causes.
    static func connectionError(_ error: any Error, _ configuration: NetworkBrokerConfiguration) -> GnosticTransportError {
        var text: String
        switch error {
        case GnosticConsumerSessionError.invalidCredentials:
            return .connectionFailed(message(for: error))
        case GnosticConsumerSessionError.brokerUnreachable:
            text = "The \(configuration.transport.endpoint) did not answer in time. Check the host and the port."
        case let GnosticConsumerSessionError.connectionFailed(detail):
            // The detail is the Swift description of an error, so it goes only to the log.
            Log.network.error("network connection failed: \(detail)")
            text = "The connection did not start."
        default:
            text = message(for: error)
        }
        if configuration.username != nil || configuration.password != nil {
            text += " The broker may have refused the login. Check the username and the password."
        }
        return .connectionFailed(text)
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
            return .runtime(runtimeInstance(from: entry))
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

    private static func runtimeInstance(from entry: NetworkCatalogEntry) -> NetworkRuntime {
        let snapshot = entry.runtimeInstance
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let json = try? encoder.encode(snapshot?.rawCapabilities ?? [:])
        return NetworkRuntime(
            key: key(for: entry),
            name: snapshot?.name ?? entry.name,
            launchFingerprint: snapshot?.launchFingerprint,
            rawCapabilitiesJSON: json.map { String(decoding: $0, as: UTF8.self) } ?? "{}",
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
            runtimeInstanceID: snapshot?.runtimeInstanceID,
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
            toolsComplete: descriptor?.toolsComplete ?? true,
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
        try requireUniqueTimeline(address.timelineID)
        let client = try requireTurnClient()
        try await Self.mappingErrors {
            _ = try await client.run(message: prompt, timelineID: address.timelineID, clientTurnID: address.clientTurnID)
        }
    }

    public func turnUpdates(_ address: NetworkTurnAddress) async throws -> AsyncThrowingStream<NetworkTurnUpdate, any Error> {
        try requireUniqueTimeline(address.timelineID)
        let client = try requireTurnClient()
        let updates = try await Self.mappingErrors {
            try await client.updates(
                for: address.clientTurnID, timelineID: address.timelineID, providerID: address.providerID
            )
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

    // The pinned Gnostic resolver rejects two advertisements even when callers
    // specify the provider. Only the same stable Node may be checked this way.
    private static func isRestart(_ address: NetworkTurnAddress, in entries: [NetworkCatalogEntry]) -> Bool {
        guard let expected = address.providerID else { return false }
        let owners = entries.filter { $0.timeline?.id == address.timelineID }
        let providers = Set(owners.map(\.providerID))
        guard providers.count > 1, providers.contains(expected),
              let node = owners.first?.timeline?.nodeID else { return false }
        return owners.allSatisfy { $0.timeline?.nodeID == node }
    }

    /// An isolated catalog sees only providers that still answer discovery.
    /// Keep the main session subscribed throughout, including during replay.
    private func withTurnClient<Value>(
        _ address: NetworkTurnAddress, perform: (GnosticTurnClient) async throws -> Value
    ) async throws -> Value {
        let client = try requireTurnClient()
        guard let session, address.providerID != nil,
              Self.isRestart(address, in: await session.networkObjects()) else {
            return try await perform(client)
        }
        let fresh = try GnosticConsumerSession(broker: session.broker, identityName: session.identityName)
        do {
            try await fresh.start()
            try await fresh.discover(timeout: .milliseconds(500))
            try Task.checkCancellation()
            guard session === self.session else { throw Self.replacedError }
            try requireUniqueTimeline(address.timelineID)
            let result = try await perform(fresh.turnClient(timeout: .seconds(5)))
            await fresh.stop()
            return result
        } catch {
            await fresh.stop()
            throw error
        }
    }

    public func replayTurn(_ address: NetworkTurnAddress, after cursor: Int) async throws -> NetworkTurnReplayPage {
        try requireUniqueTimeline(address.timelineID)
        let page = try await discoveryReads.read(on: address.providerID) {
            try await withTurnClient(address) { client in
                try await Self.mappingErrors {
                    try await client.replay(
                        timelineID: address.timelineID, clientTurnID: address.clientTurnID,
                        afterSequence: cursor, providerID: address.providerID
                    )
                }
            }
        }
        return NetworkTurnReplayPage(updates: page.updates.map(Self.turnUpdate), nextCursor: page.nextSequence)
    }

    public func cancelTurn(_ address: NetworkTurnAddress) async throws -> Bool {
        try requireUniqueTimeline(address.timelineID)
        return try await withTurnClient(address) { client in
            try await Self.mappingErrors {
                try await client.cancel(
                    timelineID: address.timelineID, clientTurnID: address.clientTurnID, providerID: address.providerID
                )
            }
        }
    }

    public func answerPermission(_ permissionID: String, approved: Bool, in address: NetworkTurnAddress) async throws {
        try requireUniqueTimeline(address.timelineID)
        let client = try requireTurnClient()
        guard let session else { throw NetworkCallError(reasonCode: "notConnected") }
        var entries = await session.networkObjects()
        if Self.isRestart(address, in: entries) {
            entries = entries.filter { $0.providerID == address.providerID }
        }
        let owner = try await Self.permissionProvider(for: address.timelineID, in: entries) { provider in
            let status = try? await session.timelineClient(timeout: .seconds(3))
                .status(timelineID: address.timelineID, providerID: provider)
            return status?.timelineID == address.timelineID
        }
        try requireUniqueTimeline(address.timelineID)
        guard client === turnClient else { throw NetworkCallError(reasonCode: "notConnected") }
        if let expected = address.providerID, expected != owner {
            throw NetworkCallError(reasonCode: "timelineUnavailable")
        }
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

    /// Unlike run and replay, respond requires a provider. Mirror the Gnostic resolver:
    /// when no owner advertises this Timeline, ask every visible Node concurrently.
    static func permissionProvider(
        for timelineID: UUID, in entries: [NetworkCatalogEntry],
        owns: @escaping @MainActor @Sendable (String) async -> Bool
    ) async throws -> String {
        var owners = Set(entries.filter { $0.timeline?.id == timelineID }.map(\.providerID))
        if owners.isEmpty {
            let providers = Set(entries.filter { $0.objectType == GnosticObjectType.runtimeInstance }.map(\.providerID))
            await withTaskGroup(of: String?.self) { group in
                for provider in providers {
                    group.addTask { await owns(provider) ? provider : nil }
                }
                for await case let owner? in group { owners.insert(owner) }
            }
        }
        guard owners.count == 1, let owner = owners.first else {
            throw NetworkCallError(reasonCode: owners.isEmpty ? "timelineUnavailable" : "timelineAmbiguous")
        }
        return owner
    }

    public func history(timelineID: UUID, from anchor: NetworkHistoryAnchor) async throws -> NetworkHistoryPage {
        try requireUniqueTimeline(timelineID)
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
        try requireUniqueTimeline(timelineID)
        guard let session else { throw NetworkCallError(reasonCode: "notConnected") }
        try await Self.mappingErrors {
            _ = try await session.timelineClient(timeout: .seconds(10)).update(timelineID: timelineID, title: title)
        }
    }
}

// MARK: - Inspection

extension LiveGnosticClientTransport: NetworkInspectionTransport {
    public func wireEvents() async throws -> AsyncStream<NetworkWireEvent> {
        guard let session else { throw NetworkCallError(reasonCode: "notConnected") }
        let events = await session.rawEvents()
        guard session === self.session else { throw NetworkCallError(reasonCode: "notConnected") }
        return AsyncStream { continuation in
            let task = Task {
                for await event in events { continuation.yield(Self.wireEvent(event)) }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func nodeDiagnostics(providerID: String) async throws -> NetworkNodeDiagnostics {
        guard let session else { throw NetworkCallError(reasonCode: "notConnected") }
        let value = try await discoveryReads.read(on: providerID) {
            try await session.diagnosticsClient(timeout: .seconds(5)).node(providerID: providerID)
        }
        guard session === self.session else { throw Self.replacedError }
        return Self.map(value)
    }

    static func map(_ value: NodeDiagnostics) -> NetworkNodeDiagnostics {
        var problems: [UUID: String] = [:]
        var names: [UUID: String] = [:]
        for runtime in value.runtimeInstances {
            names[runtime.id] = runtime.name
            if runtime.quarantined { problems[runtime.id] = "Quarantined" }
            else if runtime.health == .failed { problems[runtime.id] = "Failed" }
        }
        for workspace in value.workspaces {
            names[workspace.id] = workspace.uri
            if workspace.status != .available { problems[workspace.id] = "Limited" }
        }
        return NetworkNodeDiagnostics(nodeID: value.nodeID, running: value.turns.inFlight,
                                      completed: value.turns.completed, cleanupFailures: value.observer.cleanupFailures,
                                      problems: problems, names: names)
    }

    public func timelineDiagnostics(_ timelineID: UUID) async throws -> NetworkTimelineDiagnostics {
        try requireUniqueTimeline(timelineID)
        guard let session else { throw NetworkCallError(reasonCode: "notConnected") }
        let value: TimelineDiagnostics
        do {
            value = try await session.diagnosticsClient(timeout: .seconds(10)).timeline(timelineID)
        } catch let GnosticDiagnosticsClientError.callFailed(reasonCode, _, retryable, message) {
            throw NetworkCallError(reasonCode: reasonCode, isRetryable: retryable, detail: message ?? "")
        } catch {
            throw Self.callError(error)
        }
        return NetworkTimelineDiagnostics(
            sessionState: value.sessionRecovery?.state?.rawValue,
            contextWasLost: value.sessionRecovery?.contextWasLost ?? false,
            sessionMessage: value.sessionRecovery?.message,
            journalState: value.journal?.state.rawValue,
            journalMessage: value.journal?.message
        )
    }

    nonisolated static func wireEvent(_ event: GnosticRawWireEvent) -> NetworkWireEvent {
        NetworkWireEvent(
            kind: event.kind.rawValue, sourceID: event.sourceId, correlationID: event.correlationId,
            objectType: event.objectType, objectID: event.targetObjectId, channelID: event.channelId,
            payload: event.payload
        )
    }
}

// MARK: - Background Turn discovery

extension LiveGnosticClientTransport: NetworkTurnDiscoveryTransport {
    public func runningTurnCount(providerID: String) async throws -> Int {
        guard let session else { throw GnosticTransportError.notConnected }
        let count = try await discoveryReads.read(on: providerID) {
            try await session.diagnosticsClient(timeout: .seconds(5)).node(providerID: providerID).turns.inFlight
        }
        guard session === self.session else { throw Self.replacedError }
        return count
    }

    public func runningTurn(on key: NetworkObjectKey) async throws -> NetworkHistoryEntry? {
        try requireUniqueTimeline(key.objectID)
        guard let session else { throw GnosticTransportError.notConnected }
        let page = try await discoveryReads.read(on: key.providerID) {
            try await session.timelineClient(timeout: .seconds(5)).history(
                timelineID: key.objectID, from: .newest, limit: 1, providerID: key.providerID
            )
        }
        guard session === self.session else { throw Self.replacedError }
        try requireUniqueTimeline(key.objectID)
        guard let entry = page.entries.last, entry.turnIsRunning else { return nil }
        return Self.historyEntry(entry)
    }

    public func turnHints() async throws -> AsyncStream<NetworkTurnHint> {
        guard let session else { throw GnosticTransportError.notConnected }
        let events = await session.rawEvents()
        guard session === self.session else { throw Self.replacedError }
        return AsyncStream(bufferingPolicy: .bufferingNewest(64)) { continuation in
            let task = Task {
                for await event in events {
                    if let hint = NetworkTurnHint(Self.wireEvent(event)) { continuation.yield(hint) }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
