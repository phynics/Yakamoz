import Testing
@testable import YakamozNetwork

@Suite("Network Turn notices")
struct NetworkTurnDisplayTests {
    @Test func planProgressCountsOnlyCompletedSteps() {
        let plan = NetworkTurnPlan(id: "build", entries: ["completed", "in_progress", "pending", "future"].map {
            .init(content: "Step", priority: "medium", status: $0)
        }, isTruncated: true)
        #expect(plan.completedCount == 1)
        #expect(plan.entries.map(\.stateLabel) == ["Completed", "In progress", "Pending", "Unknown status"])
        #expect(NetworkTurnPlan(id: "empty", entries: []).completedCount == 0)
    }

    private func notice(_ phase: NetworkTranscriptTurn.Phase) -> NetworkTurnNotice? {
        NetworkTranscriptTurn(
            id: "1", prompt: "", segments: [], tools: [], plans: [], permissions: [], phase: phase,
            startedAt: .now, isStopping: false
        ).notice
    }

    @Test func `only a refused Turn offers to send again`() {
        let busy = NetworkCallError(reasonCode: "timelineBusy", isRetryable: true)
        let conflict = NetworkCallError(reasonCode: "turnConflict")
        #expect(notice(.refused(busy))?.action == .tryAgain)
        #expect(notice(.refused(conflict))?.action == nil)
        #expect(notice(.observationLost(busy))?.action == .checkAgain)
        #expect(notice(.endNotLoaded)?.action == .loadRest)
        // The Runtime can have done the work, so a resend could do it twice.
        #expect(notice(.ended(.insertionUnknown))?.action == nil)
    }

    @Test func `a Turn that waits for permission shows that it is stopping`() {
        func activity(_ phase: NetworkTranscriptTurn.Phase, isAsking: Bool = false, isStopping: Bool = false) -> String? {
            NetworkTranscriptTurn(
                id: "1", prompt: "", segments: [], tools: [], plans: [],
                permissions: isAsking ? [.init(id: "1", toolCallID: "t", title: "Run", status: .pending)] : [],
                phase: phase, startedAt: .now, isStopping: isStopping
            ).activity
        }
        #expect(activity(.running) == "Working…")
        #expect(activity(.running, isAsking: true) == nil)
        #expect(activity(.running, isAsking: true, isStopping: true) == "Stopping…")
        #expect(activity(.ended(.completed)) == nil)
    }

    @Test func `a failure shows the message of the Runtime first`() {
        #expect(notice(.ended(.failed(reasonCode: "x", message: "Disk full")))?.text == "Disk full")
        #expect(notice(.ended(.failed(reasonCode: "x", message: nil)))?.text == "The Turn failed (x).")
        #expect(notice(.ended(.completed)) == nil)
        #expect(notice(.running) == nil)
    }
}
