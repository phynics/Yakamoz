#if DEBUG
import Foundation

/// A network in memory, for snapshots of the user interface. It answers from fixed data
/// and never opens a connection.
@MainActor
public final class FixtureNetworkTransport: GnosticClientTransport, NetworkTurnTransport, NetworkHistoryTransport, NetworkTimelineActions, NetworkInspectionTransport {
    public let objects: [DiscoveredNetworkObject]
    public let page: NetworkHistoryPage
    /// The updates of the Turn that `page` shows as running.
    public let runningUpdates: [NetworkTurnUpdate]
    /// Set it to `false` for a Node that is slow to create a Timeline.
    public var answersCreate = true
    /// `nil` for a Node that is slow to answer.
    public var projectRoots: Result<[String], NetworkCallError>? = .success(["/Users/me/projects"])
    public nonisolated let maximumPromptBytes = 1400

    public init(objects: [DiscoveredNetworkObject], page: NetworkHistoryPage, runningUpdates: [NetworkTurnUpdate] = []) {
        self.objects = objects
        self.page = page
        self.runningUpdates = runningUpdates
    }

    public func connect(_: NetworkBrokerConfiguration) async throws {}
    public func disconnect() async {}
    public func discover() async throws {}

    public var failsTimelineList = false

    public func setAmbiguousTimelineIDs(_: Set<UUID>) {}

    public func listTimelines(on node: NetworkProvenance) async throws -> [NetworkTimelineRef] {
        if failsTimelineList { throw NetworkCallError(reasonCode: "invalidResponse") }
        return objects.compactMap {
            guard case let .timeline(timeline) = $0, timeline.key.providerID == node.providerID else { return nil }
            return timeline
        }
    }

    public func events() async -> AsyncStream<GnosticTransportEvent> {
        let (stream, continuation) = AsyncStream<GnosticTransportEvent>.makeStream()
        for object in objects { continuation.yield(.discovered(object)) }
        return stream
    }

    public func history(timelineID _: UUID, from _: NetworkHistoryAnchor) async throws -> NetworkHistoryPage { page }

    public func turnUpdates(_: NetworkTurnAddress) async throws -> AsyncThrowingStream<NetworkTurnUpdate, any Error> {
        AsyncThrowingStream { _ in }
    }

    public func replayTurn(_: NetworkTurnAddress, after cursor: Int) async throws -> NetworkTurnReplayPage {
        NetworkTurnReplayPage(updates: runningUpdates.filter { $0.sequence > cursor })
    }

    public func runTurn(_: NetworkTurnAddress, prompt _: String) async throws { throw refusal }
    public func cancelTurn(_: NetworkTurnAddress) async throws -> Bool { throw refusal }
    public func answerPermission(_: String, approved _: Bool, in _: NetworkTurnAddress) async throws {}

    public func projectRoots(runtimeInstanceID _: UUID) async throws -> [String] {
        while projectRoots == nil { try await Task.sleep(for: .seconds(3600)) }
        return try projectRoots?.get() ?? []
    }
    public func createTimeline(title _: String, runtimeInstanceID _: UUID, projectPath _: String?) async throws -> UUID {
        if !answersCreate { try await Task.sleep(for: .seconds(3600)) }
        throw NetworkCallError(reasonCode: "callTimedOut", isRetryable: true)
    }
    public func renameTimeline(_: UUID, to _: String) async throws { throw refusal }
    public func workspaceAttachment(workspaceID _: UUID) async throws -> GnosticWorkspaceAttachment { .unavailable }
    public func workspaceEffectiveStatus(workspaceID: UUID) async throws -> GnosticWorkspaceEffective {
        for case let .workspace(workspace) in objects where workspace.key.objectID == workspaceID {
            return workspace.isAvailable ? .available : .unavailable
        }
        return .unavailable
    }
    public func attachWorkspace(workspaceID _: UUID, to _: UUID, approved _: Bool) async throws { throw refusal }
    public func detachWorkspace(workspaceID _: UUID, from _: UUID) async throws { throw refusal }

    public func wireEvents() async throws -> AsyncStream<NetworkWireEvent> {
        AsyncStream { continuation in
            for index in 1 ... 3 {
                continuation.yield(NetworkWireEvent(
                    kind: "channel", sourceID: "node.fixture", channelID: "turn.updates", payload: #"{"sequence":\#(index)}"#
                ))
            }
        }
    }

    public var silentProviders: Set<String> = []

    public func nodeDiagnostics(providerID: String) async throws -> NetworkNodeDiagnostics {
        if silentProviders.contains(providerID) { throw NetworkCallError(reasonCode: "callTimedOut") }
        return NetworkNodeDiagnostics(nodeID: nil, running: 2, completed: 31, cleanupFailures: 0, problems: [:], names: [:])
    }

    public func timelineDiagnostics(_: UUID) async throws -> NetworkTimelineDiagnostics {
        NetworkTimelineDiagnostics(
            sessionState: "resumable", contextWasLost: false, sessionMessage: nil, journalState: "writable", journalMessage: nil
        )
    }

    private var refusal: NetworkCallError { NetworkCallError(reasonCode: "timelineBusy", isRetryable: true) }
}
#endif
