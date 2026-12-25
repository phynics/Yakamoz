import Foundation
import Testing
@testable import YakamozNetwork

/// Starts and stops its own broker, so it needs no Node.
@Suite("Live connection", .serialized, .timeLimit(.minutes(1)), .enabled(if: HarnessNode.mosquitto != nil))
@MainActor
struct ConnectionLiveTests {
    /// Its own port for each test, so that no other broker can answer.
    private let port: Int

    init() throws {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let result = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                // The system chooses a free port, because the address asks for port 0.
                bind(descriptor, $0, length) == 0 && getsockname(descriptor, $0, &length) == 0
            }
        }
        try #require(result)
        port = Int(UInt16(bigEndian: address.sin_port))
    }

    private func startBroker(arguments: [String]? = nil) async throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: try #require(HarnessNode.mosquitto))
        process.arguments = arguments ?? ["-p", "\(port)"]
        process.standardError = FileHandle.nullDevice
        try process.run()
        try await Task.sleep(for: .milliseconds(500))
        try #require(process.isRunning, "The broker did not start.")
        return process
    }

    @Test func `the newest of two connects at the same time wins`() async throws {
        let broker = try await startBroker()
        defer { broker.terminate() }
        let configuration = NetworkBrokerConfiguration(
            host: "127.0.0.1", port: port, namespace: "lifecycle", identity: "yakamoz", isEnabled: true
        )
        let transport = LiveGnosticClientTransport()
        // An open session makes both calls wait for its end.
        try await transport.connect(configuration)
        let first = Task { try await transport.connect(configuration) }
        let second = Task { try await transport.connect(configuration) }
        await #expect(throws: GnosticTransportError.self) { try await first.value }
        try await second.value
        await transport.disconnect()
    }

    @Test func `a refused login has a readable error`() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).conf")
        try "listener \(port) 127.0.0.1\nallow_anonymous false\n".write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        let broker = try await startBroker(arguments: ["-c", file.path])
        defer { broker.terminate() }
        let error = await #expect(throws: GnosticTransportError.self) {
            try await LiveGnosticClientTransport().connect(.init(
                host: "127.0.0.1", port: port, namespace: "lifecycle", identity: "yakamoz",
                username: "operator", password: "s3cret", isEnabled: true
            ))
        }
        let message = try #require(error).localizedDescription
        #expect(broker.isRunning)
        #expect(message.contains("may have refused the login"))
        #expect(!message.contains("(") && !message.contains("s3cret"))
    }

    @Test func `notices a lost broker and connects again`() async throws {
        var broker = try await startBroker()
        defer { broker.terminate() }
        let session = NetworkClientSession(
            configuration: .init(host: "127.0.0.1", port: port, namespace: "lifecycle", identity: "yakamoz", isEnabled: true),
            transport: LiveGnosticClientTransport()
        )
        await session.start()
        #expect(session.state == .online)
        broker.terminate()
        broker.waitUntilExit()
        try await eventually("the loss", limit: .seconds(15)) { !session.state.isOnline }
        broker = try await startBroker()
        try await eventually("the reconnect", limit: .seconds(40)) { session.state.isOnline }
        await session.stop()
        #expect(session.state == .disabled)
    }
}
