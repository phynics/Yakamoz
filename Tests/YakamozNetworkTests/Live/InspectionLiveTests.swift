import Foundation
import Testing
@testable import YakamozNetwork

@Suite("Live inspection", .timeLimit(.minutes(1)), .enabled(if: HarnessNode.isAvailable))
@MainActor
struct InspectionLiveTests {
    @Test func `records events and reads diagnostics`() async throws {
        let transport = LiveGnosticClientTransport()
        await #expect(throws: NetworkCallError(reasonCode: "notConnected")) { try await transport.wireEvents() }
        try await transport.connect(HarnessNode.configuration())
        let log = NetworkWireLog()
        let recording = Task { await log.record(from: transport) }
        try await transport.discover()
        try await eventually("a wire event", limit: .seconds(10)) { !log.rows.isEmpty }
        try await Task.sleep(for: .seconds(1))

        let diagnostics = try await transport.timelineDiagnostics(HarnessNode.fixtureTimelineID)
        #expect(diagnostics.journalState == "writable")
        await #expect(throws: NetworkCallError.self) { try await transport.timelineDiagnostics(UUID()) }
        recording.cancel()
        await transport.disconnect()
    }
}
