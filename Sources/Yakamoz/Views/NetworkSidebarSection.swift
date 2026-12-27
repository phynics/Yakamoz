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
    var openBeside: (NetworkObjectKey) -> Void = { _ in }
    let focusComposer: () -> Void
    @FocusState private var filtering: Bool

    private var listSelection: Binding<NetworkSidebarSelection?> {
        Binding(get: {
            switch selection {
            case .runtime, .workspace: filter.isEmpty ? .network : selection
            default: selection
            }
        }, set: { value in
            // Hiding the selected row while typing must not close its transcript.
            if let value { selection = value }
            else if filter.isEmpty && selection?.key == nil { selection = nil }
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            List(selection: listSelection) {
                NetworkSidebarSection(session: session, timelines: timelines, dialogs: dialogs, reports: reports,
                                      groupedByNode: groupedByNode, filter: filter, primary: selection?.key, openBeside: openBeside)
            }
            .listStyle(.sidebar)
            .onKeyPress(.return) {
                guard case .timeline = selection else { return .ignored }
                focusComposer()
                return .handled
            }
            if session.state.isOnline || !session.openSessions.isEmpty {
                Divider()
                filterField.padding(10)
            }
        }
    }

    private var filterField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Filter Network", text: $filter)
                .textFieldStyle(.plain)
                .accessibilityLabel("Filter Network")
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
    @Environment(\.networkWorkspaceController) private var workspaceController
    let session: NetworkClientSession
    let timelines: NetworkTimelineStore
    /// The list that contains this section shows them with ``NetworkTimelineDialogsView``.
    let dialogs: NetworkTimelineDialogs
    var reports: NetworkNodeReports?
    var groupedByNode = false
    var filter = ""
    var primary: NetworkObjectKey?
    var openBeside: (NetworkObjectKey) -> Void = { _ in }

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
                Button("New Timeline", systemImage: "plus") { dialogs.create() }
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

        if session.state.isOnline || !content.timelines.isEmpty {
            let index = NetworkCompositionCatalog(session.catalog, effective: workspaceController?.effectiveStatuses ?? [:])
            let matches = content.networkMatches(filter)
            let list = content.timelineList(groupedByNode: groupedByNode, filter: filter,
                                            waiting: Set(approvals.map(\.item.id)))
            Section("Timelines") {
                if session.hasIncompleteTimelineList {
                    statusRow("Some Timelines may be missing. Refresh to try again.", systemImage: "exclamationmark.triangle")
                }
                if list.noMatches && matches.isEmpty {
                    statusRow(approvals.isEmpty ? "No matches." : "No matches. Showing pending approvals.",
                              systemImage: "magnifyingglass")
                } else if filter.isEmpty && content.timelines.isEmpty && !session.hasIncompleteTimelineList {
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
                        timelineRow(item, index: index)
                    }
                }
            }
            if !matches.isEmpty {
                Section("On Network") {
                    ForEach(matches) { result in
                        Label {
                            VStack(alignment: .leading) {
                                Text(result.title).lineLimit(1)
                                Text(result.detail).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: result.symbol) }
                        .tag(result.id)
                    }
                }
            }
        }
    }

    private func timelineRow(_ item: NetworkTimelineItem, index: NetworkCompositionCatalog) -> some View {
        NetworkTimelineRow(item: item, activity: timelines.activity(for: item), startedAt: timelines.runningSince(item),
                           parts: session.composition(of: item.timeline, in: index))
            .contextMenu {
                Button("Open Beside") { openBeside(item.id) }.disabled(primary?.objectID == item.id.objectID)
                Button("Copy Timeline ID") { copyNetworkValue(item.id.objectID.uuidString) }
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
    let parts: NetworkTimelineComposition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var timeline: NetworkTimelineRef { item.timeline }

    var body: some View {
        HStack(spacing: 8) {
            indicator.frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(timeline.title)
                    .fontWeight(activity == .finished ? .semibold : .regular)
                    .foregroundStyle(activity == .offline ? .secondary : .primary)
                Text(parts.holder)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Group {
                if parts.hold == .checking {
                    Text("Looking up").font(.caption)
                } else if parts.hold != nil {
                    Text("Ⅱ On hold").font(.caption)
                } else {
                    trailing
                }
            }
            .foregroundStyle(.secondary)
            .fixedSize()
        }
        .padding(.vertical, 2)
        .help([timeline.provenance.displayName, activity.label, item.status.explanation].compactMap(\.self).joined(separator: "\n"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([timeline.title, "Held by \(parts.holder)", activity.label, parts.hold.map { $0 == .checking ? $0.reason : "On hold, " + $0.reason }, flags].compactMap(\.self).joined(separator: ", "))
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
