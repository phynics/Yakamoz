#if DEBUG
import Foundation

/// A network in memory, for snapshots of the user interface. It offers fixed objects and
/// never opens a connection.
@MainActor
public final class FixtureNetworkTransport: GnosticClientTransport {
    public let objects: [DiscoveredNetworkObject]

    public init(objects: [DiscoveredNetworkObject]) {
        self.objects = objects
    }

    public func connect(_: NetworkBrokerConfiguration) async throws {}
    public func disconnect() async {}
    public func discover() async throws {}

    public func events() async -> AsyncStream<GnosticTransportEvent> {
        let (stream, continuation) = AsyncStream<GnosticTransportEvent>.makeStream()
        for object in objects { continuation.yield(.discovered(object)) }
        return stream
    }

    public func workspaceAttachment(workspaceID _: UUID) async throws -> GnosticWorkspaceAttachment { .unavailable }
    public func workspaceEffectiveStatus(workspaceID _: UUID) async throws -> GnosticWorkspaceEffective { .unavailable }
    public func attachWorkspace(workspaceID _: UUID, to _: UUID, approved _: Bool) async throws { throw refusal }
    public func detachWorkspace(workspaceID _: UUID, from _: UUID) async throws { throw refusal }
    public func runTurn(_: GnosticTurnRequest) async throws -> AsyncStream<GnosticTurnEvent> { throw refusal }
    public func respondToPermission(correlationID _: String, approved _: Bool, request _: GnosticTurnRequest) async throws { throw refusal }

    private var refusal: GnosticTransportError { .notConnected }
}
#endif
