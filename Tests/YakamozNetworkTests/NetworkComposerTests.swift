import Testing
@testable import YakamozNetwork

struct NetworkComposerTests {
    @Test func measuresUTF8() {
        #expect(NetworkDraftSize("1234567", limit: 10).label == nil)
        #expect(NetworkDraftSize("123456é", limit: 10).label == "8 of 10 bytes")
        #expect(!NetworkDraftSize("1234567890", limit: 10).isOverLimit)
        #expect(NetworkDraftSize("123456789é", limit: 10).isOverLimit)
    }

    @Test func noticePriority() {
        #expect(NetworkChatNotice(blocked: "Offline", quarantined: true, error: "Error") == .locked("Offline"))
        #expect(NetworkChatNotice(blocked: nil, quarantined: true, error: "Error")?.reason != nil)
        #expect(NetworkChatNotice(blocked: nil, quarantined: false, error: "Error") == .action("Error"))
        #expect(NetworkChatNotice(blocked: nil, quarantined: false, error: nil) == nil)
    }
}
