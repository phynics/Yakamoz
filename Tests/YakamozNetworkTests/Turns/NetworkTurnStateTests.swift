import Testing
@testable import YakamozNetwork

@Suite("Network Turn state")
struct NetworkTurnStateTests {
    private func live(_ updates: NetworkTurnUpdate...) -> NetworkTurnState {
        updates.reduce(into: NetworkTurnState()) { $0.receiveLive($1) }
    }

    @Test func `appends text in order`() {
        let state = live(.init(sequence: 1, text: .append("Hel")), .init(sequence: 2, text: .append("lo")))
        #expect(state.segments == [.text("Hello")])
        #expect(state.cursor == 2)
    }

    @Test func `ignores a duplicate`() {
        let state = live(.init(sequence: 1, text: .append("a")), .init(sequence: 1, text: .append("a")))
        #expect(state.text == "a")
    }

    @Test func `holds an update that skips a sequence until replay fills the gap`() {
        var state = live(.init(sequence: 1, text: .append("a")), .init(sequence: 3, text: .append("c")))
        #expect(state.text == "a")
        #expect(state.hasGap)
        state.receiveReplay([.init(sequence: 2, text: .append("b"))])
        #expect(state.text == "abc")
        #expect(!state.hasGap)
    }

    @Test func `applies updates that arrive in the wrong order`() {
        let state = live(.init(sequence: 2, text: .append("b")), .init(sequence: 1, text: .append("a")))
        #expect(state.text == "ab")
        #expect(!state.hasGap)
    }

    @Test func `does not finish across a gap`() {
        let state = live(.init(sequence: 1, text: .append("a")), .init(sequence: 3, outcome: .completed))
        #expect(!state.isFinished)
        #expect(state.hasGap)
    }

    @Test func `lets replay skip sequences`() {
        var state = NetworkTurnState()
        state.receiveReplay([.init(sequence: 40, text: .replace("all")), .init(sequence: 41, outcome: .completed)])
        #expect(state.text == "all")
        #expect(state.outcome == .completed)
    }

    @Test func `a replacement clears all earlier text and keeps the tools`() {
        let state = live(
            .init(sequence: 1, text: .append("draft")),
            .init(sequence: 2, tools: [.init(id: "t", title: "Read", status: .pending)]),
            .init(sequence: 3, text: .append("more")),
            .init(sequence: 4, text: .replace("final"))
        )
        #expect(state.segments == [.text("final"), .tool("t")])
    }

    @Test func `keeps a tool title when a later state omits it`() {
        let state = live(
            .init(sequence: 1, tools: [.init(id: "t", title: "Read file", status: .inProgress)]),
            .init(sequence: 2, tools: [.init(id: "t", status: .failed, content: "no such file")])
        )
        #expect(state.tools == [.init(id: "t", title: "Read file", status: .failed, content: "no such file")])
        #expect(state.segments == [.tool("t")])
    }

    @Test func `replaces a plan with the same ID`() {
        let state = live(
            .init(sequence: 1, plans: [.init(id: "p", entries: [.init(content: "a", priority: "high", status: "pending")])]),
            .init(sequence: 2, plans: [.init(id: "p", entries: [])])
        )
        #expect(state.plans == [.init(id: "p", entries: [])])
    }

    @Test func `a finished Turn has no pending permission`() {
        let ask = NetworkTurnUpdate(sequence: 1, permissions: [.init(id: "1", toolCallID: "t", title: "Run", status: .pending)])
        #expect(live(ask).pendingPermissions.count == 1)
        #expect(live(ask, .init(sequence: 2, outcome: .cancelled)).pendingPermissions.isEmpty)
    }

    @Test func `ignores updates after the end`() {
        let state = live(.init(sequence: 1, outcome: .completed), .init(sequence: 2, text: .append("late")))
        #expect(state.text.isEmpty)
        #expect(state.cursor == 1)
    }
}
