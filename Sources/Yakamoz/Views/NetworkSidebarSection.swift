import SwiftUI
import YakamozNetwork

/// The sidebar's **Network** sections: Timelines first, then Runtimes and Workspaces.
///
/// The connection status is in the section header. A failed or empty network offers a way
/// forward.
struct NetworkSidebarSection: View {
    let session: NetworkClientSession
    let timelines: NetworkTimelineStore
    /// The list that contains this section shows them with ``NetworkTimelineDialogsView``.
    let dialogs: NetworkTimelineDialogs

    private var content: NetworkSidebarContent {
        NetworkSidebarContent(catalog: session.catalog, openSessions: session.openSessions)
    }

    var body: some View {
        let content = content
        Section {
            switch session.state {
            case .disabled:
                statusRow("Network access is off.", systemImage: "circle.slash")
                SettingsLink { Text("Open Network Settings…") }
                    .buttonStyle(.link)
            case let .failed(reason):
                statusRow(reason, systemImage: "exclamationmark.triangle")
                HStack {
                    Button("Retry") { Task { await session.reconnect() } }
                    SettingsLink { Text("Settings…") }
                }
                .buttonStyle(.link)
            case .connecting, .retrying:
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(session.state.label)
                        .foregroundStyle(.secondary)
                }
            case .online:
                if session.hasIncompleteTimelineList {
                    statusRow("Some Timelines may be missing. Refresh to try again.", systemImage: "exclamationmark.triangle")
                } else if content.timelines.isEmpty {
                    statusRow("No Timelines on this network yet.", systemImage: "antenna.radiowaves.left.and.right.slash")
                }
                ForEach(content.timelines) { item in
                    NetworkTimelineRow(item: item)
                        .contextMenu {
                            Button("Rename…") {
                                dialogs.rename(item.timeline)
                            }
                            .disabled(!session.canEditTimeline(item.id))
                            closeButton(.timeline(item.id))
                        }
                        .tag(NetworkSidebarSelection.timeline(item.id))
                }
            }
        } header: {
            header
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
            Section("Network Workspaces") {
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

    private var header: some View {
        HStack(spacing: 6) {
            Text("Network")
            Spacer()
            Image(systemName: session.state.symbolName)
                .foregroundStyle(session.state.tint)
                .help(session.state.label)
                .accessibilityLabel("Network \(session.state.shortLabel)")
            if session.state.isOnline {
                Button { dialogs.isCreating = true } label: { Image(systemName: "plus") }
                    .buttonStyle(.borderless)
                    .help("New Timeline")
                    .accessibilityLabel("New Timeline")
                    .disabled(session.usableRuntimes.isEmpty)
                Button {
                    Task { await session.forceRefresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh discovery")
                .accessibilityLabel("Refresh Network")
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
