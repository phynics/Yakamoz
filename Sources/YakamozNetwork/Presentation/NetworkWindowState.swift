import Foundation

/// The private state of a Scene stores identities and layout only. Never encode
/// the catalog, provider addresses, recent list, queries, drafts or events.
public struct NetworkWindowState: Codable, Equatable, Sendable {
    fileprivate enum Destination: String, Codable { case attention, network, timeline, runtime, workspace }
    fileprivate let page: Destination?
    fileprivate let firstID: UUID?
    fileprivate let secondID: UUID?
    fileprivate let activeSecond: Bool

    public init(_ panes: NetworkPanes) {
        page = switch panes.first {
        case .attention: .attention
        case .network: .network
        case .timeline: .timeline
        case .runtime: .runtime
        case .workspace: .workspace
        case nil: nil
        }
        firstID = panes.first?.key?.objectID
        secondID = panes.second?.objectID
        activeSecond = panes.active == .second
    }
}

/// A one-shot request. A missing or ambiguous object never brings a window
/// back to an old selection after discovery completes or the user takes over.
public struct NetworkRestoration: Sendable {
    private var saved: NetworkWindowState?
    public init(_ saved: NetworkWindowState? = nil) { self.saved = saved }
    public var isWaiting: Bool { saved != nil }
    public mutating func cancel() { saved = nil }

    public mutating func resolve(in catalog: NetworkCatalogState, complete: Bool) -> NetworkPanes? {
        guard let state = saved else { return nil }
        func unique(_ id: UUID?, in keys: some Sequence<NetworkObjectKey>) -> NetworkObjectKey? {
            guard let id else { return nil }
            let matches = keys.filter { $0.objectID == id }
            return matches.count == 1 ? matches.first : nil
        }
        let first: NetworkObjectKey? = switch state.page {
        case .timeline: unique(state.firstID, in: catalog.timelines.keys)
        case .runtime: unique(state.firstID, in: catalog.runtimes.keys)
        case .workspace: unique(state.firstID, in: catalog.workspaces.keys)
        default: nil
        }
        let second = unique(state.secondID, in: catalog.timelines.keys)
        if !complete && ((state.firstID != nil && first == nil) || (state.secondID != nil && second == nil)) {
            return nil
        }
        saved = nil
        var panes = NetworkPanes()
        switch state.page {
        case .attention: panes.select(.attention)
        case .network: panes.select(.network)
        case .runtime: panes.select(first.map(NetworkSidebarSelection.runtime) ?? .network)
        case .workspace: panes.select(first.map(NetworkSidebarSelection.workspace) ?? .network)
        case .timeline: panes.select((first ?? second).map(NetworkSidebarSelection.timeline))
        case nil: break
        }
        if let second { panes.openBeside(second) }
        panes.activate(state.activeSecond ? .second : .first)
        return panes
    }
}
