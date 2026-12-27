import Foundation
import Testing
@testable import YakamozNetwork

@Suite("Window panes")
struct NetworkPaneTests {
    private let a = NetworkObjectKey(objectID: UUID(), providerID: "A")
    private let b = NetworkObjectKey(objectID: UUID(), providerID: "B")
    private let c = NetworkObjectKey(objectID: UUID(), providerID: "C")

    @Test func aLinkFollowsAnAlreadyOpenTimelineWithoutClosingTheNetworkPage() {
        var state = NetworkPanes()
        state.openBeside(b)
        state.select(.workspace(a))
        state.follow(.timeline(b))
        #expect(state.first == .workspace(a))
        #expect(state.activeTimeline == b)
        state.activate(.first)
        state.follow(.timeline(.init(objectID: b.objectID, providerID: "returning")))
        #expect(state.first == .workspace(a))
        #expect(state.activeTimeline == b)
        state.follow(.timeline(c))
        #expect(state.activeTimeline == c)
        #expect(state.second == b)
        state.follow(.runtime(a))
        #expect(state.first == .runtime(a))
        #expect(state.active == .first)
    }

    @Test func openReplaceToggleAndSelectAnExistingPane() {
        var state = NetworkPanes()
        #expect(!state.canToggle)
        state.select(.timeline(a))
        state.openBeside(a)
        #expect(state.second == nil)
        state.openBeside(b)
        #expect(state.activeTimeline == b)
        state.openBeside(c)
        #expect(state.second == c)
        state.activate(.first)
        #expect(state.activeTimeline == a)
        state.toggle()
        #expect(state.second == nil && state.canToggle)
        state.toggle()
        #expect(state.activeTimeline == c)
        state.select(.timeline(c))
        #expect(state.second == nil && !state.canToggle)
        #expect(state.activeTimeline == c)
    }

    @Test func pagesLeaveSecondPaneAndClosingForgetsItsIdentity() {
        var state = NetworkPanes()
        state.select(.timeline(a))
        state.openBeside(b)
        for page in [NetworkSidebarSelection.attention, .network] {
            state.select(page)
            #expect(state.second == b && state.activeTimeline == nil)
            state.activate(.second)
            #expect(state.activeTimeline == b)
        }
        state.close([b])
        #expect(state.second == nil && !state.canToggle)
        #expect(state.first == .network)
        state.select(.timeline(a))
        state.openBeside(b)
        state.close([a])
        #expect(state.first == .timeline(b) && state.second == nil)
    }

    @Test func bothPanesFollowStableIdentityAcrossProviderRestarts() {
        var state = NetworkPanes()
        state.select(.timeline(a))
        state.openBeside(b)
        let nextA = NetworkObjectKey(objectID: a.objectID, providerID: "new")
        let nextB = NetworkObjectKey(objectID: b.objectID, providerID: "other")
        state.refresh { $0 == a ? nextA : nextB }
        #expect(state.first == .timeline(nextA))
        #expect(state.activeTimeline == nextB)
        state.select(.timeline(b))
        #expect(state.second == nil)
        state.close([nextB])
        #expect(state.first == nil)
    }

    @Test func attentionAndBesideHaveIndependentReturnPositions() {
        var panes = NetworkPanes()
        panes.select(.timeline(a))
        panes.setPosition(.turn("early"), in: .first, for: a.objectID)
        panes.openBeside(b)
        panes.setPosition(.turn("answer"), in: .second, for: b.objectID)
        panes.openBeside(c)
        panes.select(.attention)
        panes.setPosition(.latest, in: .first, for: a.objectID) // late scroll from the outgoing view
        #expect(panes.move(.back) == .moved)
        #expect(panes.first == .timeline(a) && panes.position(in: .first) == .turn("early"))
        #expect(panes.second == c)
        panes.activate(.second)
        #expect(panes.move(.back) == .moved)
        #expect(panes.second == b && panes.position(in: .second) == .turn("answer"))
        panes.toggle()
        panes.toggle()
        #expect(panes.position(in: .second) == .turn("answer"))
        #expect(panes.move(.forward) == .moved)
        #expect(panes.second == c && panes.position(in: .second) == .latest)
        panes.activate(.first)
        panes.select(.timeline(a))
        #expect(panes.canMove(.forward))
        panes.select(.network)
        #expect(!panes.canMove(.forward))
        #expect(panes.canMove(.back, in: .second))
    }

    @Test func blockedJumpsDoNotConsumeOrExchangeVisits() {
        var panes = NetworkPanes()
        panes.select(.timeline(a))
        panes.setPosition(.turn("read"), in: .first, for: a.objectID)
        panes.select(.timeline(b))
        panes.openBeside(a)
        panes.activate(.first)
        let before = panes
        #expect(panes.move(.back) == .otherPane)
        #expect(panes == before)
        panes.toggle()
        let hidden = panes
        let result = panes.move(.back) { destination, position in
            #expect(destination == .timeline(a) && position == .turn("read"))
            return nil
        }
        #expect(result == .unavailable)
        #expect(panes == hidden)
        let restarted = NetworkObjectKey(objectID: a.objectID, providerID: "restarted")
        let moved = panes.move(.back) { _, _ in .timeline(restarted) }
        #expect(moved == .moved)
        #expect(panes.primaryTimeline == restarted && panes.position(in: .first) == .turn("read"))
        #expect(!panes.canToggle)
    }

    @Test func closeAndConflictPurgeSavedTurnsWithoutPersistingHistory() throws {
        var panes = NetworkPanes()
        panes.select(.timeline(a))
        panes.setPosition(.turn("private-answer"), in: .first, for: a.objectID)
        panes.select(.timeline(b))
        panes.select(.timeline(c))
        let json = String(decoding: try JSONEncoder().encode(NetworkWindowState(panes)), as: UTF8.self)
        #expect(!json.contains("private-answer") && !json.contains(a.objectID.uuidString))
        panes.close([b])
        #expect(panes.move(.back) == .moved)
        #expect(panes.primaryTimeline == a)
        panes.discardHistory(for: [a.objectID, c.objectID])
        #expect(panes.position(in: .first) == .latest)
        #expect(!panes.canMove(.forward))
        panes.openBeside(b)
        panes.setPosition(.turn("saved"), in: .second, for: b.objectID)
        panes.close([a])
        #expect(panes.primaryTimeline == b && panes.position(in: .first) == .turn("saved"))
        #expect(!panes.canMove(.back) && !panes.canToggle)
    }

    @Test func branchAndCapacityAreLocalToOneWindow() {
        var panes = NetworkPanes()
        for n in 0..<80 { panes.select(n.isMultiple(of: 2) ? .network : .attention) }
        var count = 0
        while panes.canMove(.back) && count < 80 {
            _ = panes.move(.back)
            count += 1
        }
        #expect(count == 50)
        #expect(!NetworkPanes().canMove(.back))
    }
}
