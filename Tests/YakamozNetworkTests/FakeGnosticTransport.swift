import Foundation
import YakamozNetwork

/// Scriptable offline ``GnosticClientTransport``. Drives every session test with
/// no broker: connect/discover can be made to fail N times, counts are exposed,
/// and events are pushed through a single buffered stream.
actor FakeGnosticTransport: GnosticClientTransport {
    private var continuation: AsyncStream<GnosticTransportEvent>.Continuation?

    private(set) var connectCount = 0
    private(set) var discoverCount = 0
    private(set) var disconnectCount = 0
    private(set) var lastConfiguration: NetworkBrokerConfiguration?

    private(set) var attachRequests: [AttachRequest] = []
    private(set) var detachRequests: [DetachRequest] = []
    private var connectFailuresRemaining = 0
    private var discoverFailuresRemaining = 0
    private var shouldGateConnect = false
    private var connectGate: CheckedContinuation<Void, Never>?

    func events() async -> AsyncStream<GnosticTransportEvent> {
        continuation?.finish()
        let pair = AsyncStream<GnosticTransportEvent>.makeStream(bufferingPolicy: .unbounded)
        continuation = pair.continuation
        return pair.stream
    }

    func connect(_ configuration: NetworkBrokerConfiguration) async throws {
        connectCount += 1
        continuation?.yield(.catalogReset)
        lastConfiguration = configuration
        if shouldGateConnect {
            shouldGateConnect = false
            await withCheckedContinuation { continuation in
                connectGate = continuation
            }
        }
        if connectFailuresRemaining > 0 {
            connectFailuresRemaining -= 1
            throw GnosticTransportError.connectionFailed("scripted connect failure")
        }
    }

    func disconnect() async {
        disconnectCount += 1
        continuation?.yield(.catalogReset)
    }

    func discover() async throws {
        discoverCount += 1
        if discoverFailuresRemaining > 0 {
            discoverFailuresRemaining -= 1
            throw GnosticTransportError.connectionFailed("scripted discover failure")
        }
    }

    /// Makes the next `connect` suspend until ``releaseConnect()`` is called.
    func gateNextConnect() {
        shouldGateConnect = true
    }

    /// Resumes a `connect` suspended by ``gateNextConnect()``.
    func releaseConnect() {
        connectGate?.resume()
        connectGate = nil
    }

    /// The next `count` connect attempts throw.
    func failNextConnects(_ count: Int) {
        connectFailuresRemaining = count
    }

    /// The next `count` discover attempts throw.
    func failNextDiscovers(_ count: Int) {
        discoverFailuresRemaining = count
    }

    /// Pushes one event to observers.
    func emit(_ event: GnosticTransportEvent) {
        continuation?.yield(event)
    }

    private var lists: [String: Result<[NetworkTimelineRef], GnosticTransportError>] = [:]
    private(set) var listRequests: [NetworkProvenance] = []
    private var listGate: CheckedContinuation<Void, Never>?
    private var shouldGateList = false

    func setList(_ result: Result<[NetworkTimelineRef], GnosticTransportError>, for provider: String) {
        lists[provider] = result
    }

    func gateNextList() { shouldGateList = true }
    func releaseList() {
        listGate?.resume()
        listGate = nil
    }

    @MainActor func setAmbiguousTimelineIDs(_: Set<UUID>) {}

    func listTimelines(on node: NetworkProvenance) async throws -> [NetworkTimelineRef] {
        listRequests.append(node)
        let result = lists[node.providerID] ?? .success([])
        if shouldGateList {
            shouldGateList = false
            await withCheckedContinuation { listGate = $0 }
        }
        return try result.get()
    }

    // MARK: - Workspaces

    private var attachmentStatuses: [UUID: GnosticWorkspaceAttachment] = [:]
    private var effectiveStatuses: [UUID: GnosticWorkspaceEffective] = [:]
    private var attachError: GnosticTransportError?
    private var detachError: GnosticTransportError?
    private var shouldGateAttach = false
    private var attachGate: CheckedContinuation<Void, Never>?

    /// Makes the next `attachWorkspace` suspend until ``releaseAttach()`` is called.
    func gateNextAttach() {
        shouldGateAttach = true
    }

    func releaseAttach() {
        attachGate?.resume()
        attachGate = nil
    }

    var isAttachWaiting: Bool { attachGate != nil }

    func setAttachment(_ status: GnosticWorkspaceAttachment, for workspaceID: UUID) {
        attachmentStatuses[workspaceID] = status
    }

    func setEffectiveStatus(_ status: GnosticWorkspaceEffective, for workspaceID: UUID) {
        effectiveStatuses[workspaceID] = status
    }

    func failNextAttach(_ error: GnosticTransportError) {
        attachError = error
    }

    func failNextDetach(_ error: GnosticTransportError) {
        detachError = error
    }

    func workspaceAttachment(workspaceID: UUID) async throws -> GnosticWorkspaceAttachment {
        attachmentStatuses[workspaceID] ?? .unavailable
    }

    func workspaceEffectiveStatus(workspaceID: UUID) async throws -> GnosticWorkspaceEffective {
        let answer = effectiveStatuses[workspaceID] ?? .unavailable
        if shouldGateStatus {
            shouldGateStatus = false
            await withCheckedContinuation { statusGate = $0 }
        }
        return answer
    }

    private var shouldGateStatus = false
    private var statusGate: CheckedContinuation<Void, Never>?
    var isStatusWaiting: Bool { statusGate != nil }
    /// The next status call waits with the answer of now, also when its task is cancelled.
    func gateNextStatus() { shouldGateStatus = true }
    func releaseStatus() {
        statusGate?.resume()
        statusGate = nil
    }

    func attachWorkspace(workspaceID: UUID, to timelineID: UUID, approved: Bool) async throws {
        guard approved else { throw GnosticTransportError.workspaceApprovalRequired }
        if shouldGateAttach {
            shouldGateAttach = false
            await withCheckedContinuation { attachGate = $0 }
        }
        if let attachError {
            self.attachError = nil
            throw attachError
        }
        attachRequests.append(AttachRequest(workspaceID: workspaceID, timelineID: timelineID, approved: approved))
    }

    func detachWorkspace(workspaceID: UUID, from timelineID: UUID) async throws {
        if let detachError {
            self.detachError = nil
            throw detachError
        }
        detachRequests.append(DetachRequest(workspaceID: workspaceID, timelineID: timelineID))
    }

    struct AttachRequest: Equatable, Sendable {
        let workspaceID: UUID
        let timelineID: UUID
        let approved: Bool
    }

    struct DetachRequest: Equatable, Sendable {
        let workspaceID: UUID
        let timelineID: UUID
    }
}
