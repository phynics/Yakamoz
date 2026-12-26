import SwiftUI
import YakamozNetwork

/// The window: the sidebar of the network, and the detail of the selected object.
struct NetworkRootView: View {
    let session: NetworkClientSession
    let timelines: NetworkTimelineStore
    let actions: any NetworkTimelineActions

    var initialTimeline: NetworkObjectKey?
    @Environment(\.appearsActive) private var active
    @Environment(\.scenePhase) private var phase
    @State private var windowID = UUID()
    @State private var focusRequest: UUID?

    private var selectedTimeline: NetworkObjectKey? {
        if case let .timeline(key) = selection { return key }
        return nil
    }

    @State private var selection: NetworkSidebarSelection?
    @State private var dialogs = NetworkTimelineDialogs()

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                NetworkSidebarSection(session: session, timelines: timelines, dialogs: dialogs)
            }
            .onKeyPress(.return) {
                guard selectedTimeline != nil else { return .ignored }
                focusRequest = UUID()
                return .handled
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
                        network: selection, session: session, timelines: timelines, selection: $selection,
                        focusRequest: $focusRequest
                    )
                } else {
                    NetworkWelcomeView(session: session) { dialogs.isCreating = true }
                }
            }
        }
        .focusedSceneValue(\.windowCommands, WindowCommands(
            dialogs: dialogs, selectedTimeline: selectedTimeline
        ))
        .onAppear {
            if let initialTimeline, selection == nil { selection = .timeline(initialTimeline) }
        }
        .onChange(of: active && phase == .active ? selectedTimeline?.objectID : nil, initial: true) { _, id in
            timelines.setVisibleTimeline(id, in: windowID)
        }
        .onDisappear { timelines.setVisibleTimeline(nil, in: windowID) }
        // Close detaches the model that the windows share, so each of them must leave it.
        .onChange(of: session.closedKeys) { old, new in
            if selection?.isClosed(by: new.dropFirst(old.count)) == true { selection = nil }
        }
    }
}

/// The detail of one selected network object.
struct NetworkDetailView: View {
    let network: NetworkSidebarSelection
    let session: NetworkClientSession
    let timelines: NetworkTimelineStore
    @Binding var selection: NetworkSidebarSelection?

    @Binding var focusRequest: UUID?

    /// Timelines open the network chat; Runtimes and Workspaces open detail surfaces whose
    /// timeline links route back through the sidebar selection.
    var body: some View {
        let openTimeline: (NetworkObjectKey) -> Void = { selection = .timeline($0) }
        switch network {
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
                        focusRequest: $focusRequest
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
