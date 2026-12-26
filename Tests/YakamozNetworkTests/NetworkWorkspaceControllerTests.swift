import Foundation
import Testing
@testable import YakamozNetwork

/// Issue #12: the app-facing workspace attach/detach state, driven offline by
/// ``FakeGnosticTransport``.
@Suite("NetworkWorkspaceController")
@MainActor
struct NetworkWorkspaceControllerTests {
    @Test("Refreshing statuses records attachment and effective status")
    func refreshRecordsStatuses() async {
        let transport = FakeGnosticTransport()
        let workspaceID = UUID()
        await transport.setAttachment(.available(providerID: "provider.one", uri: "file:///w"), for: workspaceID)
        await transport.setEffectiveStatus(.available, for: workspaceID)
        let controller = NetworkWorkspaceController(transport: transport)

        await controller.refreshStatuses(workspaceIDs: [workspaceID])

        #expect(controller.attachments[workspaceID] == .available(providerID: "provider.one", uri: "file:///w"))
        #expect(controller.effectiveStatuses[workspaceID] == .available)
        #expect(controller.canAttach(workspaceID: workspaceID))
        #expect(controller.refusalReason(workspaceID: workspaceID) == nil)
    }

    // Issue #68, app-workspace-menu-stale-status.
    @Test("The late answer of a cancelled refresh does not replace a newer one")
    func cancelledRefreshChangesNothing() async {
        let transport = FakeGnosticTransport()
        let workspaceID = UUID()
        await transport.setAttachment(.available(providerID: "provider.one", uri: "file:///w"), for: workspaceID)
        await transport.setEffectiveStatus(.available, for: workspaceID)
        let controller = NetworkWorkspaceController(transport: transport)
        await transport.gateNextStatus()
        let old = Task { await controller.refreshStatuses(workspaceIDs: [workspaceID]) }
        while await !transport.isStatusWaiting { await Task.yield() }

        old.cancel()
        await transport.setEffectiveStatus(.unavailable, for: workspaceID)
        await controller.refreshStatuses(workspaceIDs: [workspaceID])
        await transport.releaseStatus()
        await old.value

        #expect(controller.effectiveStatuses[workspaceID] == .unavailable)
        #expect(!controller.canAttach(workspaceID: workspaceID))
    }

    @Test func `switching networks discards pending and cached Workspace statuses`() async {
        let transport = FakeGnosticTransport()
        let controller = NetworkWorkspaceController(transport: transport)
        let id = UUID()
        await transport.setAttachment(.available(providerID: "previous", uri: "file:///old"), for: id)
        await transport.setEffectiveStatus(.available, for: id)
        await controller.refreshStatuses(workspaceIDs: [id])
        #expect(controller.canAttach(workspaceID: id))
        await transport.gateNextStatus()
        let stale = Task { await controller.refreshStatuses(workspaceIDs: [id]) }
        while await !transport.isStatusWaiting { await Task.yield() }
        controller.reset()
        await transport.releaseStatus()
        await stale.value
        #expect(!controller.canAttach(workspaceID: id))
        #expect(controller.attachments.isEmpty)
        #expect(controller.effectiveStatuses.isEmpty)
    }

    @Test("Only a uniquely advertised workspace is attachable")
    func ambiguousAndMalformedAreNotAttachable() async {
        let transport = FakeGnosticTransport()
        let ambiguous = UUID()
        let malformed = UUID()
        let unknown = UUID()
        await transport.setAttachment(.ambiguous, for: ambiguous)
        await transport.setAttachment(.malformed, for: malformed)
        let controller = NetworkWorkspaceController(transport: transport)

        await controller.refreshStatuses(workspaceIDs: [ambiguous, malformed])

        #expect(!controller.canAttach(workspaceID: ambiguous))
        #expect(!controller.canAttach(workspaceID: malformed))
        #expect(!controller.canAttach(workspaceID: unknown))
        #expect(controller.refusalReason(workspaceID: ambiguous) != nil)
        #expect(controller.refusalReason(workspaceID: malformed) != nil)
        #expect(controller.refusalReason(workspaceID: unknown) != nil)
    }

    @Test("An available advertisement with an unusable effective status is not attachable")
    func effectiveStatusGatesAttach() async {
        let transport = FakeGnosticTransport()
        let workspaceID = UUID()
        await transport.setAttachment(.available(providerID: "provider.one", uri: "file:///w"), for: workspaceID)
        await transport.setEffectiveStatus(.unsupported, for: workspaceID)
        let controller = NetworkWorkspaceController(transport: transport)

        await controller.refreshStatuses(workspaceIDs: [workspaceID])

        #expect(!controller.canAttach(workspaceID: workspaceID))
        #expect(controller.refusalReason(workspaceID: workspaceID)?.contains("unsupported") == true)
    }

    @Test("Attach forwards the user's approval and reports success")
    func attachForwardsApproval() async {
        let transport = FakeGnosticTransport()
        let workspaceID = UUID()
        let timelineID = UUID()
        let controller = NetworkWorkspaceController(transport: transport)

        let succeeded = await controller.attach(workspaceID: workspaceID, to: timelineID)

        #expect(succeeded)
        #expect(controller.errorMessage == nil)
        #expect(controller.isWorking == false)
        let requests = await transport.attachRequests
        #expect(requests == [FakeGnosticTransport.AttachRequest(
            workspaceID: workspaceID,
            timelineID: timelineID,
            approved: true
        )])
    }

    @Test("A failed attach surfaces a user-facing message and reports failure")
    func attachFailureSurfacesMessage() async {
        let transport = FakeGnosticTransport()
        await transport.failNextAttach(.workspaceUnavailable("the workspace vanished"))
        let controller = NetworkWorkspaceController(transport: transport)

        let succeeded = await controller.attach(workspaceID: UUID(), to: UUID())

        #expect(!succeeded)
        #expect(controller.errorMessage?.contains("the workspace vanished") == true)
        #expect(await transport.attachRequests.isEmpty)
    }

    @Test("Detach forwards and reports success")
    func detachForwards() async {
        let transport = FakeGnosticTransport()
        let workspaceID = UUID()
        let timelineID = UUID()
        let controller = NetworkWorkspaceController(transport: transport)

        let succeeded = await controller.detach(workspaceID: workspaceID, from: timelineID)

        #expect(succeeded)
        #expect(controller.errorMessage == nil)
        #expect(await transport.detachRequests == [FakeGnosticTransport.DetachRequest(
            workspaceID: workspaceID,
            timelineID: timelineID
        )])
    }

    @Test("A failed detach surfaces a user-facing message")
    func detachFailureSurfacesMessage() async {
        let transport = FakeGnosticTransport()
        await transport.failNextDetach(.workspaceUnavailable("detach rejected"))
        let controller = NetworkWorkspaceController(transport: transport)

        let succeeded = await controller.detach(workspaceID: UUID(), from: UUID())

        #expect(!succeeded)
        #expect(controller.errorMessage?.contains("detach rejected") == true)
    }

    @Test("The menu offers detach, attach, or an inline reason")
    func menuActions() async {
        let transport = FakeGnosticTransport()
        let attachable = UUID()
        let ambiguous = UUID()
        await transport.setAttachment(.available(providerID: "provider.one", uri: "file:///w"), for: attachable)
        await transport.setEffectiveStatus(.available, for: attachable)
        await transport.setAttachment(.ambiguous, for: ambiguous)
        let controller = NetworkWorkspaceController(transport: transport)
        await controller.refreshStatuses(workspaceIDs: [attachable, ambiguous])

        #expect(controller.menuAction(workspaceID: attachable, attachedIDs: [attachable]) == .detach)
        #expect(controller.menuAction(workspaceID: attachable, attachedIDs: []) == .attach)
        guard case .unavailable(let reason) = controller.menuAction(workspaceID: ambiguous, attachedIDs: []) else {
            Issue.record("expected an inline refusal reason")
            return
        }
        #expect(!reason.isEmpty)
    }

    // Issue #68, gap-5.
    @Test("A call and its failure belong to one Timeline")
    func stateBelongsToOneTimeline() async throws {
        let transport = FakeGnosticTransport()
        await transport.gateNextAttach()
        await transport.failNextAttach(.workspaceUnavailable("the workspace vanished"))
        let controller = NetworkWorkspaceController(transport: transport)
        let (timeline, other) = (UUID(), UUID())

        let attach = Task { await controller.attach(workspaceID: UUID(), to: timeline, name: "app") }
        while await !transport.isAttachWaiting { await Task.yield() }
        #expect(controller.isWorking(on: timeline))
        #expect(!controller.isWorking(on: other))

        // A call on another Timeline neither ends the state of this one nor hides its failure.
        #expect(await controller.detach(workspaceID: UUID(), from: other))
        #expect(controller.isWorking(on: timeline))

        await transport.releaseAttach()
        #expect(await attach.value == false)
        #expect(!controller.isWorking(on: timeline))
        #expect(controller.failure(on: other) == nil)
        let failure = try #require(controller.failure(on: timeline))
        #expect(failure.title.contains("“app”"))
        #expect(failure.message.contains("the workspace vanished"))
        #expect(await controller.detach(workspaceID: UUID(), from: other))
        #expect(controller.failure(on: timeline) == failure)

        controller.dismissFailure(on: timeline)
        #expect(controller.failure(on: timeline) == nil)
    }

    @Test("A Timeline works until its last call ends")
    func overlappingCallsOnOneTimeline() async {
        let transport = FakeGnosticTransport()
        await transport.gateNextAttach()
        let controller = NetworkWorkspaceController(transport: transport)
        let timeline = UUID()

        let attach = Task { await controller.attach(workspaceID: UUID(), to: timeline) }
        while await !transport.isAttachWaiting { await Task.yield() }
        // A second window can have its confirmation open already.
        #expect(await controller.detach(workspaceID: UUID(), from: timeline))
        #expect(controller.isWorking(on: timeline))

        await transport.releaseAttach()
        #expect(await attach.value)
        #expect(!controller.isWorking(on: timeline))
    }
}
