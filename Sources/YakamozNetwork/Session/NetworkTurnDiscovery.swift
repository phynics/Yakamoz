import Foundation
import Observation

/// A signal to check history. Neither the channel nor its payload establishes ownership or permission.
public struct NetworkTurnHint: Sendable {
    let providerID: String?
    let timelineID: UUID?

    init?(_ event: NetworkWireEvent) {
        guard event.kind == "channel", event.channelID == "me.atkn.gnostic.turn.update" else { return nil }
        providerID = event.sourceID
        // Raw events can end in the middle of JSON. The layout is best effort.
        if let marker = event.payload.range(of: "\"timelineID\":\"") {
            timelineID = UUID(uuidString: String(event.payload[marker.upperBound...].prefix(36)))
        } else {
            timelineID = nil
        }
    }
}

public protocol NetworkTurnDiscoveryTransport: Sendable {
    func runningTurnCount(providerID: String) async throws -> Int
    func runningTurn(on key: NetworkObjectKey) async throws -> NetworkHistoryEntry?
    func turnHints() async throws -> AsyncStream<NetworkTurnHint>
}

public enum NetworkAttentionCoverage: Equatable, Sendable {
    case unavailable, checking, incomplete, complete
}

/// One independent queue per Node. Event bursts never start a second scan on the same Node.
@MainActor @Observable
public final class NetworkTurnDiscovery {
    public private(set) var coverage: NetworkAttentionCoverage = .unavailable

    @MainActor private final class Watch {
        var status: NetworkAttentionCoverage = .checking
        var scan: Task<Void, Never>?
        var timer: Task<Void, Never>?
        var full = false
        var pending = Set<UUID>()
        var recent: [UUID: ContinuousClock.Instant] = [:]
        var lastFallback: ContinuousClock.Instant?
        var failedAttempts = 0
        var deferred = Set<NetworkObjectKey>()

        func cancel() {
            scan?.cancel()
            timer?.cancel()
        }
    }

    // Ask the session to retry a failed list or fetch missing Timelines on the
    // next timed check. A list result itself must never start a retry loop.
    @ObservationIgnored var onRecheck: ((String, Bool) -> Void)?

    private let transport: any NetworkTurnDiscoveryTransport
    private let timelines: NetworkTimelineStore
    private let interval: Duration
    @ObservationIgnored private var catalog = NetworkCatalogState()
    @ObservationIgnored private var watches: [String: Watch] = [:]
    @ObservationIgnored private var unavailable = Set<String>()
    @ObservationIgnored private var listener: Task<Void, Never>?

    public init(transport: any NetworkTurnDiscoveryTransport, timelines: NetworkTimelineStore, interval: Duration = .seconds(15)) {
        self.transport = transport
        self.timelines = timelines
        self.interval = interval
    }

    func reset() {
        listener?.cancel()
        listener = nil
        for watch in watches.values { watch.cancel() }
        timelines.suspendPermissions(for: Set(catalog.timelines.keys.map(\.objectID))) { [weak self] in self?.refresh() }
        watches.removeAll()
        unavailable.removeAll()
        catalog = NetworkCatalogState()
        coverage = .unavailable
    }

    func update(_ next: NetworkCatalogState) {
        let runtimes = next.runtimes.values.filter(\.compatibility.isCompatible)
        let providers = Set(runtimes.map(\.key.providerID))
        // Zenoh can retain both advertisements for tens of seconds on a restart.
        // Block the old action as soon as the replacement Runtime appears.
        var byNode: [UUID: Set<String>] = [:]
        for runtime in runtimes {
            if let node = runtime.provenance.nodeID {
                byNode[node, default: []].insert(runtime.key.providerID)
            }
        }
        let previous = Set(catalog.runtimes.values.map(\.key.providerID))
        var superseded = unavailable.intersection(providers)
        for owners in byNode.values {
            if owners.count == 1 {
                superseded.subtract(owners)
            } else {
                // New provider IDs arrive before eviction of the old ones. Read
                // only the replacement, with provider-scoped history and replay.
                let arriving = owners.subtracting(previous)
                if !arriving.isEmpty { superseded.formUnion(owners.intersection(previous)) }
            }
        }
        unavailable = superseded
        let active = providers.subtracting(unavailable)
        for id in Set(watches.keys).subtracting(active) {
            watches.removeValue(forKey: id)?.cancel()
            let ids = Set(catalog.timelines.keys.filter { $0.providerID == id }.map(\.objectID))
            timelines.suspendPermissions(for: ids) { [weak self] in self?.refresh() }
        }
        catalog = next
        for provider in active where watches[provider] == nil {
            let watch = Watch()
            watches[provider] = watch
            requestScan(provider, watch)
        }
        if !active.isEmpty && listener == nil {
            listener = Task { [weak self, transport] in
                guard let stream = try? await transport.turnHints() else { return }
                for await hint in stream {
                    guard !Task.isCancelled, let self else { return }
                    self.receive(hint)
                }
            }
        }
        report()
    }

    func refresh(_ provider: String? = nil) {
        for (id, watch) in watches where provider == nil || provider == id {
            requestScan(id, watch)
        }
    }

    private func report() {
        if !unavailable.isEmpty || !catalog.ambiguousTimelineIDs.isEmpty || watches.values.contains(where: { $0.status == .incomplete }) {
            coverage = .incomplete
        } else if watches.isEmpty {
            coverage = .unavailable
        } else if watches.values.contains(where: { $0.status == .checking }) {
            coverage = .checking
        } else {
            coverage = .complete
        }
    }

    private func receive(_ hint: NetworkTurnHint) {
        let now = ContinuousClock.now
        // A forwarding Node can repeat the owner's event under its own ID.
        if let id = hint.timelineID,
           let provider = catalog.timelines.keys.first(where: { $0.objectID == id && watches[$0.providerID] != nil })?.providerID,
           let watch = watches[provider] {
            guard !timelines.isFollowing(id), !watch.pending.contains(id),
                  watch.recent[id].map({ $0.duration(to: now) >= .seconds(1) }) ?? true else { return }
            watch.recent[id] = now
            watch.pending.insert(id)
            drain(provider, watch)
        } else {
            let source = hint.providerID.flatMap { watches[$0] == nil ? nil : $0 }
            for (id, watch) in watches where source == nil || id == source {
                guard watch.lastFallback.map({ $0.duration(to: now) >= interval }) ?? true else { continue }
                watch.lastFallback = now
                requestScan(id, watch)
            }
        }
    }

    private func requestScan(_ provider: String, _ watch: Watch) {
        watch.full = true
        drain(provider, watch)
    }

    private func drain(_ provider: String, _ watch: Watch) {
        guard watch.scan == nil else { return }
        watch.scan = Task { [weak self, weak watch] in
            guard let self, let watch else { return }
            defer { watch.scan = nil }
            while !Task.isCancelled && (watch.full || !watch.pending.isEmpty) {
                let full = watch.full
                watch.full = false
                let hints = watch.pending
                watch.pending.removeAll()
                let result = await self.check(provider, watch: watch, hints: hints, full: full)
                let ok = result == .complete
                guard !Task.isCancelled, self.watches[provider] === watch else { return }
                if full || !ok {
                    watch.status = ok ? .complete : .incomplete
                    self.report()
                }
                if full {
                    watch.recent = watch.recent.filter { $0.value.duration(to: .now) < .seconds(1) }
                    watch.failedAttempts = ok ? 0 : min(watch.failedAttempts + 1, 3)
                    let delay = ok ? self.interval : min(self.interval, .seconds(2 << watch.failedAttempts))
                    watch.timer?.cancel()
                    watch.timer = Task { [weak self, weak watch] in
                        do { try await Task.sleep(for: delay) } catch { return }
                        guard let self, let watch, self.watches[provider] === watch else { return }
                        self.onRecheck?(provider, result == .missing)
                        self.requestScan(provider, watch)
                    }
                }
            }
        }
    }

    private enum ScanResult { case complete, missing, failed }

    private func check(_ provider: String, watch: Watch, hints: Set<UUID>, full: Bool) async -> ScanResult {
        let count: Int
        if full {
            do { count = try await transport.runningTurnCount(providerID: provider) }
            catch { return .failed }
            guard !Task.isCancelled else { return .failed }
            if count == 0 { return .complete }
        } else {
            count = hints.count
        }
        let conflicts = catalog.ambiguousTimelineIDs
        let keys = catalog.timelines.values.compactMap { timeline -> NetworkObjectKey? in
            let key = timeline.key
            guard key.providerID == provider, timeline.compatibility.isCompatible,
                  !conflicts.contains(key.objectID), full || hints.contains(key.objectID) else { return nil }
            return key
        }
        let advertised = keys.filter { catalog.isAdvertised($0) }
        let candidates = advertised + keys.filter { !catalog.isAdvertised($0) }
        let ordered = candidates.filter { !watch.deferred.contains($0) } + candidates.filter { watch.deferred.contains($0) }
        var found = 0
        var failed = false
        for offset in stride(from: 0, to: ordered.count, by: 4) {
            guard !Task.isCancelled else { return .failed }
            let batch = ordered[offset...].prefix(4)
            var failures = 0
            await withTaskGroup(of: (NetworkObjectKey, NetworkHistoryEntry?, Bool).self) { group in
                for key in batch {
                    group.addTask { [transport] in
                        do { return (key, try await transport.runningTurn(on: key), false) }
                        catch { return (key, nil, true) }
                    }
                }
                for await (key, entry, error) in group {
                    if error {
                        failed = true
                        failures += 1
                    }
                    guard !Task.isCancelled, let entry, entry.turnIsRunning,
                          catalog.timelines[key]?.compatibility.isCompatible == true,
                          !catalog.ambiguousTimelineIDs.contains(key.objectID) else { continue }
                    found += 1
                    timelines.model(for: key.objectID).observeRunning(entry, providerID: provider)
                }
            }
            // Avoid spending a timeout on every batch while a Node is down.
            if failures == batch.count {
                watch.deferred.formUnion(batch)
                if watch.deferred.isSuperset(of: keys) { watch.deferred.removeAll() }
                return full && found < count ? .missing : .failed
            }
            watch.deferred.subtract(batch)
            if full && found >= count { break }
        }
        if full && found < count { return .missing }
        return failed ? .failed : .complete
    }
}

/// Share the four read slots between discovery, initial replay and gap recovery.
/// A waiter inherits a released slot. Cancelled operations give it back before
/// making a call, even when cancellation happened while they were queued.
@MainActor
final class NetworkDiscoveryReads {
    private var active: [String: Int] = [:]
    private var waiting: [String: [CheckedContinuation<Void, Never>]] = [:]

    func read<Value>(on provider: String?, _ operation: () async throws -> Value) async throws -> Value {
        guard let provider else { return try await operation() }
        if active[provider, default: 0] < 4 {
            active[provider, default: 0] += 1
        } else {
            await withCheckedContinuation { waiting[provider, default: []].append($0) }
        }
        defer {
            if waiting[provider]?.isEmpty == false {
                waiting[provider]?.removeFirst().resume()
                if waiting[provider]?.isEmpty == true { waiting[provider] = nil }
            } else {
                active[provider, default: 1] -= 1
                if active[provider] == 0 { active[provider] = nil }
            }
        }
        try Task.checkCancellation()
        return try await operation()
    }
}
