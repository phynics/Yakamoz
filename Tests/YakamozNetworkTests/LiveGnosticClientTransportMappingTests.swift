import Foundation
import GnosticClient
import GnosticProtocol
import Testing
@testable import YakamozNetwork

/// Pins the Gnostic -> module-local mapping performed by
/// ``LiveGnosticClientTransport``. This is the one test file that imports a Gnostic
/// module: it builds `NetworkCatalogEntry` fixtures directly, so the mapping is covered
/// without a broker or a live subscription.
@Suite("LiveGnosticClientTransport mapping")
@MainActor
struct LiveGnosticClientTransportMappingTests {
    private let providerID = "provider.one"

    private func entry(
        objectType: String,
        objectID: UUID = UUID(),
        name: String = "object",
        protocolMajor: Int? = GnosticProtocol.currentMajor,
        isProtocolCompatible: Bool? = nil,
        knownProperties: [String: NetworkDynamicValue] = [:],
        workspace: NetworkWorkspaceDescriptor? = nil,
        effectiveStatus: GnosticWorkspaceEffectiveStatus? = nil,
        runtimeInstance: RuntimeInstanceSnapshot? = nil,
        timeline: TimelineSnapshot? = nil
    ) -> NetworkCatalogEntry {
        NetworkCatalogEntry(
            objectID: objectID,
            objectType: objectType,
            protocolMajor: protocolMajor,
            isProtocolCompatible: isProtocolCompatible,
            providerID: providerID,
            name: name,
            knownProperties: knownProperties,
            dynamicProperties: [:],
            workspace: workspace,
            effectiveStatus: effectiveStatus,
            runtimeInstance: runtimeInstance,
            timeline: timeline
        )
    }

    @Test("A Timeline advertisement maps its attachments")
    func mapsTimeline() {
        let ascendantID = UUID()
        let workspaceID = UUID()
        let mapped = LiveGnosticClientTransport.map(
            entry(
                objectType: GnosticObjectType.timeline,
                name: "timeline-object",
                timeline: TimelineSnapshot(
                    id: UUID(),
                    title: "Release plan",
                    isArchived: true,
                    isPrivate: true,
                    runtimeInstanceID: ascendantID,
                    attachedWorkspaceIDs: [workspaceID],
                    createdAt: .now,
                    updatedAt: .now
                )
            )
        )

        guard case let .timeline(timeline) = mapped else {
            Issue.record("expected a timeline, got \(String(describing: mapped))")
            return
        }
        #expect(timeline.title == "Release plan")
        #expect(timeline.isArchived)
        #expect(timeline.isPrivate)
        #expect(timeline.attachedAscendantID == ascendantID)
        #expect(timeline.attachedWorkspaceIDs == [workspaceID])
    }

    @Test("A Timeline without a title falls back to the Axoloty object name")
    func mapsTimelineWithoutTitle() {
        let mapped = LiveGnosticClientTransport.map(
            entry(objectType: GnosticObjectType.timeline, name: "timeline-object")
        )

        guard case let .timeline(timeline) = mapped else {
            Issue.record("expected a timeline, got \(String(describing: mapped))")
            return
        }
        #expect(timeline.title == "timeline-object")
        #expect(!timeline.isArchived)
        #expect(!timeline.isPrivate)
        #expect(timeline.attachedAscendantID == nil)
        #expect(timeline.attachedWorkspaceIDs.isEmpty)
    }

    @Test("A well-formed Workspace maps its descriptor")
    func mapsWorkspace() {
        let workspaceID = UUID()
        let tool = GnosticWorkspaceTool(
            definition: GnosticWorkspaceToolDefinition(id: "grep", name: "Grep", description: "search")
        )
        let descriptor = NetworkWorkspaceDescriptor(
            id: workspaceID,
            uri: "file:///remote/project",
            isAvailable: true,
            trustLevel: .restricted,
            status: .active,
            tools: [tool]
        )
        let mapped = LiveGnosticClientTransport.map(
            entry(
                objectType: GnosticObjectType.workspace,
                objectID: workspaceID,
                name: "workspace-object",
                workspace: descriptor
            )
        )

        guard case let .workspace(workspace) = mapped else {
            Issue.record("expected a workspace, got \(String(describing: mapped))")
            return
        }
        #expect(workspace.uri == "file:///remote/project")
        #expect(workspace.trustLevel == .restricted)
        #expect(workspace.status == .active)
        #expect(workspace.effectiveStatus == .available)
        #expect(workspace.isAvailable)
        #expect(workspace.toolNames == ["Grep"])
    }

    @Test("A malformed Workspace keeps the entry's effective status and fails trust closed")
    func mapsMalformedWorkspace() {
        let mapped = LiveGnosticClientTransport.map(
            entry(
                objectType: GnosticObjectType.workspace,
                name: "workspace-object",
                workspace: nil,
                effectiveStatus: .unsupported
            )
        )

        guard case let .workspace(workspace) = mapped else {
            Issue.record("expected a workspace, got \(String(describing: mapped))")
            return
        }
        #expect(workspace.uri == "workspace-object")
        // No advertised boundary must never read as unrestricted.
        #expect(workspace.trustLevel == .readOnly)
        #expect(workspace.status == .unknown)
        #expect(workspace.effectiveStatus == .unsupported)
        #expect(!workspace.isAvailable)
        #expect(workspace.toolNames.isEmpty)
    }

    @Test("An incompatible protocol major is retained and flagged, not dropped")
    func retainsIncompatibleEntries() {
        let mapped = LiveGnosticClientTransport.map(
            entry(
                objectType: GnosticObjectType.runtimeInstance,
                name: "Future",
                protocolMajor: GnosticProtocol.currentMajor + 1,
                isProtocolCompatible: false
            )
        )

        guard case let .ascendant(ascendant) = mapped else {
            Issue.record("expected an ascendant, got \(String(describing: mapped))")
            return
        }
        #expect(ascendant.compatibility.protocolMajor == GnosticProtocol.currentMajor + 1)
        #expect(!ascendant.compatibility.isCompatible)
    }

    @Test("A Runtime instance maps onto the Ascendant UI model, as a live Node advertises it")
    func mapsRuntimeInstance() {
        let objectID = UUID()
        let nodeID = UUID()
        // Shape recorded from `gnostic serve` at the pinned commit (issue #38).
        let mapped = LiveGnosticClientTransport.map(
            entry(
                objectType: GnosticObjectType.runtimeInstance,
                objectID: objectID,
                name: "gnostic-pk-runtime",
                runtimeInstance: RuntimeInstanceSnapshot(
                    id: objectID,
                    name: "gnostic-pk-runtime",
                    nodeID: nodeID,
                    runtimeKind: "local-command",
                    runtimeVersion: "0.5.0",
                    launchFingerprint: "01dc4f88",
                    health: .healthy
                )
            )
        )

        guard case let .ascendant(ascendant) = mapped else {
            Issue.record("expected an ascendant, got \(String(describing: mapped))")
            return
        }
        #expect(ascendant.key == NetworkObjectKey(objectID: objectID, providerID: providerID))
        #expect(ascendant.name == "gnostic-pk-runtime")
        #expect(ascendant.summary.isEmpty)
        // ACP capabilities are a nested object, not the retired Gnostic capability list.
        #expect(ascendant.capabilities.isEmpty)
        #expect(ascendant.backendHealth == .healthy)
        #expect(ascendant.backendKind == "local-command")
        #expect(ascendant.backendVersion == "0.5.0")
        #expect(ascendant.provenance.nodeID == nodeID)
        #expect(ascendant.compatibility.isCompatible)
    }

    @Test("A Timeline's attachedAscendantID finds the Runtime instance that operates it")
    func timelineFindsItsRuntimeInstance() throws {
        let runtimeID = UUID()
        let runtime = try #require(LiveGnosticClientTransport.map(
            entry(objectType: GnosticObjectType.runtimeInstance, objectID: runtimeID, name: "runtime")
        ))
        let timeline = try #require(LiveGnosticClientTransport.map(
            entry(
                objectType: GnosticObjectType.timeline,
                name: "Default Timeline",
                timeline: TimelineSnapshot(
                    id: UUID(),
                    title: "Default Timeline",
                    runtimeInstanceID: runtimeID,
                    createdAt: .now,
                    updatedAt: .now
                )
            )
        ))
        var catalog = NetworkCatalogState()
        catalog.apply(.discovered(runtime))
        catalog.apply(.discovered(timeline))

        let listed = try #require(catalog.sortedTimelines.first)
        #expect(catalog.ascendant(for: listed)?.key.objectID == runtimeID)
    }

    @Test("The module's supported major is the pinned Gnostic's, and it is major 3")
    func supportedMajorMatchesGnostic() {
        #expect(NetworkCompatibility.supportedProtocolMajor == GnosticProtocol.currentMajor)
        #expect(NetworkCompatibility.supportedProtocolMajor == 3)
    }

    @Test("A protocol major 3 advertisement is compatible")
    func acceptsMajorThree() {
        let mapped = LiveGnosticClientTransport.map(
            entry(objectType: GnosticObjectType.timeline, name: "Current", protocolMajor: 3)
        )

        guard case let .timeline(timeline) = mapped else {
            Issue.record("expected a timeline, got \(String(describing: mapped))")
            return
        }
        #expect(timeline.compatibility.protocolMajor == 3)
        #expect(timeline.compatibility.isCompatible)
        #expect(NetworkEntityStatus.of(timeline, isOffline: false) == .live)
    }

    @Test("An older peer is retained and displays as incompatible with a reason")
    func olderPeerIsIncompatibleWithReason() {
        // No explicit flag: the compatibility decision is Gnostic's, from the major alone.
        let mapped = LiveGnosticClientTransport.map(
            entry(objectType: GnosticObjectType.timeline, name: "Older", protocolMajor: 2)
        )

        guard case let .timeline(timeline) = mapped else {
            Issue.record("expected a timeline, got \(String(describing: mapped))")
            return
        }
        #expect(!timeline.compatibility.isCompatible)
        let status = NetworkEntityStatus.of(timeline, isOffline: false)
        #expect(status == .incompatible(protocolMajor: 2))
        #expect(status.explanation?.contains("older") == true)
        #expect(NetworkChatAvailability.resolve(connection: .online, status: status, isArchived: false).reason == status.explanation)
    }

    @Test("Workspace tools and unrecognized types are skipped, never crashed on")
    func skipsUnlistedTypes() {
        #expect(LiveGnosticClientTransport.map(entry(objectType: GnosticObjectType.workspaceTool)) == nil)
        #expect(LiveGnosticClientTransport.map(entry(objectType: "me.atkn.gnostic.SomethingNew")) == nil)
        #expect(LiveGnosticClientTransport.map(entry(objectType: "")) == nil)
    }

    // MARK: - Turn updates

    @Test func `text maps to append and replace`() {
        #expect(LiveGnosticClientTransport.turnUpdate(TurnUpdate(sequence: 1, kind: .assistantText, text: "Hel"))
            == .init(sequence: 1, text: .append("Hel")))
        #expect(LiveGnosticClientTransport.turnUpdate(TurnUpdate(sequence: 2, kind: .assistantTextSnapshot, text: "Hello"))
            == .init(sequence: 2, text: .replace("Hello")))
        #expect(LiveGnosticClientTransport.turnUpdate(TurnUpdate(sequence: 3, kind: .thought, text: "Hm"))
            == .init(sequence: 3, thought: "Hm"))
    }

    @Test func `tools and permissions map with typed states`() {
        let update = TurnUpdate(
            sequence: 3, kind: .toolState,
            toolStates: [TurnToolState(toolCallID: "a", title: "Shell", status: "in_progress", content: nil),
                         TurnToolState(toolCallID: "b", title: nil, status: "from the future", content: "done")],
            permissionStates: [TurnPermissionState(correlationID: "c", toolCallID: "a", title: "Write", status: "connection_lost")]
        )
        #expect(LiveGnosticClientTransport.turnUpdate(update) == .init(
            sequence: 3,
            tools: [.init(id: "a", title: "Shell", status: .inProgress), .init(id: "b", status: .unknown, content: "done")],
            permissions: [.init(id: "c", toolCallID: "a", title: "Write", status: .connectionLost)]
        ))
    }

    @Test(arguments: [
        (TurnUpdate(sequence: 1, kind: .completion, terminal: true), NetworkTurnOutcome.completed),
        (TurnUpdate(sequence: 1, kind: .completion, terminal: true, reasonCode: "endedUnspecified"), .endedUnspecified),
        (TurnUpdate(sequence: 1, kind: .cancellation, terminal: true), .cancelled),
        (TurnUpdate(sequence: 1, kind: .error, terminal: true, reasonCode: "insertionUnknown"), .insertionUnknown),
        (TurnUpdate(sequence: 1, kind: .error, text: "Gone", terminal: true, reasonCode: "acpAgentFailure"),
         .failed(reasonCode: "acpAgentFailure", message: "Gone")),
    ])
    func `a terminal update maps to its outcome`(update: TurnUpdate, outcome: NetworkTurnOutcome) {
        #expect(LiveGnosticClientTransport.turnUpdate(update).outcome == outcome)
    }

    @Test func `a retention snapshot maps every part`() {
        let update = TurnUpdate(
            sequence: 7, kind: .assistantTextSnapshot, text: "All",
            toolStates: [TurnToolState(toolCallID: "a", title: "Shell", status: "completed", content: "ok")],
            permissionStates: [TurnPermissionState(correlationID: "c", toolCallID: "a", title: "Write", status: "pending")],
            plans: [TurnPlan(planID: "p", entries: [TurnPlanEntry(content: "Look", priority: "high", status: "completed")], truncated: true)]
        )
        #expect(LiveGnosticClientTransport.turnUpdate(update) == .init(
            sequence: 7, text: .replace("All"),
            plans: [.init(id: "p", entries: [.init(content: "Look", priority: "high", status: "completed")], isTruncated: true)],
            tools: [.init(id: "a", title: "Shell", status: .completed, content: "ok")],
            permissions: [.init(id: "c", toolCallID: "a", title: "Write", status: .pending)]
        ))
    }

    @Test func `history entries map to their content`() {
        func content(_ kind: TimelineHistoryEntryKind, _ text: String? = nil, _ outcome: TurnTerminalOutcome? = nil) -> NetworkHistoryEntry.Content? {
            LiveGnosticClientTransport.historyEntry(TimelineHistoryEntry(
                clientTurnID: "t", turnSequence: 1, part: 0, kind: kind, text: text, outcome: outcome, timestamp: .now
            ))?.content
        }
        #expect(content(.prompt, "Hi") == .prompt("Hi"))
        #expect(content(.assistantText, "Hello") == .answer("Hello"))
        #expect(content(.outcome, nil, .unavailable) == .outcome(.unavailable))
        #expect(content(.outcome, nil, .failed) == .outcome(.failed(reasonCode: nil, message: nil)))
        #expect(content(.outcome) == .outcome(.endedUnspecified))
    }

    @Test func `a refusal keeps the code and the explanation of the Node`() {
        let refusal = GnosticTurnClientError.callFailed(reasonCode: "somethingNew", statusCode: 409, retryable: true, message: "Try later.")
        let error = LiveGnosticClientTransport.callError(refusal)
        #expect(error == NetworkCallError(reasonCode: "somethingNew", isRetryable: true, detail: "Try later."))
        #expect(error.localizedDescription == "Try later.")
        #expect(LiveGnosticClientTransport.callError(GnosticTurnClientError.timelineUnavailable(UUID())).isTargetMissing)
    }

    @Test func `an unknown update keeps its sequence`() {
        // The cursor must move past it, or every later update looks like a gap.
        #expect(LiveGnosticClientTransport.turnUpdate(TurnUpdate(sequence: 9, kind: "me.atkn.gnostic.something.new"))
            == .init(sequence: 9))
    }

    // MARK: - Turn updates (issue #10)

    @Test("Assistant text and snapshots map to their module-local cases")
    func mapsAssistantTextUpdates() {
        #expect(LiveGnosticClientTransport.map(TurnUpdate(
            sequence: 1,
            kind: .assistantText,
            text: "Hel"
        )) == [.textDelta("Hel")])

        #expect(LiveGnosticClientTransport.map(TurnUpdate(
            sequence: 2,
            kind: .assistantTextSnapshot,
            text: "Hello"
        )) == [.textSnapshot("Hello")])
    }

    @Test("Tool states map into module-local tool states with typed status")
    func mapsToolStates() {
        let update = TurnUpdate(
            sequence: 3,
            kind: .toolState,
            toolStates: [
                TurnToolState(toolCallID: "call-1", title: "Shell", status: "in_progress", content: nil),
                TurnToolState(toolCallID: "call-2", title: "Read", status: "completed", content: "done"),
            ]
        )
        #expect(LiveGnosticClientTransport.map(update) == [
            .toolState(GnosticTurnToolState(toolCallID: "call-1", title: "Shell", status: .inProgress)),
            .toolState(GnosticTurnToolState(toolCallID: "call-2", title: "Read", status: .completed, content: "done")),
        ])
    }

    @Test("Permission states map into module-local permission requests")
    func mapsPermissionStates() {
        let update = TurnUpdate(
            sequence: 4,
            kind: .permissionState,
            permissionStates: [
                TurnPermissionState(
                    correlationID: "corr-1",
                    toolCallID: "call-1",
                    title: "Write a file",
                    status: "pending"
                ),
            ]
        )
        #expect(LiveGnosticClientTransport.map(update) == [
            .permission(GnosticTurnPermissionRequest(
                correlationID: "corr-1",
                toolCallID: "call-1",
                title: "Write a file",
                status: .pending
            )),
        ])
    }

    @Test("Terminal updates map to completed, cancelled, and failed")
    func mapsTerminalUpdates() {
        #expect(LiveGnosticClientTransport.map(TurnUpdate(
            sequence: 5,
            kind: .completion,
            terminal: true
        )) == [.completed])

        #expect(LiveGnosticClientTransport.map(TurnUpdate(
            sequence: 6,
            kind: .cancellation,
            terminal: true
        )) == [.cancelled])

        #expect(LiveGnosticClientTransport.map(TurnUpdate(
            sequence: 7,
            kind: .error,
            text: "The backend vanished.",
            terminal: true,
            reasonCode: "backendUnavailable",
            retryable: true
        )) == [.failed(message: "The backend vanished.", retryable: true)])

        #expect(LiveGnosticClientTransport.map(TurnUpdate(
            sequence: 8,
            kind: .error,
            terminal: true,
            reasonCode: "capacityExceeded",
            retryable: false
        )) == [.failed(message: "capacityExceeded", retryable: false)])
    }

    @Test("An unknown update kind is ignored")
    func ignoresUnknownTurnUpdateKind() {
        #expect(LiveGnosticClientTransport.map(TurnUpdate(
            sequence: 9,
            kind: "me.atkn.gnostic.something.new",
            terminal: false
        )).isEmpty)
    }

    // MARK: - Workspace attachment (issue #12)

    @Test("Attachment statuses map into the module-local refusal vocabulary")
    func mapsWorkspaceAttachmentStatus() {
        #expect(LiveGnosticClientTransport.map(WorkspaceAttachmentStatus.available(
            providerID: "provider.one",
            uri: "file:///workspace"
        )) == .available(providerID: "provider.one", uri: "file:///workspace"))
        #expect(LiveGnosticClientTransport.map(WorkspaceAttachmentStatus.unavailable) == .unavailable)
        #expect(LiveGnosticClientTransport.map(WorkspaceAttachmentStatus.malformed) == .malformed)
        #expect(LiveGnosticClientTransport.map(WorkspaceAttachmentStatus.ambiguous) == .ambiguous)
        #expect(LiveGnosticClientTransport.map(WorkspaceAttachmentStatus.unsupported) == .unsupported)
    }

    @Test("Effective statuses map, failing closed for unknown values")
    func mapsWorkspaceEffectiveStatus() {
        #expect(LiveGnosticClientTransport.map(GnosticWorkspaceEffectiveStatus.available) == .available)
        #expect(LiveGnosticClientTransport.map(GnosticWorkspaceEffectiveStatus.unavailable) == .unavailable)
        #expect(LiveGnosticClientTransport.map(GnosticWorkspaceEffectiveStatus.unsupported) == .unsupported)
    }

    @Test("An unapproved attach is refused before any connection is touched")
    func unapprovedAttachRefused() async throws {
        let transport = LiveGnosticClientTransport()

        await #expect(throws: GnosticTransportError.workspaceApprovalRequired) {
            try await transport.attachWorkspace(workspaceID: UUID(), to: UUID(), approved: false)
        }
    }
}
