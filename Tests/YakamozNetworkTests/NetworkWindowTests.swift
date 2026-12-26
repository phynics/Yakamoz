import Foundation
import Testing
@testable import YakamozNetwork

@Suite("Window restoration")
struct NetworkWindowTests {
    let first = TestEntities.key(UUID(), provider: "never save this provider")
    let second = TestEntities.key(UUID(), provider: "also never saved")

    private func catalog(_ keys: [NetworkObjectKey]) -> NetworkCatalogState {
        var result = NetworkCatalogState()
        for key in keys { result.insert(.timeline(TestEntities.timeline(key: key, title: "Restored"))) }
        return result
    }

    @Test func aRuntimeCannotSatisfyAWaitingTimeline() {
        var objects = NetworkCatalogState()
        objects.insert(.runtime(TestEntities.runtime(key: first, name: "Not a Timeline")))
        var request = NetworkRestoration(saved)
        #expect(request.resolve(in: objects, complete: false) == nil)
        #expect(request.resolve(in: objects, complete: true)?.first == nil)
    }

    private var saved: NetworkWindowState {
        var panes = NetworkPanes()
        panes.select(.timeline(first))
        panes.openBeside(second)
        return NetworkWindowState(panes)
    }

    @Test func restoresLateTimelinesByIDAndSavesNoCatalogContent() throws {
        let data = try JSONEncoder().encode(saved)
        #expect(!String(decoding: data, as: UTF8.self).contains("never"))
        var request = NetworkRestoration(try JSONDecoder().decode(NetworkWindowState.self, from: data))
        #expect(request.resolve(in: catalog([]), complete: false) == nil)
        #expect(request.resolve(in: catalog([first]), complete: false) == nil)
        let replacement = TestEntities.key(second.objectID, provider: "restarted")
        let restored = request.resolve(in: catalog([first, replacement]), complete: false)
        let panes = try #require(restored)
        #expect(panes.primaryTimeline == first && panes.activeTimeline == replacement)
        #expect(!request.isWaiting)
    }

    @Test func completionEndsTheWaitAndDoesNotReopenLater() throws {
        var request = NetworkRestoration(saved)
        let restored = request.resolve(in: catalog([first]), complete: true)
        let panes = try #require(restored)
        #expect(panes.first == .timeline(first) && panes.second == nil)
        #expect(!request.isWaiting)
        #expect(request.resolve(in: catalog([first, second]), complete: true) == nil)
    }

    @Test func aFasterUserWins() {
        var request = NetworkRestoration(saved)
        request.cancel()
        #expect(request.resolve(in: catalog([first, second]), complete: false) == nil)
        #expect(!request.isWaiting)
    }

    @Test func restoresPagesWithASecondPaneAndRefusesAmbiguousIDs() {
        var panes = NetworkPanes()
        panes.openBeside(second)
        panes.select(.attention)
        var request = NetworkRestoration(NetworkWindowState(panes))
        #expect(request.resolve(in: catalog([second]), complete: true) == panes)
        var ambiguous = NetworkRestoration(saved)
        let other = TestEntities.key(first.objectID, provider: "duplicate")
        #expect(ambiguous.resolve(in: catalog([first, other]), complete: true)?.primaryTimeline == nil)
    }
}
