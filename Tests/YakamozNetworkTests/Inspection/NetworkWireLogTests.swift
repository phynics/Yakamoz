import Foundation
import Testing
@testable import YakamozNetwork

@Suite("Network wire log")
@MainActor
struct NetworkWireLogTests {
    private func event(_ kind: String = "channel", source: String? = nil, payload: String = "{}") -> NetworkWireEvent {
        NetworkWireEvent(kind: kind, sourceID: source, payload: payload)
    }

    @Test func `keeps only the newest events`() {
        let log = NetworkWireLog()
        for index in 0 ..< NetworkWireLog.capacity + 3 { log.append(event(payload: "\(index)")) }
        #expect(log.rows.count == NetworkWireLog.capacity)
        #expect(log.rows.first?.event.payload == "3")
        #expect(Set(log.rows.map(\.id)).count == NetworkWireLog.capacity)
    }

    @Test func `filters by kind and by text`() {
        let log = NetworkWireLog()
        log.append(event("call", source: "node.A"))
        log.append(event("channel", payload: #"{"Title":"Build"}"#))
        log.kinds = ["call"]
        #expect(log.visibleRows.map(\.event.kind) == ["call"])
        log.kinds = []
        log.search = "build"
        #expect(log.visibleRows.map(\.event.kind) == ["channel"])
        log.search = "NODE.a"
        #expect(log.visibleRows.map(\.event.kind) == ["call"])
    }

    @Test func `clear keeps the identifiers unique`() {
        let log = NetworkWireLog()
        log.append(event())
        let first = log.rows[0].id
        log.clear()
        log.append(event())
        #expect(log.rows.count == 1)
        #expect(log.rows[0].id != first)
    }

    @Test func `indents JSON and keeps a cut payload`() {
        #expect(event(payload: #"{"b":1,"a":"x/y"}"#).readablePayload == "{\n  \"a\" : \"x/y\",\n  \"b\" : 1\n}")
        #expect(event(payload: #"{"b":1,"a"#).readablePayload == #"{"b":1,"a"#)
    }
}
