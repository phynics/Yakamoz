import Foundation
import Observation

/// Only user-selected local paths are saved. Configuration, journals and credentials
/// stay with the separate Gnostic installation.
public struct MacServiceFiles: Codable, Equatable, Sendable {
    public var executable: URL?
    public var manifest: URL?
    public var stateFolder: URL?

    public init(executable: URL? = nil, manifest: URL? = nil, stateFolder: URL? = nil) {
        self.executable = executable
        self.manifest = manifest
        self.stateFolder = stateFolder
    }

    public var isComplete: Bool { executable != nil && manifest != nil && stateFolder != nil }
}

struct MacServiceNode: Sendable {
    let id: UUID
    let network: NetworkBrokerConfiguration

    @MainActor func providers(in session: NetworkClientSession) -> Set<String> {
        guard session.state.isOnline, network.isSameNetwork(as: session.configuration) else { return [] }
        let catalog = session.catalog
        var ids = Set(catalog.runtimes.values.filter { $0.provenance.nodeID == id }.map(\.key.providerID))
        for timeline in catalog.timelines.values where timeline.provenance.nodeID == id && catalog.isAdvertised(timeline.key) {
            ids.insert(timeline.key.providerID)
        }
        return ids
    }
}

enum MacServiceEvent: Sendable {
    case advertised, exited(Int32)
}

/// One instance for the whole app. Closing a window has no effect on this service.
/// There is deliberately no persisted process ID or way to adopt an existing Node.
@MainActor @Observable
public final class MacService {
    public enum Failure: Error, Equatable, Sendable {
        case executable, manifest, stateFolder, inUse, alreadyVisible, launch, exited(Int32)
    }

    public enum Status: Equatable, Sendable {
        case off, checking, starting, serving, ready, stopping, failed(Failure)
    }

    typealias Stop = @MainActor () -> Void
    typealias Launch = @MainActor (MacServiceFiles, @escaping @MainActor @Sendable (MacServiceEvent) -> Void) throws -> Stop
    typealias Inspect = @Sendable (MacServiceFiles) throws -> MacServiceNode

    private let defaults: UserDefaults
    private let session: NetworkClientSession
    private let inspect: Inspect
    private let launch: Launch
    private var selected: MacServiceFiles
    public private(set) var isEnabled: Bool
    private var phase: Status = .off
    private var node: MacServiceNode?
    @ObservationIgnored private var stopChild: Stop?
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var quitting = false

    public var files: MacServiceFiles {
        get { selected }
        set {
            guard !isEnabled, phase == .off else { return }
            selected = newValue
            defaults.set(try? JSONEncoder().encode(selected), forKey: "macService.files")
        }
    }

    public var status: Status {
        guard phase == .serving, let node else { return phase }
        return node.providers(in: session).count == 1 ? .ready : .serving
    }

    public convenience init(defaults: UserDefaults, session: NetworkClientSession) {
        self.init(defaults: defaults, session: session, inspect: MacServiceProcess.inspect, launch: MacServiceProcess.start)
    }

    init(defaults: UserDefaults, session: NetworkClientSession, inspect: @escaping Inspect, launch: @escaping Launch) {
        self.defaults = defaults
        self.session = session
        self.inspect = inspect
        self.launch = launch
        selected = defaults.data(forKey: "macService.files").flatMap {
            try? JSONDecoder().decode(MacServiceFiles.self, from: $0)
        } ?? .init()
        isEnabled = defaults.bool(forKey: "macService.enabled")
    }

    public func setEnabled(_ enabled: Bool) {
        guard !quitting, enabled != isEnabled, phase != .stopping else { return }
        isEnabled = enabled
        defaults.set(enabled, forKey: "macService.enabled")
        if enabled { startIfEnabled() } else { stop() }
    }

    public func startIfEnabled() {
        guard isEnabled, phase == .off, !quitting else { return }
        phase = .checking
        attempt += 1
        Task { [weak self, attempt, selected, inspect] in
            let result = await Task.detached(priority: .utility) { Result { try inspect(selected) } }.value
            guard let self, self.attempt == attempt, self.phase == .checking else { return }
            do {
                let node = try result.get()
                guard node.providers(in: self.session).isEmpty else { throw Failure.alreadyVisible }
                self.node = node
                self.phase = .starting
                self.stopChild = try self.launch(selected) { [weak self] event in
                    self?.receive(event, attempt: attempt)
                }
            } catch {
                self.phase = .failed(error as? Failure ?? .launch)
            }
        }
    }

    public func retry() {
        guard case .failed = phase, isEnabled, !quitting else { return }
        phase = .off
        startIfEnabled()
    }

    /// A normal quit stops our child and leaves the opt-in for the next launch.
    public func shutdown() {
        quitting = true
        stop()
    }

    private func stop() {
        guard phase != .stopping else { return }
        if let stopChild {
            phase = .stopping
            stopChild()
        } else {
            attempt += 1
            phase = .off
        }
    }

    private func receive(_ event: MacServiceEvent, attempt: Int) {
        guard self.attempt == attempt else { return }
        switch event {
        case .advertised:
            if phase == .starting { phase = .serving }
        case let .exited(code):
            self.attempt += 1
            stopChild = nil
            node = nil
            phase = phase == .stopping ? .off : .failed(.exited(code))
        }
    }
}
