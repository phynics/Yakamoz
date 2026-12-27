import Foundation
import Testing
@testable import YakamozNetwork

@Suite("This Mac")
@MainActor
struct MacServiceTests {
    private let defaults = TestDefaults.make()
    private let transport = FakeGnosticTransport()
    private let session: NetworkClientSession

    init() {
        session = NetworkClientSession(configuration: HarnessNode.configuration(), transport: transport)
    }
    private let id = UUID()

    @MainActor private final class Launcher {
        var events: [@MainActor @Sendable (MacServiceEvent) -> Void] = []
        var stops = 0
        var fails = false

        func start(_ files: MacServiceFiles, receive: @escaping @MainActor @Sendable (MacServiceEvent) -> Void) throws -> MacService.Stop {
            if fails { throw CocoaError(.executableNotLoadable) }
            events.append(receive)
            return { self.stops += 1 }
        }
    }

    private func service(_ launcher: Launcher) -> MacService {
        let node = MacServiceNode(id: id, network: session.configuration)
        return MacService(defaults: defaults, session: session, inspect: { _ in node }, launch: launcher.start)
    }

    private func advertise(_ id: UUID, from provider: String = "this") async throws {
        let runtime = TestEntities.runtime(key: TestEntities.key(UUID(), provider: provider), name: "Agent", nodeID: id)
        await transport.emit(.discovered(.runtime(runtime)))
        try await eventually("runtime delivered") { session.isLive(runtime.key) }
    }

    @Test func disabledStartupAndRepeatedEnable() async throws {
        let launcher = Launcher()
        let mac = service(launcher)
        mac.startIfEnabled()
        #expect(mac.status == .off)
        #expect(launcher.events.isEmpty)
        mac.setEnabled(true)
        mac.setEnabled(true)
        mac.startIfEnabled()
        try await eventually("one launch") { mac.status == .starting }
        #expect(launcher.events.count == 1)
        mac.setEnabled(false)
        mac.setEnabled(true)
        #expect(mac.status == .stopping)
        launcher.events[0](.advertised)
        #expect(mac.status == .stopping)
        launcher.events[0](.exited(0))
        #expect(!mac.isEnabled)
        #expect(mac.status == .off)
        #expect(launcher.stops == 1)
        #expect(!service(launcher).isEnabled)
    }

    @Test func readyRequiresChildAndMatchingDiscoveryAndTracksLaterLoss() async throws {
        await session.start()
        let launcher = Launcher()
        let mac = service(launcher)
        mac.setEnabled(true)
        try await eventually("launch") { mac.status == .starting }
        try await advertise(id)
        #expect(mac.status == .starting)
        launcher.events[0](.advertised)
        #expect(mac.status == .ready)
        try await advertise(id, from: "duplicate")
        #expect(mac.status == .serving)
        await session.ingest(.providerEvicted(providerID: "duplicate"))
        #expect(mac.status == .ready)
        await session.ingest(.providerEvicted(providerID: "this"))
        try await advertise(UUID())
        #expect(mac.status == .serving)
        mac.shutdown()
        #expect(launcher.stops == 1)
        await session.stop()
    }

    @Test func failsClosedForAnAlreadyDiscoveredNode() async throws {
        await session.start()
        try await advertise(id)
        let launcher = Launcher()
        let mac = service(launcher)
        mac.setEnabled(true)
        try await eventually("discovery conflict") { mac.status == .failed(.alreadyVisible) }
        mac.setEnabled(false)
        #expect(launcher.events.isEmpty)
        #expect(launcher.stops == 0)
        await session.stop()
    }

    @Test func explicitRetryAfterLaunchFailureAndExitIgnoresOldEvents() async throws {
        let launcher = Launcher()
        launcher.fails = true
        let mac = service(launcher)
        mac.setEnabled(true)
        try await eventually("launch failed") { mac.status == .failed(.launch) }
        launcher.fails = false
        mac.retry()
        try await eventually("start") { mac.status == .starting }
        launcher.events[0](.exited(4))
        #expect(mac.status == .failed(.exited(4)))
        mac.retry()
        try await eventually("second launch") { launcher.events.count == 2 }
        launcher.events[0](.advertised)
        launcher.events[0](.exited(0))
        #expect(mac.status == .starting)
        mac.shutdown()
        launcher.events[1](.exited(0))
        #expect(launcher.stops == 1)
        let reopened = service(launcher)
        reopened.startIfEnabled()
        try await eventually("launch after quit") { launcher.events.count == 3 }
        reopened.setEnabled(false)
        launcher.events[2](.exited(0))
        #expect(launcher.stops == 2)
    }

    @Test func disablingDuringChecksCancelsTheLaunch() async throws {
        let launcher = Launcher()
        let mac = service(launcher)
        mac.setEnabled(true)
        mac.setEnabled(false)
        mac.setEnabled(true)
        try await eventually("new attempt only") { mac.status == .starting }
        #expect(launcher.events.count == 1)
        mac.shutdown()
    }

    @Test func invalidFilesNeverLaunchAndSelectionsSurviveRelaunch() async throws {
        let mac = MacService(defaults: defaults, session: session)
        let invalid = URL(fileURLWithPath: temporarySuiteName())
        mac.files = .init(executable: invalid, manifest: invalid, stateFolder: invalid)
        mac.setEnabled(true)
        try await eventually("missing executable") { mac.status == .failed(.executable) }
        let original = mac.files
        mac.files = .init()
        #expect(mac.files == original)
        mac.setEnabled(false)
        let reopened = MacService(defaults: defaults, session: session)
        #expect(reopened.files == original)
        #expect(!reopened.isEnabled)
    }
}
