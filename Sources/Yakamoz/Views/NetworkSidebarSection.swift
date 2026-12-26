import SwiftUI
import YakamozNetwork

/// Connection settings remain reachable even when discovery is empty.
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
        if session.state.isOnline {
            Section("Timelines") {
                if session.hasIncompleteTimelineList {
                    statusRow("Some Timelines may be missing. Refresh to try again.", systemImage: "exclamationmark.triangle")
                } else if content.timelines.isEmpty {
                    statusRow("No Timelines on this network yet.", systemImage: "antenna.radiowaves.left.and.right.slash")
                }
                ForEach(content.timelines) { item in
                    NetworkTimelineRow(item: item)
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
            session.closeSession(item.key)
            if case let .timeline(key) = item { timelines.close(key.objectID) }
        }
        .disabled(session.openSessions[item.key] == nil)
    }

    private func statusRow(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
            .font(.callout)
            .foregroundStyle(.secondary)
    }
}

/// A Gnostic Timeline row.
private struct NetworkTimelineRow: View {
    let item: NetworkTimelineItem

    private var timeline: NetworkTimelineRef { item.timeline }

    var body: some View {
        HStack(spacing: 8) {
            NetworkStatusDot(status: item.status)
            VStack(alignment: .leading, spacing: 2) {
                Text(timeline.title)
                    .foregroundStyle(item.status == .offline ? .secondary : .primary)
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if timeline.isPrivate {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Private")
            }
            if timeline.isArchived {
                Image(systemName: "archivebox")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Archived")
            }
            if !timeline.attachedWorkspaceIDs.isEmpty {
                Image(systemName: "externaldrive.connected.to.line.below")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(timeline.attachedWorkspaceIDs.count == 1
                        ? "Has Network Workspace"
                        : "Has \(timeline.attachedWorkspaceIDs.count) Network Workspaces")
            }
        }
        .padding(.vertical, 2)
        .help([timeline.provenance.displayName, item.status.explanation].compactMap(\.self).joined(separator: "\n"))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(timeline.title), \(item.subtitle), \(item.status.label)")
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
