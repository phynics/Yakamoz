import SwiftUI
import YakamozNetwork

struct NetworkPage: View {
    let session: NetworkClientSession
    let timelines: NetworkTimelineStore
    let reports: NetworkNodeReports
    let open: (NetworkObjectKey) -> Void
    @Environment(\.networkInspection) private var transport

    var body: some View {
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
        .navigationTitle("Network")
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
                        Text(runtime.name)
                        if let reason = NetworkEntityStatus.of(runtime, isOffline: false).explanation { warning(reason) }
                    }
                }
                if !node.workspaces.isEmpty {
                    Divider()
                    Text("Workspaces").font(.headline)
                    ForEach(node.workspaces) { workspace in
                        Text(workspace.displayName)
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
