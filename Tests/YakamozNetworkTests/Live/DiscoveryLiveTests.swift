import Foundation
import Testing
@testable import YakamozNetwork

@Suite("Live discovery", .timeLimit(.minutes(1)), .enabled(if: HarnessNode.isAvailable))
@MainActor
struct DiscoveryLiveTests {
    @Test func `finds the objects of the harness Node`() async throws {
        let transport = LiveGnosticClientTransport()
        let session = NetworkClientSession(
            configuration: HarnessNode.configuration(), transport: transport, retryLimit: 0
        )
        await session.start()
        #expect(session.state == .online)
        try await eventually("the objects", limit: .seconds(10)) {
            session.catalog.timelines.count >= 2 && session.catalog.runtimes.count >= 2
                && !session.catalog.workspaces.isEmpty
        }
        let ids = Set(session.catalog.timelines.values.map(\.key.objectID))
        #expect(ids.isSuperset(of: [HarnessNode.fixtureTimelineID, HarnessNode.askingTimelineID]))
        let timeline = try #require(
            session.catalog.timelines.values.first { $0.key.objectID == HarnessNode.fixtureTimelineID }
        )
        let node = try await transport.nodeDiagnostics(providerID: timeline.key.providerID)
        #expect(node.nodeID == timeline.provenance.nodeID)
        #expect(node.running >= 0 && node.completed >= 0)
        #expect(timeline.runtimeInstanceID == HarnessNode.fixtureRuntimeID)
        #expect(session.catalog.runtime(for: timeline)?.key.objectID == HarnessNode.fixtureRuntimeID)
        let incompatible = session.catalog.timelines.values.filter { !$0.compatibility.isCompatible }
        #expect(incompatible.isEmpty)
        #expect(session.catalog.workspaces.values.map(\.key.objectID) == [HarnessNode.workspaceID])
        await session.stop()
    }

    @Test func `attaches and detaches a Workspace`() async throws {
        let transport = LiveGnosticClientTransport()
        try await transport.connect(HarnessNode.configuration())
        try await transport.discover()
        let attachment = try await transport.workspaceAttachment(workspaceID: HarnessNode.workspaceID)
        #expect(attachment.isAttachable)
        try await transport.attachWorkspace(
            workspaceID: HarnessNode.workspaceID, to: HarnessNode.fixtureTimelineID, approved: true
        )
        try await transport.detachWorkspace(workspaceID: HarnessNode.workspaceID, from: HarnessNode.fixtureTimelineID)
        await transport.disconnect()
    }
}
