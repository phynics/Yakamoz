import SwiftUI
import YakamozNetwork

struct NetworkPage: View {
    enum Scope: String, CaseIterable {
        case machines = "Machines", executors = "Executors", workspaces = "Workspaces"

        func includes(_ node: NetworkNode) -> Bool {
            switch self {
            case .machines: true
            case .executors: !node.runtimes.isEmpty
            case .workspaces: !node.workspaces.isEmpty
            }
        }
    }

    let session: NetworkClientSession
    let reports: NetworkNodeReports
    let dialogs: NetworkTimelineDialogs
    var target: NetworkSidebarSelection?
    var revealRequest = 0
    var clearTarget: () -> Void = {}
    let open: (NetworkObjectKey) -> Void
    @State var scope: Scope = .machines
    @State private var expanded: Set<NetworkSidebarSelection> = []
    @Environment(\.networkInspection) private var transport

    private func disclosure(_ item: NetworkSidebarSelection) -> Binding<Bool> {
        Binding(get: { expanded.contains(item) }, set: { value in
            if value { expanded.insert(item) } else { expanded.remove(item) }
        })
    }

    var body: some View {
        let inventory = NetworkInventory(session.catalog)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    connection
                    Picker("Browse Network", selection: Binding(get: { scope }, set: { value in
                        scope = value
                        if target != nil { clearTarget() }
                    })) {
                        ForEach(Scope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden().pickerStyle(.segmented)
                    if session.state.isOnline {
                        directory(inventory)
                    } else {
                        Text(session.state.isActive ? "Looking up machines…" : "Offline · Connect to browse this network.")
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: 850, alignment: .leading)
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .task(id: RevealID(target: target, request: revealRequest)) {
                guard let target else { return }
                switch target {
                case .runtime: scope = .executors
                case .workspace: scope = .workspaces
                case .timeline: scope = .machines
                default: return
                }
                if scope != .machines { expanded.insert(target) }
                await Task.yield()
                guard !Task.isCancelled else { return }
                if case let .timeline(key) = target {
                    if let owner = inventory.machines.first(where: { $0.providers.contains(key.providerID) }) {
                        proxy.scrollTo(owner.id, anchor: .top)
                    }
                } else {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
        }
    }

    /// Selecting an already collapsed result again must reopen it.
    private struct RevealID: Equatable {
        let target: NetworkSidebarSelection?
        let request: Int
    }

    @ViewBuilder
    private func directory(_ inventory: NetworkInventory) -> some View {
        if session.hasIncompleteTimelineList {
            warning("Some Timelines may be missing. Refresh to check again.")
        } else if !session.hasCompletedDiscovery {
            Text("Looking up Timelines…").foregroundStyle(.secondary)
        }
        if inventory.machines.contains(where: scope.includes) {
            HStack {
                Text("Tier · Unspecified").font(.subheadline.weight(.medium))
                Spacer()
                if scope == .workspaces {
                    Text("Live access and locks unknown").font(.caption)
                } else if scope == .executors {
                    Text("Capacity unknown").font(.caption)
                }
            }
            .foregroundStyle(.secondary)
        } else if session.hasCompletedDiscovery {
            ContentUnavailableView("No \(scope.rawValue) Found", systemImage: "network",
                                   description: Text("Refresh to look again on this network."))
        }

        // Keep one read per machine across tab switches, even when the machine
        // has no resources of the selected kind. Refresh replaces those reads.
        VStack(spacing: 0) {
            ForEach(inventory.machines) { node in
                VStack(spacing: 0) {
                    if scope.includes(node) {
                        nodeCard(node, inventory: inventory)
                            .padding(.bottom, 12)
                    }
                }
                .id(node.id)
                .task(id: ReadID(providers: node.providers, revision: reports.revision)) {
                    if let transport { await reports.load(node, from: transport) }
                }
            }
        }
    }

    private struct ReadID: Equatable {
        let providers: [String]
        let revision: Int
    }

    private var connection: some View {
        let config = session.configuration
        return VStack(alignment: .leading, spacing: 9) {
            Label("\(config.transport.name) · \(session.state.label)", systemImage: session.state.symbolName)
                .font(.headline)
            NetworkDetailsGrid(rows: [
                (config.transport.endpoint.capitalized, "\(config.host):\(config.port)"),
                ("Namespace", config.namespace), ("Client identity", config.identity)
            ])
            Text("Every machine on this network can read what is sent here.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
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

    private func nodeCard(_ node: NetworkNode, inventory: NetworkInventory) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                machineHeader(node, name: inventory.name(of: node))
                if scope != .workspaces, !node.runtimes.isEmpty {
                    Divider()
                    if scope == .machines { Text("Executors").font(.headline) }
                    ForEach(node.runtimes) { runtime in
                        let item = NetworkSidebarSelection.runtime(runtime.key)
                        NetworkRuntimeRow(runtime: runtime, isUsable: canCreate(on: runtime, node: node),
                                          dialogs: dialogs, expanded: disclosure(item))
                            .id(item)
                        if let reason = NetworkEntityStatus.of(runtime, isOffline: false).explanation { warning(reason) }
                        if scope == .executors || expanded.contains(item) {
                            related(inventory.timelines(using: runtime), inventory: inventory)
                        }
                    }
                }
                if scope != .executors, !node.workspaces.isEmpty {
                    Divider()
                    if scope == .machines { Text("Workspaces").font(.headline) }
                    ForEach(node.workspaces) { workspace in
                        let item = NetworkSidebarSelection.workspace(workspace.key)
                        NetworkWorkspaceDetails(workspace: workspace, expanded: disclosure(item))
                            .id(item)
                        if let reason = NetworkEntityStatus.of(workspace, isOffline: false).explanation { warning(reason) }
                        if inventory.ambiguousWorkspaceIDs.contains(workspace.key.objectID) {
                            warning("Several machines offer this Workspace ID. Attachments can’t be attributed.")
                        } else if scope == .workspaces || expanded.contains(item) {
                            related(inventory.timelines(attachedTo: workspace), inventory: inventory)
                        }
                    }
                }
                if scope == .machines, !node.timelines.isEmpty {
                    Divider()
                    Text("Held Timelines").font(.headline)
                    links(node.timelines, inventory: inventory)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func machineHeader(_ node: NetworkNode, name: String) -> some View {
        let status = reports.states[node.id]
        let identifier = if case let .loaded(report) = status, let id = report.nodeID {
            id.uuidString
        } else { node.identifier }
        HStack {
            Label("Machine \(name)", systemImage: "server.rack")
                .font(.headline).accessibilityAddTraits(.isHeader)
            Button("Copy machine ID", systemImage: "doc.on.doc") { copyNetworkValue(identifier) }
                .buttonStyle(.borderless).labelStyle(.iconOnly).help(identifier)
            Spacer()
            // A legacy diagnostic counter carries no permission to publish totals.
            switch status {
            case .silent: Text("Silent").foregroundStyle(.secondary)
            case let .loaded(report): Text(report.running > 0 ? "Busy" : "Online").foregroundStyle(.secondary)
            case nil: Text("Looking up…").foregroundStyle(.secondary)
            }
        }
        if case .silent = status {
            warning("This machine did not answer. Showing its last known resources.")
        } else if case let .loaded(report) = status {
            if report.cleanupFailures > 0 { warning("Cleanup failures: \(report.cleanupFailures)") }
            ForEach(report.problems.keys.sorted { $0.uuidString < $1.uuidString }, id: \.self) { id in
                warning("\(report.names[id] ?? id.uuidString) · \(report.problems[id] ?? "")")
            }
        }
    }

    private func related(_ timelines: [NetworkTimelineRef], inventory: NetworkInventory) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(timelines.isEmpty ? "No visible Timelines" : "Visible Timelines")
                .font(.caption).foregroundStyle(.secondary)
            links(timelines, inventory: inventory)
        }
        .padding(.leading, 16)
    }

    private func links(_ timelines: [NetworkTimelineRef], inventory: NetworkInventory) -> some View {
        ForEach(timelines) { timeline in
            HStack {
                Button(timeline.title) { open(timeline.key) }
                    .buttonStyle(.link)
                    .disabled(session.ambiguousTimelineIDs.contains(timeline.key.objectID))
                if scope == .workspaces {
                    Text("Held by \(inventory.holder(of: timeline))").font(.caption).foregroundStyle(.secondary)
                }
            }
            if session.ambiguousTimelineIDs.contains(timeline.key.objectID) {
                warning("Several machines offer this Timeline ID.")
            } else if let reason = NetworkEntityStatus.of(timeline, isOffline: false).explanation { warning(reason) }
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
