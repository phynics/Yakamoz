import SwiftUI
import YakamozNetwork

/// Connection and Attention remain reachable even when discovery is empty.
struct NetworkSidebarSection: View {
    @Environment(\.openWindow) private var openWindow
    let session: NetworkClientSession
    let timelines: NetworkTimelineStore
    /// The list that contains this section shows them with ``NetworkTimelineDialogsView``.
    let dialogs: NetworkTimelineDialogs

    private var content: NetworkSidebarContent {
        NetworkSidebarContent(catalog: session.catalog, openSessions: session.openSessions)
    }

    var body: some View {
        let content = content
        let config = session.configuration
        HStack {
            Label {
                Text("\(config.transport.name) · \(session.state.shortLabel)")
            } icon: {
                Image(systemName: session.state.symbolName).foregroundStyle(session.state.tint)
            }
            .labelStyle(.titleAndIcon)
            Spacer()
            if session.state.isOnline {
                Button("Refresh Network", systemImage: "arrow.clockwise") { Task { await session.forceRefresh() } }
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
        Label("Attention", systemImage: "hand.raised")
            .badge(session.state.isOnline ? timelines.attention(in: content).approvals.count : 0)
            .tag(NetworkSidebarSelection.attention)

        if session.state.isOnline {
            Section("Timelines") {
                if session.hasIncompleteTimelineList {
                    statusRow("Some Timelines may be missing. Refresh to try again.", systemImage: "exclamationmark.triangle")
                } else if content.timelines.isEmpty {
                    statusRow("No Timelines on this network yet.", systemImage: "antenna.radiowaves.left.and.right.slash")
                }
                ForEach(content.timelines) { item in
                    NetworkTimelineRow(
                        item: item, activity: timelines.activity(for: item), startedAt: timelines.runningSince(item)
                    )
                        .contextMenu {
                            Button("Open in New Window") { openWindow(value: TimelineWindow(key: item.id)) }
                            Button("Rename…") {
                                dialogs.rename(item.timeline)
                            }
                            .disabled(!session.canEditTimeline(item.id))
                            closeButton(.timeline(item.id))
                        }
                        .tag(NetworkSidebarSelection.timeline(item.id))
                }
            }
        }

        if session.state.isOnline, !content.runtimes.isEmpty {
            Section("Runtimes") {
                ForEach(content.runtimes) { runtime in
                    let status = NetworkEntityStatus.of(runtime, isOffline: content.isOffline(runtime.key))
                    HStack(spacing: 6) {
                        Label(runtime.name, systemImage: "cpu")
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

    /// Only this app forgets the object. No Node operation deletes a Timeline.
    private func closeButton(_ item: NetworkSidebarSelection) -> some View {
        Button("Close") {
            guard let key = item.key else { return }
            session.closeSession(key)
            if case let .timeline(key) = item { timelines.close(key.objectID) }
        }
        .disabled(item.key.flatMap { session.openSessions[$0] } == nil)
    }

    private func statusRow(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
            .font(.callout)
            .foregroundStyle(.secondary)
    }
}

/// A Gnostic Timeline row.
struct NetworkTimelineRow: View {
    let item: NetworkTimelineItem
    let activity: NetworkTimelineActivity
    let startedAt: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var timeline: NetworkTimelineRef { item.timeline }

    var body: some View {
        HStack(spacing: 8) {
            indicator.frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(timeline.title)
                    .fontWeight(activity == .finished ? .semibold : .regular)
                    .foregroundStyle(activity == .offline ? .secondary : .primary)
                Text(item.subtitle)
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
