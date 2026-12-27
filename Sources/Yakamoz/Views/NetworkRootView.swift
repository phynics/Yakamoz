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
    @Environment(\.networkInspection) private var inspection
    @SceneStorage("networkInspector.isOpen") private var inspectorOpen = false
    @SceneStorage("networkInspector.tab") private var inspectorTab: InspectorTab = .status
    @SceneStorage("window.destination") private var savedDestination: Data?
    @State private var restoration = NetworkRestoration()
    @State private var initialized = false
    @State private var quickOpen = false
    @State private var recent: [UUID] = []
    @State private var log = NetworkWireLog()
    @State private var reports = NetworkNodeReports()
    @State private var windowID = UUID()
    @State private var secondVisibilityID = UUID()
    @State private var panes = NetworkPanes()
    @State private var secondScroll = ScrollPosition(idType: String.self)
    @State private var secondFocus: UUID?
    @State private var detailWidth: CGFloat = 0
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var filterRequest: UUID?
    @State private var holderTarget: NetworkObjectKey?
    @State private var revealRequest = 0
    @State private var previous: NetworkObjectKey?
    @State private var focusRequest: UUID?
    @State private var scroll = ScrollPosition(idType: String.self)

    private var selectedTimeline: NetworkObjectKey? { panes.activeTimeline }

    private var selection: Binding<NetworkSidebarSelection?> {
        Binding(get: { panes.first }, set: select)
    }

    private func select(_ value: NetworkSidebarSelection?) {
        if value != nil { restoration.cancel() }
        holderTarget = nil
        if value == .network || value == panes.first { revealRequest += 1 }
        panes.select(value)
    }

    private func follow(_ item: NetworkSidebarSelection) {
        guard case let .timeline(key) = item, !session.ambiguousTimelineIDs.contains(key.objectID) else {
            select(item)
            return
        }
        restoration.cancel()
        panes.follow(item)
        if panes.active == .first { holderTarget = nil }
    }

    private func openBeside(_ key: NetworkObjectKey) {
        restoration.cancel()
        panes.openBeside(session.currentKey(for: key))
        if panes.active == .second { secondFocus = UUID() }
    }

    private func restoreIfReady() {
        guard restoration.isWaiting,
              let restored = restoration.resolve(in: session.catalog, complete: session.hasCompletedDiscovery)
        else { return }
        panes = restored
        savedDestination = try? JSONEncoder().encode(NetworkWindowState(restored))
    }

    private func notifySelection(_ value: NetworkSidebarSelection?) {
        if case let .timeline(key) = value, key.objectID == panes.second?.objectID {
            panes.activate(.second)
        } else { select(value) }
    }

    private var toggleSecond: (@MainActor () -> Void)? {
        guard panes.canToggle else { return nil }
        return { panes.toggle() }
    }

    private var inspected: NetworkTimelineItem? {
        guard let selectedTimeline else { return nil }
        return NetworkSidebarContent(catalog: session.catalog, openSessions: session.openSessions)
            .timelines.first { $0.id == selectedTimeline }
    }

    private var windowTitle: String {
        if let inspected { return inspected.timeline.title }
        switch panes.first {
        case .attention: return "Attention"
        case .network, .runtime, .workspace: return "Network"
        default: return "Yakamoz"
        }
    }

    private func inspect(_ tab: InspectorTab?) {
        if let tab {
            inspectorTab = tab
            inspectorOpen = true
        } else { inspectorOpen.toggle() }
    }

    private var attention: NetworkAttention {
        guard session.state.isOnline else { return NetworkAttention() }
        return timelines.attention(in: .init(catalog: session.catalog, openSessions: session.openSessions))
    }

    @State private var dialogs = NetworkTimelineDialogs()

    @ViewBuilder
    private func destination(_ network: NetworkSidebarSelection, pane: NetworkPanes.Pane) -> some View {
        NetworkDetailView(
            network: network, session: session, timelines: timelines, reports: reports, dialogs: dialogs,
            selection: selection, pane: pane, split: panes.second != nil, activate: { panes.activate(pane) },
            scroll: pane == .first ? $scroll : $secondScroll,
            focusRequest: pane == .first ? $focusRequest : $secondFocus,
            previous: previous, attention: attention, holderTarget: $holderTarget,
            revealRequest: revealRequest, follow: follow
        )
    }

    private var detail: some View {
        HStack(spacing: 0) {
            NetworkPane(isSplit: panes.second != nil, isActive: panes.active == .first, activate: { panes.activate(.first) }) {
                if restoration.isWaiting && session.state.isActive {
                    RestoringTimelinesView()
                } else if let first = panes.first {
                    destination(first, pane: .first)
                } else {
                    NetworkWelcomeView(session: session) { dialogs.create() }
                }
            }
            if let second = panes.second {
                Divider()
                NetworkPane(isSplit: true, isActive: panes.active == .second, activate: { panes.activate(.second) }) {
                    destination(.timeline(second), pane: .second)
                }
            }
        }
    }

    var body: some View {
        let page = attention
        NavigationSplitView(columnVisibility: $columns) {
            NetworkSidebar(session: session, timelines: timelines, dialogs: dialogs, reports: reports, groupedByNode: groupedByNode,
                           selection: selection, filterRequest: $filterRequest, openBeside: openBeside) {
                panes.activate(.first)
                focusRequest = UUID()
            }
            .navigationTitle("Yakamoz")
            .navigationSplitViewColumnWidth(min: 220, ideal: 280)
        } detail: {
            // Measure the space proposed by the split view, even when the two
            // minimum pane widths temporarily exceed it during a resize.
            GeometryReader { space in
                detail.frame(width: space.size.width, height: space.size.height)
            }
                .navigationTitle(windowTitle)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { detailWidth = $0 }
                .onChange(of: [detailWidth, panes.second == nil ? 0 : 1, inspectorOpen ? 1 : 0]) {
                    guard panes.second != nil, detailWidth > 0, detailWidth < 721 else { return }
                    if inspectorOpen { inspectorOpen = false }
                    else { columns = .detailOnly }
                }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Inspector", systemImage: "sidebar.trailing") { inspect(nil) }
                        .help("Toggle Inspector (⌘I)")
                }
                let count = page.approvals.count
                if count > 0 {
                    ToolbarItem(placement: .primaryAction) {
                        Button { select(.attention) } label: {
                            Label("\(count)", systemImage: "hand.raised.fill").labelStyle(.titleAndIcon)
                        }
                        .accessibilityLabel("Attention, \(count) pending requests")
                    }
                }
            }
        }
        .background {
            NetworkTimelineDialogsView(
                dialogs: dialogs, session: session, actions: actions, onOpen: { select(.timeline($0)); focusRequest = UUID() }
            )
        }
        .sheet(isPresented: $quickOpen) {
            QuickOpenView(session: session, timelines: timelines, recent: recent, primary: panes.primaryTimeline) { item, beside in
                if beside, case let .timeline(key) = item { openBeside(key) }
                else { follow(item) }
            }
        }
        .inspector(isPresented: $inspectorOpen) {
            if let inspection {
                NetworkInspectorView(timeline: inspected, session: session, transport: inspection, log: log, tab: $inspectorTab)
                    .inspectorColumnWidth(min: 280, ideal: 340, max: 640)
            }
        }
        .task(id: session.state.isOnline) {
            if session.state.isOnline, let inspection { await log.record(from: inspection) }
            else { log.clear() }
        }
        .onChange(of: selectedTimeline, initial: true) { _, key in
            if let id = key?.objectID {
                recent.removeAll { $0 == id }
                recent.insert(id, at: 0)
                recent = Array(recent.prefix(20))
            }
            log.scope = key.map { .timeline($0.objectID) } ?? .everything
        }
        .onChange(of: session.catalog.keys.map(\.providerID).sorted()) {
            reports.retain(NetworkNode.groups(in: session.catalog))
        }
        .background(ApprovalWindowLink(selection: Binding(get: { panes.first }, set: notifySelection),
                                       secondID: panes.second?.objectID))
        .focusedSceneValue(\.windowCommands, WindowCommands(
            dialogs: dialogs, selectedTimeline: selectedTimeline,
            showQuickOpen: { quickOpen = true }, toggleSecond: toggleSecond, inspect: inspect, showNetwork: { select(.network) },
            reports: reports, showAttention: { select(.attention) },
            filterTimelines: {
                columns = .all
                filterRequest = UUID()
            }
        ))
        .onAppear {
            guard !initialized else { return }
            initialized = true
            if let initialTimeline {
                select(.timeline(initialTimeline))
            } else if let savedDestination, let state = try? JSONDecoder().decode(NetworkWindowState.self, from: savedDestination) {
                restoration = NetworkRestoration(state)
                restoreIfReady()
            }
        }
        .onChange(of: restoration.isWaiting ? session.catalog : nil) { restoreIfReady() }
        .onChange(of: session.hasCompletedDiscovery) { restoreIfReady() }
        .onChange(of: panes) {
            if initialized && !restoration.isWaiting {
                savedDestination = try? JSONEncoder().encode(NetworkWindowState(panes))
            }
        }
        .onChange(of: panes.first) { old, new in
            if new == .attention, case let .timeline(key) = old { previous = key }
            if case let .timeline(key) = new, old != .attention || previous?.objectID != key.objectID {
                if old?.key?.objectID != key.objectID { scroll = ScrollPosition(idType: String.self) }
            }
            if new != .attention { previous = nil }
        }
        .onChange(of: panes.second) { old, new in
            if old?.objectID != new?.objectID { secondScroll = ScrollPosition(idType: String.self) }
        }
        .onChange(of: [panes.primaryTimeline, panes.second, panes.lastSecond].map { $0.map(session.currentKey(for:)) }) {
            panes.refresh(session.currentKey(for:))
        }
        .onChange(of: active && phase == .active ? panes.second?.objectID : nil, initial: true) { _, id in
            timelines.setVisibleTimeline(id, in: secondVisibilityID)
        }
        .onChange(of: active && phase == .active ? panes.primaryTimeline?.objectID : nil, initial: true) { _, id in
            timelines.setVisibleTimeline(id, in: windowID)
        }
        .onDisappear {
            timelines.setVisibleTimeline(nil, in: windowID)
            timelines.setVisibleTimeline(nil, in: secondVisibilityID)
        }
        // Close detaches the model that the windows share, so each of them must leave it.
        .onChange(of: session.closedKeys) { old, new in
            if let previous, NetworkSidebarSelection.timeline(previous).isClosed(by: new.dropFirst(old.count)) { self.previous = nil }
            panes.close(Array(new.dropFirst(old.count)))
        }
    }
}

struct RestoringTimelinesView: View {
    var body: some View {
        ContentUnavailableView("Looking for Saved Timelines", systemImage: "network",
                               description: Text("Waiting for the first discovery to finish."))
    }
}

struct NetworkPane<Content: View>: View {
    let isSplit: Bool
    let isActive: Bool
    let activate: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .frame(minWidth: isSplit ? 360 : 0, maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { activate() })
            .overlay(alignment: .top) {
                if isSplit && isActive { Rectangle().fill(Color.accentColor).frame(height: 2).allowsHitTesting(false) }
            }
    }
}

/// The detail of one selected network object.
struct NetworkDetailView: View {
    let network: NetworkSidebarSelection
    let session: NetworkClientSession
    let timelines: NetworkTimelineStore
    let reports: NetworkNodeReports
    let dialogs: NetworkTimelineDialogs
    @Binding var selection: NetworkSidebarSelection?
    let pane: NetworkPanes.Pane
    let split: Bool
    let activate: () -> Void

    @Binding var scroll: ScrollPosition
    @Binding var focusRequest: UUID?
    let previous: NetworkObjectKey?
    let attention: NetworkAttention
    @Binding var holderTarget: NetworkObjectKey?
    let revealRequest: Int
    let follow: (NetworkSidebarSelection) -> Void
    @Environment(\.networkWorkspaceController) private var workspaceController

    private var coverage: NetworkAttentionCoverage {
        guard session.state.isOnline else { return .unavailable }
        if session.hasIncompleteTimelineList { return .incomplete }
        return session.turnDiscovery?.coverage ?? .unavailable
    }

    /// Runtime and Workspace links reveal their disclosure on the Network page.
    var body: some View {
        let openTimeline: (NetworkObjectKey) -> Void = { selection = .timeline($0) }
        switch network {
        case .network, .runtime, .workspace:
            NetworkPage(session: session, reports: reports, dialogs: dialogs,
                        target: network == .network ? holderTarget.map(NetworkSidebarSelection.timeline) : network,
                        revealRequest: revealRequest, clearTarget: { selection = .network },
                        open: { follow(.timeline($0)) })
        case .attention:
            NetworkAttentionView(page: attention, coverage: coverage, back: previous.map { key in
                { openTimeline(session.currentKey(for: key)) }
            }, canRetry: { item in
                let index = NetworkCompositionCatalog(session.catalog, effective: workspaceController?.effectiveStatuses ?? [:])
                return session.canEditTimeline(item.id) && !item.timeline.isArchived
                    && session.composition(of: item.timeline, in: index).hold == nil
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
                        pane: pane, split: split, activate: activate,
                        create: { dialogs.create() },
                        show: { target in
                            selection = target
                            if target == .network { holderTarget = key }
                        },
                        focusRequest: $focusRequest, scroll: $scroll
                    )
                    // Preserve the draft when a restarted Node changes provider ID.
                    .id(key.objectID)
                }
            }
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
