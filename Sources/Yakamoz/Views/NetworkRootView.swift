import SwiftUI
import YakamozNetwork

/// The window: the sidebar of the network, and the detail of the selected object.
struct NetworkRootView: View {
    let session: NetworkClientSession
    let timelines: NetworkTimelineStore
    let actions: any NetworkTimelineActions
    let groupedByNode: Bool

    var initialTimeline: NetworkObjectKey?
    @Environment(\.appearsActive) private var active
    @Environment(\.scenePhase) private var phase
    @State private var reports = NetworkNodeReports()
    @State private var windowID = UUID()
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var filterRequest: UUID?
    @State private var previous: NetworkObjectKey?
    @State private var focusRequest: UUID?
    @State private var scroll = ScrollPosition(idType: String.self)

    private var selectedTimeline: NetworkObjectKey? {
        if case let .timeline(key) = selection { return key }
        return nil
    }

    private var attention: NetworkAttention {
        guard session.state.isOnline else { return NetworkAttention() }
        return timelines.attention(in: .init(catalog: session.catalog, openSessions: session.openSessions))
    }

    @State private var selection: NetworkSidebarSelection?
    @State private var dialogs = NetworkTimelineDialogs()

    var body: some View {
        let page = attention
        NavigationSplitView(columnVisibility: $columns) {
            NetworkSidebar(session: session, timelines: timelines, dialogs: dialogs, reports: reports, groupedByNode: groupedByNode,
                           selection: $selection, filterRequest: $filterRequest) {
                focusRequest = UUID()
            }
            .background {
                NetworkTimelineDialogsView(
                    dialogs: dialogs, session: session, actions: actions, onOpen: { selection = .timeline($0); focusRequest = UUID() }
                )
            }
            .navigationTitle("Yakamoz")
            .navigationSplitViewColumnWidth(min: 220, ideal: 280)
        } detail: {
            Group {
                if let selection {
                    NetworkDetailView(
                        network: selection, session: session, timelines: timelines, reports: reports, selection: $selection,
                        scroll: $scroll, focusRequest: $focusRequest, previous: previous, attention: page
                    )
                } else {
                    NetworkWelcomeView(session: session) { dialogs.isCreating = true }
                }
            }
            .toolbar {
                let count = page.approvals.count
                if count > 0 {
                    ToolbarItem(placement: .primaryAction) {
                        Button { selection = .attention } label: {
                            Label("\(count)", systemImage: "hand.raised.fill").labelStyle(.titleAndIcon)
                        }
                        .accessibilityLabel("Attention, \(count) pending requests")
                    }
                }
            }
        }
        .onChange(of: session.catalog.keys.map(\.providerID).sorted()) {
            reports.retain(NetworkNode.groups(in: session.catalog))
        }
        .background(ApprovalWindowLink(selection: $selection))
        .focusedSceneValue(\.windowCommands, WindowCommands(
            dialogs: dialogs, selectedTimeline: selectedTimeline,
            showNetwork: { selection = .network }, reports: reports, showAttention: { selection = .attention },
            filterTimelines: {
                columns = .all
                filterRequest = UUID()
            }
        ))
        .onAppear {
            if let initialTimeline, selection == nil { selection = .timeline(initialTimeline) }
        }
        .onChange(of: selection) { old, new in
            if new == .attention, case let .timeline(key) = old { previous = key }
            if case let .timeline(key) = new, old != .attention || previous?.objectID != key.objectID {
                if old?.key?.objectID != key.objectID { scroll = ScrollPosition(idType: String.self) }
            }
            if new != .attention { previous = nil }
        }
        .onChange(of: active && phase == .active ? selectedTimeline?.objectID : nil, initial: true) { _, id in
            timelines.setVisibleTimeline(id, in: windowID)
        }
        .onDisappear { timelines.setVisibleTimeline(nil, in: windowID) }
        // Close detaches the model that the windows share, so each of them must leave it.
        .onChange(of: session.closedKeys) { old, new in
            if let previous, NetworkSidebarSelection.timeline(previous).isClosed(by: new.dropFirst(old.count)) { self.previous = nil }
            if selection?.isClosed(by: new.dropFirst(old.count)) == true { selection = nil }
        }
    }
}

/// The detail of one selected network object.
struct NetworkDetailView: View {
    let network: NetworkSidebarSelection
    let session: NetworkClientSession
    let timelines: NetworkTimelineStore
    let reports: NetworkNodeReports
    @Binding var selection: NetworkSidebarSelection?

    @Binding var scroll: ScrollPosition
    @Binding var focusRequest: UUID?
    let previous: NetworkObjectKey?
    let attention: NetworkAttention

    private var coverage: NetworkAttentionCoverage {
        guard session.state.isOnline else { return .unavailable }
        if session.hasIncompleteTimelineList { return .incomplete }
        return session.turnDiscovery?.coverage ?? .unavailable
    }

    /// Timelines open the network chat; Runtimes and Workspaces open detail surfaces whose
    /// timeline links route back through the sidebar selection.
    var body: some View {
        let openTimeline: (NetworkObjectKey) -> Void = { selection = .timeline($0) }
        switch network {
        case .network:
            NetworkPage(session: session, timelines: timelines, reports: reports, open: openTimeline)
        case .attention:
            NetworkAttentionView(page: attention, coverage: coverage, back: previous.map { key in
                { openTimeline(session.currentKey(for: key)) }
            }, open: openTimeline)
        case let .timeline(key):
            Group {
                if session.ambiguousTimelineIDs.contains(key.objectID) {
                    ContentUnavailableView(
                        "Timeline ID Conflict", systemImage: "exclamationmark.triangle",
                        description: Text("More than one Node offers this Timeline ID. Try again when only one Node offers it.")
                    )
                } else if session.object(for: key) == nil {
                    ContentUnavailableView("Timeline Unavailable", systemImage: "wifi.slash")
                } else {
                    NetworkChatView(
                        key: key, session: session, model: timelines.model(for: key.objectID),
                        focusRequest: $focusRequest, scroll: $scroll
                    )
                    // Preserve the draft when a restarted Node changes provider ID.
                    .id(key.objectID)
                }
            }
            .onChange(of: session.currentKey(for: key)) { openTimeline($1) }
        case let .runtime(key):
            NetworkRuntimeDetailView(key: key, session: session, onOpenTimeline: openTimeline)
                .onChange(of: session.currentKey(for: key)) { selection = .runtime($1) }
        case let .workspace(key):
            NetworkWorkspaceDetailView(key: key, session: session, onOpenTimeline: openTimeline)
                .onChange(of: session.currentKey(for: key)) { selection = .workspace($1) }
        }
    }
}

/// Shown when nothing is selected: the next step to reach a Timeline.
struct NetworkWelcomeView: View {
    let session: NetworkClientSession
    var create: () -> Void = {}

    var body: some View {
        switch session.state {
        case .disabled:
            ContentUnavailableView {
                Label("Connect to a Gnostic Network", systemImage: "network")
            } description: {
                Text("Yakamoz shows the Timelines of the Nodes on your network and runs Turns on them. You need the address and the namespace of the \(session.configuration.transport.endpoint).")
            } actions: {
                SettingsLink { Text("Set Up the Connection…") }
                    .buttonStyle(.borderedProminent)
            }
        case .connecting, .retrying:
            ContentUnavailableView {
                ProgressView()
            } description: {
                Text(session.state.label)
            }
        case let .failed(reason):
            ContentUnavailableView {
                Label("Not Connected", systemImage: "exclamationmark.triangle")
            } description: {
                Text(reason)
            } actions: {
                Button("Try Again") { Task { await session.reconnect() } }
                SettingsLink { Text("Settings…") }
            }
        case .online:
            let empty = session.catalog.timelines.isEmpty
            ContentUnavailableView {
                Label(empty ? "No Timelines Yet" : "No Timeline Selected", systemImage: "bubble.left.and.bubble.right")
            } description: {
                Text(empty ? "Create a Timeline on an available Runtime." : "Choose a Timeline in the sidebar.")
            } actions: {
                if session.canCreateTimeline {
                    Button("New Timeline…", action: create).buttonStyle(.borderedProminent)
                }
            }
        }
    }
}
