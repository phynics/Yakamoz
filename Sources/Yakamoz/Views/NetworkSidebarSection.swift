import SwiftUI
import YakamozNetwork

/// The query belongs to this window. Keep the field outside the scrolling list
/// so it is reachable even at the end of a large catalog.
struct NetworkSidebar: View {
    let session: NetworkClientSession
    let timelines: NetworkTimelineStore
    let dialogs: NetworkTimelineDialogs
    var reports: NetworkNodeReports?
    let groupedByNode: Bool
    @Binding var selection: NetworkSidebarSelection?
    @Binding var filterRequest: UUID?
    @State var filter = ""
    let focusComposer: () -> Void
    @FocusState private var filtering: Bool

    private var listSelection: Binding<NetworkSidebarSelection?> {
        Binding(get: { selection }, set: { value in
            // Hiding the selected row while typing must not close its transcript.
            if value != nil || filter.isEmpty { selection = value }
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            List(selection: listSelection) {
                NetworkSidebarSection(session: session, timelines: timelines, dialogs: dialogs, reports: reports,
                                      groupedByNode: groupedByNode, filter: filter)
            }
            .listStyle(.sidebar)
            .onKeyPress(.return) {
                guard case .timeline = selection else { return .ignored }
                focusComposer()
                return .handled
            }
            if session.state.isOnline {
                Divider()
                filterField.padding(10)
            }
        }
    }

    private var filterField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Filter Timelines", text: $filter)
                .textFieldStyle(.plain)
                .accessibilityLabel("Filter Timelines")
                .focused($filtering)
                .onExitCommand {
                    if filter.isEmpty { filtering = false } else { filter = "" }
                }
            if filter.isEmpty {
                Text("⌘F").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            } else {
                Button("Clear Filter", systemImage: "xmark.circle.fill") {
                    filter = ""
                    filtering = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Clear Filter")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
        .overlay {
            if filtering { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.accentColor, lineWidth: 2) }
        }
        .onChange(of: filterRequest, initial: true) { _, request in
            if request != nil {
                filtering = true
                filterRequest = nil
            }
        }
    }
}

/// Connection and Attention remain reachable even when discovery is empty.
struct NetworkSidebarSection: View {
    @Environment(\.openWindow) private var openWindow
    let session: NetworkClientSession
    let timelines: NetworkTimelineStore
    /// The list that contains this section shows them with ``NetworkTimelineDialogsView``.
    let dialogs: NetworkTimelineDialogs
    var reports: NetworkNodeReports?
    var groupedByNode = false
    var filter = ""

    private var content: NetworkSidebarContent {
        NetworkSidebarContent(catalog: session.catalog, openSessions: session.openSessions)
    }

    var body: some View {
        let content = content
        let config = session.configuration
        let approvals = session.state.isOnline ? timelines.attention(in: content).approvals : []
        HStack {
            Label {
                Text("\(config.transport.name) · \(session.state.shortLabel)")
            } icon: {
                Image(systemName: session.state.symbolName).foregroundStyle(session.state.tint)
            }
            .labelStyle(.titleAndIcon)
            Spacer()
            if session.state.isOnline {
                Button("Refresh Network", systemImage: "arrow.clockwise") {
                    reports?.revision += 1
                    Task { await session.forceRefresh() }
                }
                    .help("Refresh Network")
                Button("New Timeline", systemImage: "plus") { dialogs.isCreating = true }
                    .help("New Timeline").disabled(session.usableRuntimes.isEmpty)
            }
        }
        .buttonStyle(.borderless)
        .labelStyle(.iconOnly)
        .help("\(config.host):\(config.port) · \(config.namespace)")
        .selectionDisabled()
        if let reason = session.state.failureMessage {
            statusRow(reason, systemImage: "exclamationmark.triangle")
            Button("Retry") { Task { await session.reconnect() } }.buttonStyle(.link)
        }
        if !session.state.isActive {
            SettingsLink { Text("Open Network Settings…") }.buttonStyle(.link)
        }
        sidebarLabel("Attention", systemImage: "hand.raised")
            .badge(approvals.count)
            .tag(NetworkSidebarSelection.attention)
        let nodes = session.state.isOnline ? NetworkNode.groups(in: session.catalog) : []
        HStack {
            sidebarLabel("Network", systemImage: "network")
            if reports?.hasWarnings(in: nodes) == true || nodes.contains(where: { $0.hasWarning }) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .accessibilityLabel("Network requires attention")
            }
            Spacer()
            if session.state.isOnline { Text(nodes.count, format: .number).foregroundStyle(.secondary) }
        }
        .tag(NetworkSidebarSelection.network)

        if session.state.isOnline {
            let list = content.timelineList(groupedByNode: groupedByNode, filter: filter,
                                            waiting: Set(approvals.map(\.item.id)))
            Section("Timelines") {
                if session.hasIncompleteTimelineList {
                    statusRow("Some Timelines may be missing. Refresh to try again.", systemImage: "exclamationmark.triangle")
                }
                if list.noMatches {
                    statusRow(approvals.isEmpty ? "No matching Timelines." : "No matches. Showing pending approvals.",
                              systemImage: "magnifyingglass")
                } else if content.timelines.isEmpty && !session.hasIncompleteTimelineList {
                    statusRow("No Timelines on this network yet.", systemImage: "antenna.radiowaves.left.and.right.slash")
                }
                ForEach(list.groups) { group in
                    if let title = group.title {
                        Text(title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .help(title)
                            .accessibilityAddTraits(.isHeader)
                            .selectionDisabled()
                    }
                    ForEach(group.timelines) { item in
                        timelineRow(item)
                    }
                }
            }
        }

        if session.state.isOnline, !content.runtimes.isEmpty {
            Section("Runtimes") {
                ForEach(content.runtimes) { runtime in
                    let status = NetworkEntityStatus.of(runtime, isOffline: content.isOffline(runtime.key))
                    HStack(spacing: 6) {
                        sidebarLabel(runtime.name, systemImage: "cpu")
                        Spacer(minLength: 0)
                        if status != .live { NetworkStatusDot(status: status) }
                    }
                    .help([runtime.provenance.displayName, status.explanation].compactMap(\.self).joined(separator: "\n"))
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(runtime.name), \(status.label)")
                    .contextMenu { closeButton(.runtime(runtime.key)) }
                    .tag(NetworkSidebarSelection.runtime(runtime.key))
                }
            }
        }

        if session.state.isOnline, !content.workspaces.isEmpty {
            Section("Workspaces") {
                ForEach(content.workspaces) { workspace in
                    NetworkWorkspaceRow(
                        workspace: workspace,
                        status: .of(workspace, isOffline: content.isOffline(workspace.key))
                    )
                    .contextMenu {
                        Button("Copy URI") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(workspace.uri, forType: .string)
                        }
                        closeButton(.workspace(workspace.key))
                    }
                    .tag(NetworkSidebarSelection.workspace(workspace.key))
                }
            }
        }
    }

    private func timelineRow(_ item: NetworkTimelineItem) -> some View {
        NetworkTimelineRow(item: item, activity: timelines.activity(for: item), startedAt: timelines.runningSince(item),
                           groupedByNode: groupedByNode)
            .contextMenu {
                Button("Open in New Window") { openWindow(value: TimelineWindow(key: item.id)) }
                Button("Rename…") { dialogs.rename(item.timeline) }
                    .disabled(!session.canEditTimeline(item.id))
                closeButton(.timeline(item.id))
            }
            .tag(NetworkSidebarSelection.timeline(item.id))
    }

    /// Only this app forgets the object. No Node operation deletes a Timeline.
    private func closeButton(_ item: NetworkSidebarSelection) -> some View {
        Button("Close") {
            guard let key = item.key else { return }
            session.closeSession(key)
            if case let .timeline(key) = item { timelines.close(key.objectID) }
        }
        .disabled(item.key.flatMap { session.openSessions[$0] } == nil)
    }

    private func sidebarLabel(_ text: String, systemImage: String) -> some View {
        Label { Text(text) } icon: {
            Image(systemName: systemImage).foregroundStyle(Color.secondary)
        }
    }

    private func statusRow(_ text: String, systemImage: String) -> some View {
        sidebarLabel(text, systemImage: systemImage)
            .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
            .font(.callout)
            .foregroundStyle(.secondary)
            .selectionDisabled()
    }
}

/// A Gnostic Timeline row.
struct NetworkTimelineRow: View {
    let item: NetworkTimelineItem
    let activity: NetworkTimelineActivity
    let startedAt: Date?
    var groupedByNode = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var timeline: NetworkTimelineRef { item.timeline }

    var body: some View {
        HStack(spacing: 8) {
            indicator.frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(timeline.title)
                    .fontWeight(activity == .finished ? .semibold : .regular)
                    .foregroundStyle(activity == .offline ? .secondary : .primary)
                Text(groupedByNode ? (item.runtime?.name ?? "No Runtime") : item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            trailing
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .padding(.vertical, 2)
        .help([timeline.provenance.displayName, activity.label, item.status.explanation].compactMap(\.self).joined(separator: "\n"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([timeline.title, item.subtitle, activity.label, flags].compactMap(\.self).joined(separator: ", "))
    }

    private var flags: String? {
        if timeline.isArchived { return timeline.isPrivate ? "Archived, Private" : "Archived" }
        return timeline.isPrivate ? "Private" : nil
    }

    @ViewBuilder private var indicator: some View {
        switch activity {
        case .incompatible:
            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        case .offline:
            Image(systemName: "wifi.slash").foregroundStyle(.secondary)
        case let .waiting(sent):
            Image(systemName: sent ? "hand.raised" : "hand.raised.fill")
                .foregroundStyle(sent ? Color.secondary : Color.orange)
        case let .attention(reason):
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(reason == .undecided ? Color.orange : Color.red)
        case .running:
            if reduceMotion {
                Image(systemName: "ellipsis.circle")
            } else {
                ProgressView().controlSize(.small)
            }
        case .limited:
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
        case .finished:
            Circle().fill(Color.accentColor).frame(width: 7, height: 7)
        case .quiet:
            Color.clear.frame(height: 1)
        }
    }

    @ViewBuilder private var trailing: some View {
        switch activity {
        case .running, .attention:
            if let startedAt {
                Text(startedAt, style: .timer).font(.caption.monospacedDigit())
            }
        case .quiet:
            if timeline.isArchived {
                Image(systemName: "archivebox")
            } else if timeline.isPrivate {
                Image(systemName: "lock.fill")
            }
        default:
            EmptyView()
        }
    }
}

/// A Network workspace row: short name, trust level, and a status dot.
private struct NetworkWorkspaceRow: View {
    let workspace: NetworkWorkspaceRef
    let status: NetworkEntityStatus

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "externaldrive.connected.to.line.below")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(workspace.displayName)
                Text(workspace.trustLevel.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if status != .live {
                NetworkStatusDot(status: status)
            }
        }
        .padding(.vertical, 2)
        .help([workspace.uri, status.explanation].compactMap(\.self).joined(separator: "\n"))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(workspace.displayName), \(workspace.trustLevel.displayName), \(status.label)")
    }
}
