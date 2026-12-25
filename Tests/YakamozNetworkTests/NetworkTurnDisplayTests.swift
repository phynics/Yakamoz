import Testing
@testable import YakamozNetwork

@Suite("Network Turn notices")
struct NetworkTurnDisplayTests {
    private func notice(_ phase: NetworkTranscriptTurn.Phase) -> NetworkTurnNotice? {
        NetworkTranscriptTurn(
            id: "1", prompt: "", segments: [], tools: [], plans: [], pendingPermissions: [], phase: phase,
            startedAt: .now, isStopping: false
        ).notice
    }

    @Test func `only a refused Turn offers to send again`() {
        let busy = NetworkCallError(reasonCode: "timelineBusy", isRetryable: true)
        let conflict = NetworkCallError(reasonCode: "turnConflict")
        #expect(notice(.refused(busy))?.action == .tryAgain)
        #expect(notice(.refused(conflict))?.action == nil)
        #expect(notice(.observationLost(busy))?.action == .checkAgain)
        // The Runtime can have done the work, so a resend could do it twice.
        #expect(notice(.ended(.insertionUnknown))?.action == nil)
    }

    @Test func `a failure shows the message of the Runtime first`() {
        #expect(notice(.ended(.failed(reasonCode: "x", message: "Disk full")))?.text == "Disk full")
        #expect(notice(.ended(.failed(reasonCode: "x", message: nil)))?.text == "The Turn failed (x).")
        #expect(notice(.ended(.completed)) == nil)
        #expect(notice(.running) == nil)
    }
}
