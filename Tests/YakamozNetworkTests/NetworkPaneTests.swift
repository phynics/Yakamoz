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
}
