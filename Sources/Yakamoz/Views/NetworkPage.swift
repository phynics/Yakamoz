import SwiftUI
import YakamozNetwork

struct NetworkPage: View {
    let session: NetworkClientSession
    let timelines: NetworkTimelineStore
    let reports: NetworkNodeReports
    let dialogs: NetworkTimelineDialogs
    var target: NetworkObjectKey?
    let open: (NetworkObjectKey) -> Void
    @State private var expanded: Set<NetworkObjectKey> = []

    private func disclosure(_ key: NetworkObjectKey) -> Binding<Bool> {
        Binding(get: { expanded.contains(key) }, set: { value in
            if value { expanded.insert(key) } else { expanded.remove(key) }
        })
    }
    @Environment(\.networkInspection) private var transport

    var body: some View {
        ScrollViewReader { proxy in
            page
                .onChange(of: target, initial: true) { _, key in
                    guard let key else { return }
                    expanded.insert(key)
                    Task { @MainActor in
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        proxy.scrollTo(key, anchor: .top)
                    }
                }
        }
        .navigationTitle("Network")
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                connection
                if session.state.isOnline {
                    let nodes = NetworkNode.groups(in: session.catalog)
                    if nodes.isEmpty {
                        ContentUnavailableView("No Nodes Found", systemImage: "network",
                                               description: Text("Refresh to look for Nodes on this network."))
                    }
                    ForEach(nodes) { node in
                        nodeCard(node)
                            .task(id: ReadID(providers: node.providers, revision: reports.revision)) {
                                if let transport { await reports.load(node, from: transport) }
                            }
                    }
                }
            }
            .frame(maxWidth: 850, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
    }

    private struct ReadID: Equatable {
        let providers: [String]
        let revision: Int
    }

    private var connection: some View {
        let config = session.configuration
        return VStack(alignment: .leading, spacing: 10) {
            Label("\(config.transport.name) · \(session.state.label)", systemImage: session.state.symbolName)
                .font(.headline)
            NetworkDetailsGrid(rows: [
                (config.transport.endpoint.capitalized, "\(config.host):\(config.port)"),
                ("Namespace", config.namespace), ("Client identity", config.identity)
            ])
            HStack {
                Button("Refresh", systemImage: "arrow.clockwise") {
                    reports.revision += 1
                    Task { await session.forceRefresh() }
                }
                .disabled(!session.state.isOnline)
                Button("Reconnect") { Task { await session.reconnect() } }.disabled(!session.canReconnect)
                SettingsLink { Text("Settings…") }
            }
        }
    }

    // A provider advertising only Workspaces can lack a Node ID until diagnostics arrive.
    private func identifier(for node: NetworkNode) -> String {
        if case let .loaded(report) = reports.states[node.id], let id = report.nodeID { return id.uuidString }
        return node.identifier
    }

    private func nodeCard(_ node: NetworkNode) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    let identifier = identifier(for: node)
                    Label("Node \(identifier.prefix(8))", systemImage: "server.rack")
                        .font(.headline).accessibilityAddTraits(.isHeader)
                    Button("Copy Node ID", systemImage: "doc.on.doc") { copyNetworkValue(identifier) }
                        .buttonStyle(.borderless).labelStyle(.iconOnly).help(identifier)
                }
                switch reports.states[node.id] {
                case .silent: warning("This Node did not answer. Showing its advertised objects.")
                case let .loaded(report):
                    let missing = max(0, report.running - timelines.followedCount(on: node))
                    Text("\(report.running) running · \(report.completed) completed Turns").monospacedDigit()
                    if missing > 0 {
                        Text("\(missing) running outside the Timelines Yakamoz follows.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if report.cleanupFailures > 0 { warning("Cleanup failures: \(report.cleanupFailures)") }
                    ForEach(report.problems.keys.sorted { $0.uuidString < $1.uuidString }, id: \.self) { id in
                        warning("\(report.names[id] ?? id.uuidString) · \(report.problems[id] ?? "")")
                    }
                case nil: Text("Reading Node status…").foregroundStyle(.secondary)
                }
                if !node.runtimes.isEmpty {
                    Divider()
                    Text("Runtimes").font(.headline)
                    ForEach(node.runtimes) { runtime in
                        NetworkRuntimeRow(
                            runtime: runtime, timelines: node.timelines.filter { session.catalog.runtime(for: $0)?.key == runtime.key },
                            isUsable: canCreate(on: runtime, node: node), dialogs: dialogs, open: open, expanded: disclosure(runtime.key)
                        ).id(runtime.key)
                        if let reason = NetworkEntityStatus.of(runtime, isOffline: false).explanation { warning(reason) }
                    }
                }
                if !node.workspaces.isEmpty {
                    Divider()
                    Text("Workspaces").font(.headline)
                    ForEach(node.workspaces) { workspace in
                        NetworkWorkspaceDetails(workspace: workspace, timelines: session.catalog.timelines(attachedTo: workspace),
                                                open: open, expanded: disclosure(workspace.key))
                            .id(workspace.key)
                        if let reason = NetworkEntityStatus.of(workspace, isOffline: false).explanation { warning(reason) }
                    }
                }
                if !node.timelines.isEmpty {
                    Divider()
                    Text("Timelines").font(.headline)
                    ForEach(node.timelines) { timeline in
                        Button(timeline.title) { open(timeline.key) }.buttonStyle(.link)
                        if let reason = NetworkEntityStatus.of(timeline, isOffline: false).explanation { warning(reason) }
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func canCreate(on runtime: NetworkRuntime, node: NetworkNode) -> Bool {
        guard session.state.isOnline, runtime.backendHealth != .failed, runtime.compatibility.isCompatible,
              session.usableRuntimes.count(where: { $0.key.objectID == runtime.key.objectID }) == 1 else { return false }
        if case let .loaded(report) = reports.states[node.id] { return report.problems[runtime.key.objectID] == nil }
        return true
    }

    private func warning(_ message: String) -> some View {
        Label { Text(message) } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

@MainActor
func copyNetworkValue(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
