import ErrorKit
import Foundation
import Logging
import Observation

/// Owns the Gnostic connection lifecycle, discovery, and live catalog.
///
/// The session is `@MainActor` and drives a `Sendable` ``GnosticClientTransport``.
/// Its only channel to the transport is the `events()` stream plus the async
/// `connect`/`discover` calls, so the state machine is deterministic and testable
/// against an offline fake. Network entities are presentation state only: the
/// session stores none of them (ADR 0002).
@MainActor
@Observable
public final class NetworkClientSession {
    /// The current connection lifecycle state.
    public private(set) var state: NetworkConnectionState
    /// The live, reduced catalog of discovered objects.
    public private(set) var catalog: NetworkCatalogState
    /// One request per provider until it leaves or the user asks for a refresh.
    @ObservationIgnored private var listRequests: [String: Task<Void, Never>] = [:]
    private var loadingLists: Set<String> = []
    private var discoveryReturned = false
    /// An unadvertised Timeline can still arrive on the last page of a Node's list.
    public var hasCompletedDiscovery: Bool { state.isOnline && discoveryReturned && loadingLists.isEmpty }
    private var incompleteLists: Set<String> = []
    public var hasIncompleteTimelineList: Bool { !incompleteLists.isEmpty }

    /// Objects the user has opened, retained as last-known snapshots so a
    /// disconnected entry can still render as offline/reconnectable until closed.
    public private(set) var openSessions: [NetworkObjectKey: DiscoveredNetworkObject]
    /// Every object that ``closeSession(_:)`` released, oldest first. Each window reads what is
    /// new here and leaves such an object.
    public private(set) var closedKeys: [NetworkObjectKey] = []
    /// The broker configuration currently in effect. Every retry uses it.
    public private(set) var configuration: NetworkBrokerConfiguration
    /// The configuration of the settings pane. It is held here while the client is enabled,
    /// so that typing never changes a connection or its retries.
    private var edited: NetworkBrokerConfiguration
    /// True while the edited configuration differs from the one in effect.
    /// ``reconnect()`` applies it.
    public var needsReconnect: Bool { edited != configuration }

    /// The configuration of the last connection attempt.
    private var attempted: NetworkBrokerConfiguration?

    private let transport: any GnosticClientTransport
    public let turnDiscovery: NetworkTurnDiscovery?
    private let onNetworkChange: @MainActor () -> Void
    private let onTimelineConflict: @MainActor (UUID) -> Void
    public private(set) var ambiguousTimelineIDs: Set<UUID> = []
    // The open snapshot can outlive its Runtime. Keep its stable owner across
    // provider eviction and connection resets, including for listed Timelines.
    @ObservationIgnored private var timelineOwners: [UUID: UUID] = [:]
    private let backoff: BackoffSchedule
    private let retryLimit: Int
    private let sleep: @Sendable (Duration) async throws -> Void
    private let now: @Sendable () -> Date
    private var observationTask: Task<Void, Never>?
    private var hasStarted = false
    /// Bumped whenever an in-flight connection attempt is abandoned (stop or
    /// disable), so a late `connect` result cannot resurrect a torn-down session.
    private var generation = 0

    public init(
        configuration: NetworkBrokerConfiguration,
        transport: any GnosticClientTransport,
        backoff: BackoffSchedule = BackoffSchedule(),
        retryLimit: Int = 5,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        now: @escaping @Sendable () -> Date = { Date() },
        turnDiscovery: NetworkTurnDiscovery? = nil,
        onNetworkChange: @escaping @MainActor () -> Void = {},
        onTimelineConflict: @escaping @MainActor (UUID) -> Void = { _ in }
    ) {
        self.configuration = configuration
        edited = configuration
        self.transport = transport
        self.backoff = backoff
        self.retryLimit = max(0, retryLimit)
        self.sleep = sleep
        self.now = now
        self.turnDiscovery = turnDiscovery
        self.onNetworkChange = onNetworkChange
        self.onTimelineConflict = onTimelineConflict
        state = .disabled
        catalog = NetworkCatalogState()
        openSessions = [:]
        turnDiscovery?.onRecheck = { [weak self] id, missing in
            guard let self, !self.loadingLists.contains(id),
                  missing || self.incompleteLists.contains(id),
                  let runtime = self.usableRuntimes.first(where: { $0.key.providerID == id }) else { return }
            self.listTimelines(on: runtime.provenance)
        }
    }

    // MARK: - Lifecycle

    /// Begins observing transport events and, when enabled, connects immediately.
    ///
    /// Safe to call more than once; only the first call starts observation.
    public func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        configuration = edited
        let generation = generation

        let stream = await transport.events()
        guard generation == self.generation else { return }
        observationTask = Task { [weak self] in
            for await event in stream {
                guard let self else { return }
                await self.ingest(event)
            }
        }

        guard configuration.isEnabled else {
            state = .disabled
            return
        }
        await connectLoop(startAttempt: 0, generation: generation)
    }

    /// Stops observation and tears the transport down.
    ///
    /// A later `start()` re-observes and reconnects when enabled.
    public func stop() async {
        generation += 1
        observationTask?.cancel()
        observationTask = nil
        hasStarted = false
        // Before the suspension, so that a `start()` during it keeps its own state. Nobody
        // observes the reset that the transport sends now.
        state = .disabled
        resetCatalog()
        await transport.disconnect()
    }

    /// Applies a new configuration, connecting or disconnecting on an enable/disable edge.
    ///
    /// While already enabled, field edits are held until ``reconnect()`` or until the client is
    /// disabled and re-enabled, which avoids reconnecting on every keystroke.
    public func update(configuration newValue: NetworkBrokerConfiguration) async {
        guard newValue != edited else { return }
        edited = newValue
        let wasEnabled = configuration.isEnabled
        if wasEnabled, newValue.isEnabled { return }
        configuration = newValue

        guard newValue.isEnabled else {
            state = .disabled
            if wasEnabled {
                generation += 1
                turnDiscovery?.reset()
                await transport.disconnect()
            }
            return
        }

        if hasStarted {
            await connectLoop(startAttempt: 0, generation: generation)
        } else {
            await start()
        }
    }

    /// Applies the settings as they are now. See ``NetworkSettings/configuration(replacing:secrets:)``.
    public func update(from settings: NetworkSettings, secrets: any SecretStoring) async {
        await update(configuration: settings.configuration(replacing: configuration, secrets: secrets))
    }

    /// Drops the current connection and connects again with the configuration in
    /// effect, applying held field edits and retrying after a `.failed` state.
    public func reconnect() async {
        guard configuration.isEnabled else { return }
        guard hasStarted else {
            await start()
            return
        }
        configuration = edited
        generation += 1
        let generation = generation
        turnDiscovery?.reset()
        await transport.disconnect()
        await connectLoop(startAttempt: 0, generation: generation)
    }

    /// Re-sends discovery while online, leaving the session connected.
    public func forceRefresh() async {
        guard state.isOnline else { return }
        let generation = generation
        do {
            try await transport.discover()
            guard generation == self.generation, state.isOnline else { return }
            var refreshed: Set<String> = []
            for runtime in usableRuntimes where refreshed.insert(runtime.key.providerID).inserted {
                listTimelines(on: runtime.provenance)
            }
        } catch {
            Log.network.error("network force refresh failed: \(error)")
        }
    }

    // MARK: - Open sessions

    /// Retains the current snapshot of `key` as an open session.
    public func openSession(_ key: NetworkObjectKey) {
        guard let object = catalog.object(for: key) ?? openSessions[key] else { return }
        openSessions[key] = object
    }

    /// The live object for `key`, falling back to its open-session snapshot.
    public func object(for key: NetworkObjectKey) -> DiscoveredNetworkObject? {
        catalog.object(for: key) ?? openSessions[key]
    }

    /// Whether `key` currently belongs to a connected Node (not merely retained as an open session).
    public func isLive(_ key: NetworkObjectKey) -> Bool {
        catalog.object(for: key) != nil
    }

    /// An open Timeline can outlive its list entry and its Executor's advertisement.
    public func composition(of timeline: NetworkTimelineRef, in index: NetworkCompositionCatalog) -> NetworkTimelineComposition {
        index.composition(
            of: timeline, online: state.isOnline,
            lookingUp: state.isOnline && (!discoveryReturned || loadingLists.contains(timeline.key.providerID)),
            lastOwner: timelineOwners[timeline.key.objectID]
        )
    }

    /// The live Runtimes that can get a new Timeline.
    public var usableRuntimes: [NetworkRuntime] {
        catalog.sortedRuntimes.filter(\.compatibility.isCompatible)
    }

    public var canCreateTimeline: Bool { state.isOnline && !usableRuntimes.isEmpty }

    public var canReconnect: Bool {
        configuration.isEnabled && (state.failureMessage != nil || needsReconnect)
    }

    /// Rename requires a live operating Runtime. Workspace changes only need the Timeline.
    public func canEditTimeline(_ key: NetworkObjectKey) -> Bool {
        guard state.isOnline, !ambiguousTimelineIDs.contains(key.objectID),
              let timeline = catalog.timelines[key], timeline.compatibility.isCompatible else { return false }
        return catalog.runtime(for: timeline)?.compatibility.isCompatible == true
    }

    /// The live Timeline with this ID, for example one that was just created.
    public func timeline(id: UUID) -> NetworkTimelineRef? {
        let matches = catalog.timelines.values.filter { $0.key.objectID == id }
        return matches.count == 1 ? matches[0] : nil
    }

    /// The key under which the network offers the object now. A restarted Node offers the
    /// same objects under a new provider ID.
    public func currentKey(for key: NetworkObjectKey) -> NetworkObjectKey {
        guard !isLive(key) else { return key }
        let matches = openSessions.keys.filter { $0.objectID == key.objectID && isLive($0) }
        return matches.count == 1 ? matches[0] : key
    }

    /// Runs after every catalog change, because the restarted Node can appear before the
    /// network reports that the old one is gone.
    private func moveOpenSessions() {
        updateTimelineOwners()
        turnDiscovery?.update(catalog)
        for old in Array(openSessions.keys) where !isLive(old) {
            let live = catalog.keys.filter { $0.objectID == old.objectID }
            guard live.count == 1, let object = catalog.object(for: live[0]) else { continue }
            openSessions[old] = nil
            openSessions[live[0]] = object
        }
    }

    /// Releases an open session; a deadvertised object then leaves the browser.
    public func closeSession(_ key: NetworkObjectKey) {
        openSessions[key] = nil
        closedKeys.append(key)
    }

    // MARK: - Event ingestion

    /// Reduces one transport event into session state.
    ///
    /// Exposed to the test target so the retry path can be driven without a broker.
    func ingest(_ event: GnosticTransportEvent) async {
        switch event {
        case .catalogReset:
            resetCatalog()
        case let .providerEvicted(id):
            listRequests.removeValue(forKey: id)?.cancel()
            incompleteLists.remove(id)
            loadingLists.remove(id)
            catalog.apply(event)
            moveOpenSessions()
        case .discovered, .deadvertised:
            catalog.apply(event)
            if case let .discovered(object) = event {
                if openSessions[object.key] != nil { openSessions[object.key] = object }
                if case let .runtime(runtime) = object, runtime.compatibility.isCompatible,
                   listRequests[runtime.key.providerID] == nil {
                    listTimelines(on: runtime.provenance)
                }
            }
            moveOpenSessions()
        case let .connectionLost(reason):
            guard configuration.isEnabled, hasStarted, state.isOnline else { return }
            turnDiscovery?.reset()
            Log.network.error("network connection lost: \(reason)")
            generation += 1
            // A separate task, so that catalog events are still read while it retries.
            Task { [generation] in
                await connectLoop(startAttempt: 1, generation: generation, retriesForever: true)
            }
        }
    }

    /// A model follows a UUID across provider restarts. When that UUID is
    /// shared by unrelated Nodes, detach it before any Turn can retry.
    private func updateTimelineOwners() {
        let conflicts = catalog.ambiguousTimelineIDs
        var invalid = conflicts.subtracting(ambiguousTimelineIDs)
        for timeline in catalog.timelines.values {
            let id = timeline.key.objectID
            guard !conflicts.contains(id),
                  let node = timeline.provenance.nodeID ?? catalog.runtime(for: timeline)?.provenance.nodeID
            else { continue }
            if let previous = timelineOwners.updateValue(node, forKey: id), previous != node {
                invalid.insert(id)
            }
        }
        if conflicts != ambiguousTimelineIDs {
            transport.setAmbiguousTimelineIDs(conflicts)
            ambiguousTimelineIDs = conflicts
        }
        for id in invalid {
            onTimelineConflict(id)
            for key in Array(openSessions.keys) where key.objectID == id {
                closeSession(key)
            }
        }
    }

    private func resetCatalog() {
        turnDiscovery?.reset()
        for request in listRequests.values { request.cancel() }
        listRequests.removeAll()
        incompleteLists.removeAll()
        loadingLists.removeAll()
        catalog.apply(.catalogReset)
        updateTimelineOwners()
    }

    /// The call can span many pages. Keep consuming advertisements and provider
    /// evictions in the meantime, and discard results after a reset or eviction.
    private func listTimelines(on node: NetworkProvenance) {
        let id = node.providerID
        let previous = catalog.unadvertisedTimelines.filter { $0.providerID == id }
        listRequests[id]?.cancel()
        loadingLists.insert(id)
        listRequests[id] = Task { [weak self, transport] in
            do {
                let list = try await transport.listTimelines(on: node)
                guard let self, !Task.isCancelled else { return }
                self.loadingLists.remove(id)
                self.catalog.mergeTimelines(list, replacing: previous)
                self.incompleteLists.remove(id)
                for key in self.openSessions.keys where key.providerID == id {
                    if let timeline = self.catalog.timelines[key] {
                        self.openSessions[key] = .timeline(timeline)
                    }
                }
                self.moveOpenSessions()
                self.turnDiscovery?.refresh(id)
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.loadingLists.remove(id)
                self.incompleteLists.insert(id)
                self.turnDiscovery?.refresh(id)
                Log.network.error("network Timeline list failed: \(error)")
            }
        }
    }

    // MARK: - Connection

    /// - Parameters:
    ///   - generation: The generation when the caller decided to connect. Read it before any
    ///     suspension: a loop that reads a later one revives a session that was stopped.
    ///   - retriesForever: `true` after a connection that worked. A sleeping Mac or a
    ///     restarted broker must not end in ``NetworkConnectionState/failed(_:)``.
    private func connectLoop(startAttempt: Int, generation: Int, retriesForever: Bool = false) async {
        guard generation == self.generation else { return }
        if let attempted, !attempted.isSameNetwork(as: configuration) {
            // No Node of this network can bring them back. The catalog too, because a view can
            // open an object again before the reset of the transport arrives.
            closedKeys.append(contentsOf: openSessions.keys)
            openSessions.removeAll()
            timelineOwners.removeAll()
            resetCatalog()
            // A Turn may retry after disconnect. Detach it before the next
            // connection can accept calls for a UUID reused by another Node.
            onNetworkChange()
        }
        attempted = configuration
        var attempt = startAttempt
        while configuration.isEnabled {
            guard generation == self.generation else { return }
            if attempt > 0 {
                let delay = backoff.delay(forAttempt: attempt)
                state = .retrying(
                    attempt: attempt,
                    nextAttemptAt: now().addingTimeInterval(backoff.delaySeconds(forAttempt: attempt))
                )
                do {
                    try await sleep(delay)
                } catch {
                    return
                }
                guard generation == self.generation else { return }
                guard configuration.isEnabled else {
                    state = .disabled
                    return
                }
            } else {
                state = .connecting
            }

            do {
                try await transport.connect(configuration)
                guard generation == self.generation else {
                    // Stopped or disabled while this connect was in flight. If
                    // nothing since wants a connection, tear down the stray
                    // connection; a restart owns it otherwise.
                    if !(configuration.isEnabled && hasStarted) {
                        await transport.disconnect()
                    }
                    return
                }
                discoveryReturned = false
                state = .online
                do {
                    try await transport.discover()
                } catch {
                    Log.network.error("network discover-on-start failed: \(error)")
                }
                guard generation == self.generation, state.isOnline else { return }
                discoveryReturned = true
                return
            } catch {
                guard generation == self.generation else { return }
                attempt += 1
                if !retriesForever, attempt > retryLimit {
                    state = .failed(Log.userFriendlyErrorMessage(for: error))
                    return
                }
            }
        }
        state = .disabled
    }
}
