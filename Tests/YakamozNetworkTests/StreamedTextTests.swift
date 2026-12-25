import Testing
@testable import YakamozNetwork

@MainActor
@Suite("Streamed text")
struct StreamedTextTests {
    @Test("The first change shows at once, and the next ones wait")
    func limitsTheRate() {
        let text = StreamedText("", interval: .seconds(60))
        text.receive("a")
        #expect(text.shown == "a")
        text.receive("ab")
        text.receive("abc")
        #expect(text.shown == "a")
    }

    @Test("The last text arrives without another change")
    func lastTextArrives() async throws {
        let text = StreamedText("", interval: .milliseconds(10))
        for value in ["a", "ab", "abc"] { text.receive(value) }
        try await eventually("the last text") { text.shown == "abc" }
    }
}
