import Foundation
import Testing
@testable import YakamozNetwork

@Suite("NetworkClientSession")
@MainActor
struct NetworkClientSessionTests {
    private func makeConfiguration(enabled: Bool = true) -> NetworkBrokerConfiguration {
        NetworkBrokerConfiguration(
            host: "127.0.0.1",
            port: 1883,
            namespace: "gnostic",
            identity: "yakamoz",
            isEnabled: enabled
        )
    }

    private func makeSession(
        enabled: Bool = true,
        transport: FakeGnosticTransport,
        backoff: BackoffSchedule = BackoffSchedule(base: 0.01, factor: 2, cap: 1, jitter: 0),
        retryLimit: Int = 5,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { _ in }
    ) -> NetworkClientSession {
        NetworkClientSession(
            configuration: makeConfiguration(enabled: enabled),
            transport: transport,
            backoff: backoff,
            retryLimit: retryLimit,
            sleep: sleep
        )
    }

    /// Yields to the session's observation task until `condition` holds or the bounded
    /// deadline passes. Used only to observe the live event-stream glue.
    private func waitUntil(
        timeout: Duration = .seconds(2),
        _ condition: @MainActor () -> Bool
    ) async {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    @Test func holderSurvivesAnAdvertisementLossAndUsesItsStableNameAfterAProviderRestart() async throws {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        let node = UUID()
        let id = UUID()
        let runtimeID = UUID()
        func runtime(_ provider: String) -> NetworkRuntime {
            TestEntities.runtime(key: TestEntities.key(runtimeID, provider: provider), name: "Ada", nodeID: node)
        }
        func item(_ provider: String) -> NetworkTimelineRef {
            TestEntities.timeline(key: TestEntities.key(id, provider: provider), title: "Draft", runtimeInstanceID: runtimeID)
        }
        func parts(_ provider: String) -> NetworkTimelineComposition {
            session.composition(of: item(provider), in: NetworkCompositionCatalog(session.catalog))
        }
        await session.start()
        await transport.emit(.discovered(.runtime(runtime("old"))))
        await transport.emit(.discovered(.timeline(item("old"))))
        try await eventually("listed") { session.isLive(item("old").key) && session.hasCompletedDiscovery }
        session.openSession(item("old").key)
        await session.ingest(.deadvertised(item("old").key))
        #expect(parts("old").hold == nil)
        await session.ingest(.providerEvicted(providerID: "old"))
        #expect(parts("old").hold == .holder)
        #expect(parts("old").holder == String(node.uuidString.prefix(8)))
        await transport.setList(.success([item("new")]), for: "new")
        await transport.gateNextList()
        await session.ingest(.discovered(.runtime(runtime("new"))))
        let deadline = ContinuousClock.now + .seconds(5)
        while await transport.listRequests.last?.providerID != "new", ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(parts("new").hold == .checking)
        await transport.releaseList()
        try await eventually("returned") { session.currentKey(for: item("old").key) == item("new").key }
        #expect(parts("new").holder == String(node.uuidString.prefix(8)))
        #expect(parts("new").hold == nil)
        await session.stop()
    }

    @Test func restorationWaitsForTheLastList() async throws {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        let runtime = TestEntities.runtime(key: TestEntities.key(UUID()), name: "Agent")
        let timeline = TestEntities.timeline(key: TestEntities.key(UUID()), title: "Older")
        await transport.setList(.success([timeline]), for: runtime.key.providerID)
        await transport.gateNextList()
        await session.start()
        // Connect queues a catalog reset. Deliver the advertisement behind it, as on the wire.
        await transport.emit(.discovered(.runtime(runtime)))
        try await eventually("Runtime before the list") { session.isLive(runtime.key) }
        #expect(!session.hasCompletedDiscovery)
        let deadline = ContinuousClock.now + .seconds(5)
        while await transport.listRequests.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        await transport.releaseList()
        try await eventually("listed Timeline") { session.hasCompletedDiscovery && session.isLive(timeline.key) }
        await session.stop()
        #expect(!session.hasCompletedDiscovery)
    }

    @Test("Start connects once and discovers on start")
    func connectAndDiscoverOnStart() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)

        await session.start()

        #expect(session.state == .online)
        let connects = await transport.connectCount
        let discovers = await transport.discoverCount
        #expect(connects == 1)
        #expect(discovers == 1)
        let configuration = await transport.lastConfiguration
        #expect(configuration?.namespace == "gnostic")
    }

    @Test("A disabled client never connects")
    func disabledDoesNotConnect() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(enabled: false, transport: transport)

        await session.start()

        #expect(session.state == .disabled)
        let connects = await transport.connectCount
        #expect(connects == 0)
    }

    @Test("Force refresh re-sends discover while online")
    func forceRefreshResendsDiscover() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()

        await session.forceRefresh()

        #expect(session.state == .online)
        let discovers = await transport.discoverCount
        #expect(discovers == 2)
    }

    @Test("Connect failures retry with backoff until online")
    func retriesWithBackoff() async {
        let transport = FakeGnosticTransport()
        await transport.failNextConnects(2)
        let recorder = DelayRecorder()
        let backoff = BackoffSchedule(base: 1, factor: 2, cap: 30, jitter: 0)
        let session = makeSession(
            transport: transport,
            backoff: backoff,
            sleep: { recorder.record($0) }
        )

        await session.start()

        #expect(session.state == .online)
        let connects = await transport.connectCount
        #expect(connects == 3)
        #expect(recorder.durations == [.seconds(1), .seconds(2)])
    }

    @Test("The retry limit ends in a failed state")
    func retryLimitReached() async {
        let transport = FakeGnosticTransport()
        await transport.failNextConnects(10)
        let recorder = DelayRecorder()
        let session = makeSession(
            transport: transport,
            backoff: BackoffSchedule(base: 0.01, factor: 2, cap: 1, jitter: 0),
            retryLimit: 3,
            sleep: { recorder.record($0) }
        )

        await session.start()

        #expect(session.state.failureMessage != nil)
        let connects = await transport.connectCount
        #expect(connects == 4)
        #expect(recorder.durations.count == 3)
    }

    @Test("A lost connection transitions through retrying back to online", .timeLimit(.minutes(1)))
    func connectionLostReconnects() async throws {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()

        await transport.emit(.connectionLost(reason: "broker gone"))

        while await transport.discoverCount < 2 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(session.state == .online)
        #expect(await transport.connectCount == 2)
    }

    @Test("A client that was online never stops retrying", .timeLimit(.minutes(1)))
    func connectionLostRetriesPastTheLimit() async throws {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()
        await transport.failNextConnects(20)

        await transport.emit(.connectionLost(reason: "broker gone"))

        while await transport.connectCount < 22 { try await Task.sleep(for: .milliseconds(5)) }
        try await eventually("the reconnect") { session.state == .online }
    }

    @Test func `listing fills gaps without replacing newer advertisements or duplicating a Node`() async throws {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        let runtime = TestEntities.runtime(key: TestEntities.key(UUID()), name: "Agent", nodeID: UUID())
        let old = TestEntities.timeline(key: TestEntities.key(UUID()), title: "Older", runtimeInstanceID: runtime.id.objectID)
        let recent = TestEntities.timeline(key: TestEntities.key(UUID()), title: "Recent")
        await transport.setList(.success([old, recent]), for: runtime.key.providerID)
        await session.start()
        await transport.emit(.discovered(.timeline(TestEntities.timeline(key: recent.key, title: "New title"))))
        await transport.emit(.discovered(.runtime(runtime)))
        await transport.emit(.discovered(.runtime(TestEntities.runtime(key: TestEntities.key(UUID()), name: "Other"))))
        try await eventually("both Timelines and Runtimes") {
            session.catalog.timelines.count == 2 && session.catalog.runtimes.count == 2
        }
        #expect(await transport.listRequests == [runtime.provenance])
        #expect(session.catalog.timelines[recent.key]?.title == "New title")
        #expect(session.catalog.isAdvertised(recent.key))
        #expect(!session.catalog.isAdvertised(old.key))
        session.openSession(old.key)
        await session.ingest(.discovered(.timeline(old)))
        #expect(session.catalog.isAdvertised(old.key))
        #expect(session.catalog.timelines.count == 2)
        await session.ingest(.deadvertised(old.key))
        #expect(!session.catalog.isAdvertised(old.key))
        #expect(session.isLive(old.key))
        await session.ingest(.providerEvicted(providerID: old.key.providerID))
        #expect(!session.isLive(old.key))
        #expect(session.object(for: old.key) == .timeline(old))
    }

    @Test func `a listed and an advertised Timeline on different Nodes cannot share history or actions`() async throws {
        let transport = FakeGnosticTransport()
        let turns = ScriptedTurnTransport()
        let store = NetworkTimelineStore(transport: turns)
        let session = NetworkClientSession(
            configuration: makeConfiguration(), transport: transport, onTimelineConflict: store.close
        )
        let id = UUID()
        let first = TestEntities.runtime(key: TestEntities.key(UUID(), provider: "first"), name: "A", nodeID: UUID())
        let second = TestEntities.runtime(key: TestEntities.key(UUID(), provider: "second"), name: "B", nodeID: UUID())
        let a = TestEntities.timeline(key: TestEntities.key(id, provider: "first"), title: "A", runtimeInstanceID: first.key.objectID)
        let b = TestEntities.timeline(key: TestEntities.key(id, provider: "second"), title: "B", runtimeInstanceID: second.key.objectID)
        await transport.setList(.success([a]), for: "first")
        await session.start()
        await transport.emit(.discovered(.runtime(second)))
        await transport.emit(.discovered(.timeline(b)))
        try await eventually("one advertised Timeline") { session.canEditTimeline(b.key) }
        let model = store.model(for: id)
        model.draft = "For B only"
        await transport.emit(.discovered(.runtime(first)))
        try await eventually("a second Node with the same Timeline ID") { session.isLive(a.key) }
        let content = NetworkSidebarContent(catalog: session.catalog)
        #expect(content.timelines.count == 2)
        #expect(content.timelines.allSatisfy { $0.isAmbiguous })
        #expect(!session.canEditTimeline(a.key))
        #expect(!session.canEditTimeline(b.key))
        #expect(!model.sendDraft())
        #expect(store.model(for: id) !== model)

        // Even a store with an existing request cannot label it as either Node's.
        let other = NetworkTimelineStore(transport: turns)
        let pending = other.model(for: id)
        defer { other.close(id) }
        pending.send("hi")
        let turn = try #require(pending.turns.last?.id)
        try await turns.wait(for: .run(turn, prompt: "hi"))
        let request = NetworkTurnPermission(id: "a", toolCallID: "b", title: "Read", status: .pending)
        turns.emit(.init(sequence: 1, permissions: [request]), for: turn)
        try await eventually("a pending approval") { pending.turns.last?.pendingPermissions == [request] }
        #expect(other.attention(in: content).approvals.isEmpty)
        await session.ingest(.providerEvicted(providerID: "second"))
        #expect(session.canEditTimeline(a.key))
        #expect(session.catalog.ambiguousTimelineIDs.isEmpty)
        #expect(store.model(for: id).draft.isEmpty)
    }

    @Test(arguments: [false, true])
    func providerReplacementChecksStableOwner(sameNode: Bool) async throws {
        let transport = FakeGnosticTransport()
        let store = NetworkTimelineStore(transport: ScriptedTurnTransport())
        let session = NetworkClientSession(
            configuration: makeConfiguration(), transport: transport, onTimelineConflict: store.close
        )
        let id = UUID(), owner = UUID()
        let first = TestEntities.runtime(key: TestEntities.key(UUID(), provider: "first"), name: "A", nodeID: owner)
        let next = TestEntities.runtime(
            key: TestEntities.key(UUID(), provider: "next"), name: "B", nodeID: sameNode ? owner : UUID()
        )
        let a = TestEntities.timeline(key: TestEntities.key(id, provider: "first"), title: "A", runtimeInstanceID: first.key.objectID)
        let b = TestEntities.timeline(key: TestEntities.key(id, provider: "next"), title: "B", runtimeInstanceID: next.key.objectID)
        await transport.setList(.success([b]), for: "next")
        await session.start()
        // Deliver advertisements on the same stream as the initial catalog reset.
        await transport.emit(.discovered(.runtime(first)))
        await transport.emit(.discovered(.timeline(a)))
        try await eventually("initial owner") { session.isLive(a.key) }
        session.openSession(a.key)
        let original = store.model(for: id)
        original.draft = "Private to A"
        await transport.emit(.providerEvicted(providerID: "first"))
        await transport.emit(.discovered(.runtime(next)))
        try await eventually("replacement list") { session.isLive(b.key) }
        if sameNode {
            #expect(store.model(for: id) === original)
            #expect(session.currentKey(for: a.key) == b.key)
        } else {
            #expect(store.model(for: id) !== original)
            #expect(store.model(for: id).draft.isEmpty)
            #expect(session.openSessions.isEmpty)
            #expect(session.closedKeys == [a.key])
            #expect(!original.sendDraft())
        }
        await session.stop()
    }

    @Test func `a restarting Node with a new provider ID still owns its Timeline`() {
        var catalog = NetworkCatalogState()
        let nodeID = UUID(), id = UUID()
        for provider in ["before", "after"] {
            let runtime = TestEntities.runtime(key: TestEntities.key(UUID(), provider: provider), name: "A", nodeID: nodeID)
            catalog.insert(.runtime(runtime))
            catalog.insert(.timeline(TestEntities.timeline(
                key: TestEntities.key(id, provider: provider), title: "Shared", runtimeInstanceID: runtime.key.objectID
            )))
        }
        #expect(catalog.ambiguousTimelineIDs.isEmpty)
    }

    @Test func `a failed refresh warns and retains the last list until the Node answers`() async throws {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        let runtime = TestEntities.runtime(key: TestEntities.key(UUID()), name: "Agent")
        let old = TestEntities.timeline(key: TestEntities.key(UUID()), title: "Older")
        await transport.setList(.success([old]), for: runtime.key.providerID)
        await session.start()
        await transport.emit(.discovered(.runtime(runtime)))
        try await eventually("the list") { session.isLive(old.key) }
        session.openSession(old.key)
        await transport.setList(.failure(.notConnected), for: runtime.key.providerID)
        await session.forceRefresh()
        try await eventually("the warning") { session.hasIncompleteTimelineList }
        #expect(session.isLive(old.key))
        await transport.setList(.success([]), for: runtime.key.providerID)
        await session.forceRefresh()
        try await eventually("the next complete list") { !session.hasIncompleteTimelineList }
        #expect(!session.isLive(old.key))
        #expect(session.object(for: old.key) == .timeline(old))
    }

    @Test func `an evicted provider cannot overwrite the list after returning`() async throws {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        let runtime = TestEntities.runtime(key: TestEntities.key(UUID()), name: "Agent")
        let old = TestEntities.timeline(key: TestEntities.key(UUID()), title: "Older")
        let new = TestEntities.timeline(key: TestEntities.key(UUID()), title: "New")
        await transport.setList(.success([old]), for: runtime.key.providerID)
        await transport.gateNextList()
        await session.start()
        await transport.emit(.discovered(.runtime(runtime)))
        let deadline = ContinuousClock.now + .seconds(5)
        while await transport.listRequests.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(await transport.listRequests.count == 1)
        await transport.emit(.providerEvicted(providerID: runtime.key.providerID))
        await transport.setList(.success([new]), for: runtime.key.providerID)
        await transport.emit(.discovered(.runtime(runtime)))
        try await eventually("the new list") { session.isLive(new.key) }
        await transport.releaseList()
        await Task.yield()
        #expect(session.catalog.sortedTimelines == [new])
    }

    @Test("A restarted session observes events again", .timeLimit(.minutes(1)))
    func restartObservesAgain() async throws {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()
        await session.stop()
        await session.start()
        await transport.emit(.discovered(.runtime(TestEntities.runtime(key: TestEntities.key(UUID()), name: "A"))))
        try await eventually("the object") { !session.catalog.isEmpty }
    }

    @Test("An open object moves when the old Node leaves after the new one appeared")
    func openObjectFollowsNodeThatReturnedFirst() async {
        let session = makeSession(transport: FakeGnosticTransport())
        let id = UUID()
        let old = TestEntities.key(id, provider: "before")
        let new = TestEntities.key(id, provider: "after")
        await session.start()
        await session.ingest(.discovered(.runtime(TestEntities.runtime(key: old, name: "Agent"))))
        session.openSession(old)
        await session.ingest(.discovered(.runtime(TestEntities.runtime(key: new, name: "Agent"))))
        #expect(session.currentKey(for: old) == old)
        await session.ingest(.providerEvicted(providerID: "before"))
        #expect(session.currentKey(for: old) == new)
    }

    @Test("An open object follows its Node to a new provider ID")
    func openObjectFollowsRestartedNode() async {
        let session = makeSession(transport: FakeGnosticTransport())
        let id = UUID()
        let old = TestEntities.key(id, provider: "before")
        let new = TestEntities.key(id, provider: "after")
        await session.start()
        await session.ingest(.discovered(.timeline(TestEntities.timeline(key: old, title: "Chat"))))
        session.openSession(old)
        #expect(session.currentKey(for: old) == old)
        await session.ingest(.providerEvicted(providerID: "before"))
        #expect(session.currentKey(for: old) == old)
        await session.ingest(.discovered(.timeline(TestEntities.timeline(key: new, title: "Chat"))))
        #expect(session.currentKey(for: old) == new)
        #expect(Array(session.openSessions.keys) == [new])
    }

    @Test("Objects of an old connection leave the catalog", .timeLimit(.minutes(1)))
    func reconnectClearsCatalog() async throws {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()
        await transport.emit(.discovered(.runtime(TestEntities.runtime(key: TestEntities.key(UUID()), name: "A"))))
        try await eventually("the object") { !session.catalog.isEmpty }
        await session.reconnect()
        try await eventually("the reset") { session.catalog.isEmpty }
    }

    @Test("Stopping before the reconnect task runs does not connect again")
    func stopRightAfterLossStaysDisabled() async throws {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()

        await session.ingest(.connectionLost(reason: "broker gone"))
        await session.stop()
        try await Task.sleep(for: .milliseconds(100))

        #expect(session.state == .disabled)
        #expect(await transport.connectCount == 1)
    }

    @Test("Stopping while a reconnect disconnects does not connect again")
    func stopDuringReconnectStaysDisabled() async throws {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()

        let reconnecting = Task { await session.reconnect() }
        let stopping = Task { await session.stop() }
        await reconnecting.value
        await stopping.value

        #expect(session.state == .disabled)
        #expect(await transport.connectCount == 1)
    }

    @Test("Stopping empties the catalog")
    func stopEmptiesCatalog() async {
        let session = makeSession(transport: FakeGnosticTransport())
        await session.start()
        await session.ingest(.discovered(.runtime(TestEntities.runtime(key: TestEntities.key(UUID()), name: "A"))))
        #expect(!session.catalog.isEmpty)
        await session.stop()
        #expect(session.catalog.isEmpty)
    }

    @Test("Disabling via update disconnects the transport")
    func disableDisconnects() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()

        await session.update(configuration: makeConfiguration(enabled: false))

        #expect(session.state == .disabled)
        let disconnects = await transport.disconnectCount
        #expect(disconnects >= 1)
    }

    @Test("Disabling during a retry sleep leaves the client disabled")
    func disableDuringRetrySleepStaysDisabled() async {
        let transport = FakeGnosticTransport()
        let hook = MidSleepAction()
        let session = makeSession(transport: transport, sleep: hook.sleeper)
        await transport.failNextConnects(3)
        hook.action = { [weak session] in
            await session?.update(configuration: self.makeConfiguration(enabled: false))
        }

        await session.start()

        // The first connect failed, the retry slept, and the disable landed inside
        // that sleep: the loop must not attempt a second connect afterwards.
        #expect(session.state == .disabled)
        let connects = await transport.connectCount
        #expect(connects == 1)
        let disconnects = await transport.disconnectCount
        #expect(disconnects == 1)
    }

    @Test("Enabling via update connects an already-started client")
    func enableConnects() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(enabled: false, transport: transport)
        await session.start()
        #expect(session.state == .disabled)

        await session.update(configuration: makeConfiguration(enabled: true))

        #expect(session.state == .online)
        let connects = await transport.connectCount
        #expect(connects == 1)
    }

    @Test("A field edit while connected is held until reconnect applies it")
    func fieldEditHeldUntilReconnect() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()
        var edited = makeConfiguration()
        edited.host = "10.0.0.2"

        await session.update(configuration: edited)

        #expect(session.needsReconnect)
        #expect(await transport.connectCount == 1)

        await session.reconnect()

        #expect(!session.needsReconnect)
        #expect(session.state == .online)
        #expect(await transport.connectCount == 2)
        #expect(await transport.lastConfiguration?.host == "10.0.0.2")
    }

    @Test("Reconnect recovers from the failed state")
    func reconnectRecoversFromFailure() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport, retryLimit: 0)
        await transport.failNextConnects(1)
        await session.start()
        #expect(session.state.failureMessage != nil)

        await session.reconnect()

        #expect(session.state == .online)
    }

    @Test("Object lookup falls back to the open-session snapshot")
    func objectLookupFallsBackToOpenSession() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()
        let key = TestEntities.key(UUID())
        await session.ingest(.discovered(.timeline(TestEntities.timeline(key: key, title: "T"))))
        session.openSession(key)
        #expect(session.isLive(key))

        await session.ingest(.providerEvicted(providerID: key.providerID))

        #expect(!session.isLive(key))
        #expect(session.object(for: key)?.sortName == "T")
    }

    @Test("Catalog events are ingested from the transport")
    func ingestsCatalogEvents() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()
        let key = TestEntities.key(UUID())

        await session.ingest(.discovered(.runtime(TestEntities.runtime(key: key, name: "Ada"))))
        await session.ingest(.deadvertised(key))

        #expect(session.catalog.runtimes[key] == nil)
    }

    @Test("Advertise and deadvertise arrive through the live event stream")
    func observesEventStream() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()
        let key = TestEntities.key(UUID())

        await transport.emit(.discovered(.runtime(TestEntities.runtime(key: key, name: "Ada"))))
        await waitUntil { session.catalog.runtimes[key] != nil }
        #expect(session.catalog.runtimes[key] != nil)

        await transport.emit(.deadvertised(key))
        await waitUntil { session.catalog.runtimes[key] == nil }
        #expect(session.catalog.runtimes[key] == nil)
    }

    @Test("An open session is retained after the object is deadvertised")
    func openSessionRetainedAfterDeadvertise() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()
        let key = TestEntities.key(UUID())
        await session.ingest(.discovered(.runtime(TestEntities.runtime(key: key, name: "Ada"))))

        session.openSession(key)
        await session.ingest(.deadvertised(key))

        #expect(session.catalog.runtimes[key] == nil)
        #expect(session.openSessions[key] != nil)

        session.closeSession(key)
        #expect(session.openSessions[key] == nil)
    }

    @Test("Stop disconnects the transport and disables the session")
    func stopDisconnects() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()

        await session.stop()

        #expect(session.state == .disabled)
        let disconnects = await transport.disconnectCount
        #expect(disconnects == 1)
    }

    @Test("Start after stop re-observes and reconnects")
    func startAfterStopReconnects() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()
        await session.stop()
        #expect(session.state == .disabled)

        await session.start()

        #expect(session.state == .online)
        let connects = await transport.connectCount
        #expect(connects == 2)
    }

    @Test("Stop during an in-flight connect does not resurrect the session")
    func stopDuringConnectStaysDisabled() async {
        let transport = FakeGnosticTransport()
        await transport.gateNextConnect()
        let session = makeSession(transport: transport)

        let startTask = Task { await session.start() }
        var connects = await transport.connectCount
        while connects == 0 {
            try? await Task.sleep(for: .milliseconds(1))
            connects = await transport.connectCount
        }

        await session.stop()
        await transport.releaseConnect()
        await startTask.value

        #expect(session.state == .disabled)
        let totalConnects = await transport.connectCount
        #expect(totalConnects == 1)
        let disconnects = await transport.disconnectCount
        #expect(disconnects == 2)
    }

    @Test("A connection-lost event after stop does not reconnect")
    func connectionLostAfterStopStaysDisabled() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()
        await session.stop()
        #expect(session.state == .disabled)

        await session.ingest(.connectionLost(reason: "broker gone"))

        #expect(session.state == .disabled)
        let connects = await transport.connectCount
        #expect(connects == 1)
    }

    @Test func `commands follow the connection and the Timeline's own Runtime`() async throws {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        let runtime = TestEntities.runtime(key: TestEntities.key(UUID()), name: "Agent")
        let timeline = TestEntities.timeline(key: TestEntities.key(UUID()), title: "A", runtimeInstanceID: runtime.id.objectID)
        #expect(!session.canCreateTimeline)
        #expect(!session.canReconnect)
        await session.start()
        await transport.emit(.discovered(.timeline(timeline)))
        try await eventually("the Timeline") { session.isLive(timeline.key) }
        #expect(!session.canCreateTimeline)
        #expect(!session.canEditTimeline(timeline.key))
        await transport.emit(.discovered(.runtime(runtime)))
        try await eventually("the Runtime") { session.canCreateTimeline }
        #expect(session.canEditTimeline(timeline.key))
        await session.update(configuration: makeConfiguration(host: "other"))
        #expect(session.canReconnect)
        await session.ingest(.providerEvicted(providerID: runtime.key.providerID))
        #expect(!session.canCreateTimeline)
        #expect(!session.canEditTimeline(timeline.key))
    }

    @Test("Only a live, compatible Runtime can get a new Timeline")
    func usableRuntimes() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()
        await session.ingest(.discovered(.runtime(TestEntities.runtime(key: TestEntities.key(UUID()), name: "Old", compatible: false))))
        #expect(session.usableRuntimes.isEmpty)
        await session.ingest(.discovered(.runtime(TestEntities.runtime(key: TestEntities.key(UUID()), name: "New"))))
        #expect(session.usableRuntimes.map(\.name) == ["New"])
    }

    @Test func `an offline Timeline keeps the last title that its Node advertised`() async {
        let session = makeSession(transport: FakeGnosticTransport())
        await session.start()
        let key = TestEntities.key(UUID())
        await session.ingest(.discovered(.timeline(TestEntities.timeline(key: key, title: "Draft"))))
        session.openSession(key)
        await session.ingest(.discovered(.timeline(TestEntities.timeline(key: key, title: "Release plan"))))
        await session.ingest(.providerEvicted(providerID: key.providerID))
        #expect(session.object(for: key)?.sortName == "Release plan")
    }

    // MARK: - Held edits

    private func makeConfiguration(host: String) -> NetworkBrokerConfiguration {
        var configuration = makeConfiguration()
        configuration.host = host
        return configuration
    }

    @Test func `a retry uses the settings of its connection and not a half-typed edit`() async {
        let transport = FakeGnosticTransport()
        await transport.failNextConnects(1)
        let hook = MidSleepAction()
        let session = makeSession(transport: transport, sleep: hook.sleeper)
        hook.action = { [weak session] in await session?.update(configuration: self.makeConfiguration(host: "10.0")) }

        await session.start()

        #expect(session.state == .online)
        #expect(await transport.connectCount == 2)
        #expect(await transport.lastConfiguration?.host == "127.0.0.1")
        #expect(session.configuration.host == "127.0.0.1")
        #expect(session.needsReconnect)

        await session.update(configuration: makeConfiguration(host: "10.0.0.2"))
        await session.reconnect()
        #expect(await transport.lastConfiguration?.host == "10.0.0.2")
        #expect(!session.needsReconnect)
    }

    @Test func `an edit that is taken back needs no reconnect`() async {
        let session = makeSession(transport: FakeGnosticTransport())
        await session.start()
        await session.update(configuration: makeConfiguration(host: "10.0.0.2"))
        #expect(session.needsReconnect)
        await session.update(configuration: makeConfiguration())
        #expect(!session.needsReconnect)
    }

    @Test func `a held edit applies when the session starts again`() async {
        let transport = FakeGnosticTransport()
        let session = makeSession(transport: transport)
        await session.start()
        await session.update(configuration: makeConfiguration(host: "10.0.0.2"))
        await session.stop()
        await session.start()
        #expect(await transport.lastConfiguration?.host == "10.0.0.2")
        #expect(!session.needsReconnect)
    }

    // MARK: - Another network

    /// Opens a Runtime, edits the settings, and connects again.
    private func openObjects(after edit: (inout NetworkBrokerConfiguration) -> Void) async -> Int {
        let session = makeSession(transport: FakeGnosticTransport())
        await session.start()
        let key = TestEntities.key(UUID())
        await session.ingest(.discovered(.runtime(TestEntities.runtime(key: key, name: "Ada"))))
        session.openSession(key)
        var configuration = makeConfiguration()
        edit(&configuration)
        await session.update(configuration: configuration)
        #expect(session.openSessions.count == 1)
        await session.reconnect()
        // What a view does when the connection state changes.
        session.openSession(key)
        return session.openSessions.count
    }

    @Test func `another broker or namespace drops the open objects of the old network`() async {
        #expect(await openObjects { $0.host = "10.0.0.2" } == 0)
        #expect(await openObjects { $0.port = 1884 } == 0)
        #expect(await openObjects { $0.namespace = "team" } == 0)
    }

    @Test func `changing transport clears shared Timeline state even at the same address`() async throws {
        let transport = FakeGnosticTransport()
        let turns = ScriptedTurnTransport()
        let store = NetworkTimelineStore(transport: turns)
        let session = NetworkClientSession(
            configuration: makeConfiguration(), transport: transport, onNetworkChange: store.reset
        )
        await session.start()
        let key = TestEntities.key(UUID())
        let timeline = TestEntities.timeline(key: key, title: "Private")
        await transport.emit(.discovered(.timeline(timeline)))
        try await eventually("the original Timeline") { session.isLive(key) }
        session.openSession(key)
        let old = store.model(for: key.objectID)
        old.draft = "private draft"
        old.send("hi")
        let turn = try #require(old.turns.last?.id)
        try await turns.wait(for: .run(turn, prompt: "hi"))
        let request = NetworkTurnPermission(id: "one", toolCallID: "tool", title: "Read", status: .pending)
        turns.emit(.init(sequence: 1, permissions: [request]), for: turn)
        try await eventually("the request") { old.turns.last?.pendingPermissions == [request] }

        await session.reconnect()
        #expect(store.model(for: key.objectID) === old)
        #expect(session.closedKeys.isEmpty)
        var other = makeConfiguration()
        other.transport = .zenoh
        await session.update(configuration: other)
        #expect(store.model(for: key.objectID) === old)
        await session.reconnect()
        await transport.emit(.discovered(.timeline(timeline)))
        try await eventually("the same ID on another network") { session.isLive(key) }
        #expect(session.closedKeys == [key])
        #expect(session.openSessions.isEmpty)
        let replacement = store.model(for: key.objectID)
        #expect(replacement !== old)
        #expect(replacement.draft.isEmpty)
        #expect(replacement.turns.isEmpty)
        #expect(store.attention(in: NetworkSidebarContent(catalog: session.catalog)).approvals.isEmpty)
        // An action that still holds the old model must not send anything to the new Node.
        #expect(!old.sendDraft())
        await old.answer(request, in: turn, approved: true)
        await old.cancel(turn)
        #expect(!turns.calls.contains(.answer(request.id, approved: true)))
        #expect(!turns.calls.contains(.cancel(turn)))
    }

    @Test func `the same network keeps the open objects`() async {
        #expect(await openObjects { _ in } == 1)
        #expect(await openObjects { $0.username = "operator" } == 1)
    }

    @Test func `the open objects survive a broker that was typed and taken back while off`() async {
        let session = makeSession(transport: FakeGnosticTransport())
        await session.start()
        let key = TestEntities.key(UUID())
        await session.ingest(.discovered(.runtime(TestEntities.runtime(key: key, name: "Ada"))))
        session.openSession(key)
        var off = makeConfiguration(enabled: false)
        off.host = "10"
        await session.update(configuration: off)
        await session.update(configuration: makeConfiguration())
        #expect(session.state == .online)
        #expect(session.openSessions.count == 1)
    }

    // MARK: - Close with more than one window

    @Test func `Close reaches every window that shows the Timeline`() async {
        let session = makeSession(transport: FakeGnosticTransport())
        await session.start()
        let id = UUID()
        let (old, new) = (TestEntities.key(id, provider: "before"), TestEntities.key(id, provider: "after"))
        await session.ingest(.discovered(.timeline(TestEntities.timeline(key: old, title: "Chat"))))
        session.openSession(old)
        // A restarted Node is not a Close.
        await session.ingest(.providerEvicted(providerID: "before"))
        await session.ingest(.discovered(.timeline(TestEntities.timeline(key: new, title: "Chat"))))
        #expect(session.closedKeys.isEmpty)

        session.closeSession(new)

        #expect(NetworkSidebarSelection.timeline(new).isClosed(by: session.closedKeys))
        #expect(!NetworkSidebarSelection.timeline(TestEntities.key(UUID())).isClosed(by: session.closedKeys))
    }

    @Test func `a window leaves a Timeline under each provider, but only the closed Runtime`() {
        let id = UUID()
        let closed = [TestEntities.key(id, provider: "a")]
        let other = TestEntities.key(id, provider: "b")
        // The windows share one model for each Timeline ID.
        #expect(NetworkSidebarSelection.timeline(other).isClosed(by: closed))
        #expect(!NetworkSidebarSelection.runtime(other).isClosed(by: closed))
        #expect(!NetworkSidebarSelection.workspace(other).isClosed(by: closed))
        #expect(NetworkSidebarSelection.runtime(closed[0]).isClosed(by: closed))
    }
}
