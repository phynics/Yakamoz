import SwiftUI
import YakamozNetwork

enum InspectorTab: String { case status, events }

struct NetworkInspectorView: View {
    let timeline: NetworkTimelineItem?
    let session: NetworkClientSession
    let transport: any NetworkInspectionTransport
    @Bindable var log: NetworkWireLog
    @Binding var tab: InspectorTab
    private var isOnline: Bool { session.state.isOnline }
    @State private var diagnostics: Result<NetworkTimelineDiagnostics, any Error>?
    @State var selection: Int?
    @State private var refreshes = 0

    private static let kinds = [
        "advertise", "deadvertise", "discover", "resolve", "query", "retrieve",
        "update", "complete", "call", "returnEvent", "channel",
    ]

    var body: some View {
        VStack(spacing: 0) {
            if timeline != nil {
                Picker("Inspector", selection: $tab) {
                    Text("Status").tag(InspectorTab.status)
                    Text("Events").tag(InspectorTab.events)
                }
                .labelsHidden().pickerStyle(.segmented).padding(10)
            } else {
                Text("Events").font(.headline).padding(10)
            }
            if let timeline, tab == .status {
                status(timeline)
            } else {
                wire
            }
        }
    }

    private func status(_ item: NetworkTimelineItem) -> some View {
        Form {
            diagnosticsSection
            Section("Timeline") {
                Text(item.timeline.title).textSelection(.enabled)
                LabeledContent("Runtime", value: item.runtime?.name ?? "No Runtime")
                LabeledContent("Node", value: item.nodeID?.uuidString ?? item.id.providerID)
                    .textSelection(.enabled)
            }
            Section("Attached Workspaces") {
                if item.timeline.attachedWorkspaceIDs.isEmpty { Text("None").foregroundStyle(.secondary) }
                ForEach(item.timeline.attachedWorkspaceIDs, id: \.self) { id in
                    let matches = session.catalog.workspaces.values.filter { $0.key.objectID == id }
                    if matches.count == 1, let workspace = matches.first {
                        let status = NetworkEntityStatus.of(workspace, isOffline: !isOnline)
                        LabeledContent(workspace.displayName, value: status.label)
                        if let reason = status.explanation { Text(reason).foregroundStyle(.secondary) }
                    } else {
                        LabeledContent(String(id.uuidString.prefix(8)), value: matches.isEmpty ? "Offline" : "Ambiguous")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task(id: [item.id.description, "\(isOnline)", "\(refreshes)"]) {
            await loadDiagnostics(item.id.objectID)
        }
    }

    private var wire: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                NetworkEventScopePicker(timeline: timeline, session: session, scope: $log.scope)
                Button(log.isPaused ? "Resume" : "Pause", systemImage: log.isPaused ? "play" : "pause") {
                    log.isPaused.toggle()
                }
            }
            .padding(.horizontal, 8)
            HStack {
                TextField("Filter events", text: $log.search)
                Menu("Kinds") {
                    ForEach(Self.kinds, id: \.self) { kind in
                        Toggle(kind, isOn: Binding(
                            get: { log.kinds.contains(kind) },
                            set: { if $0 { log.kinds.insert(kind) } else { log.kinds.remove(kind) } }
                        ))
                    }
                }
                .fixedSize()
                Button("Clear", systemImage: "trash") { log.clear() }
                    .labelStyle(.iconOnly)
            }
            .padding(8)
            Text("Events can be dropped. Timeline scope can miss updates if their ID is cut off.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
            events
        }
    }

    private var events: some View {
        let rows = log.visibleRows
        return VSplitView {
            List(rows.reversed(), selection: $selection) { row in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(row.event.kind).font(.callout.weight(.medium))
                        Spacer()
                        Text(row.time, format: .dateTime.hour().minute().second())
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Text(row.event.objectType ?? row.event.channelID ?? row.event.sourceID ?? "—")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .tag(row.id)
            }
            // A new scope replaces the event set. Diffing a Timeline's rows against
            // the whole network can reenter AppKit's row measurement during navigation.
            .id(log.scope)
            .frame(minHeight: 120)
            if let row = rows.first(where: { $0.id == selection }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Button("Copy JSON", systemImage: "doc.on.doc") { copyNetworkValue(row.event.json) }
                            .buttonStyle(.borderless)
                        NetworkDetailsGrid(rows: [
                            ("Source", row.event.sourceID ?? "—"),
                            ("Object", row.event.objectID?.uuidString ?? "—"),
                            ("Channel", row.event.channelID ?? "—"),
                            ("Correlation", row.event.correlationID ?? "—"),
                        ])
                        Text(row.event.readablePayload)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(8)
                }
                .frame(minHeight: 120)
            }
        }
    }

    @ViewBuilder
    private var diagnosticsSection: some View {
        Section("Diagnostics") {
            switch diagnostics {
            case let .success(value):
                LabeledContent("Session", value: value.sessionState ?? "Not reported")
                if value.contextWasLost { Text("The Runtime lost the earlier context of this Timeline.") }
                if let message = value.sessionMessage { Text(message) }
                LabeledContent("Journal", value: value.journalState ?? "Not reported")
                if let message = value.journalMessage { Text(message) }
            case let .failure(error):
                Text("The Node gave no diagnostics. \(error.localizedDescription)").foregroundStyle(.secondary)
            case nil:
                Text(isOnline ? "Loading…" : "Not connected.").foregroundStyle(.secondary)
            }
            Button("Refresh") { refreshes += 1 }.disabled(!isOnline)
        }
    }

    private func loadDiagnostics(_ timelineID: UUID) async {
        diagnostics = nil
        guard isOnline else { diagnostics = nil; return }
        let result: Result<NetworkTimelineDiagnostics, any Error>
        do { result = .success(try await transport.timelineDiagnostics(timelineID)) } catch { result = .failure(error) }
        // A newer load replaced this one.
        guard !Task.isCancelled else { return }
        diagnostics = result
    }
}

/// A Node can briefly have two providers during a restart. Keep its scope together,
/// and fall back to the page default when the selected Node leaves the catalog.
private struct NetworkEventScopePicker: View {
    let timeline: NetworkTimelineItem?
    let session: NetworkClientSession
    @Binding var scope: NetworkWireLog.Scope

    var body: some View {
        let nodes = NetworkNode.groups(in: session.catalog)
        let providers = nodes.map { Set($0.providers) }
        return Picker("Scope", selection: $scope) {
            if let timeline {
                let ids = providers.first { $0.contains(timeline.id.providerID) } ?? [timeline.id.providerID]
                Text("This Timeline").tag(NetworkWireLog.Scope.timeline(timeline.id.objectID))
                Text("This Node").tag(NetworkWireLog.Scope.node(ids))
            } else {
                ForEach(nodes) { node in
                    Text("Node \(node.identifier.prefix(8))").tag(NetworkWireLog.Scope.node(Set(node.providers)))
                }
            }
            Text("Everything").tag(NetworkWireLog.Scope.everything)
        }
        .onChange(of: providers, initial: true) {
            guard case let .node(previous) = scope else { return }
            if let timeline {
                let id = timeline.id.providerID
                scope = .node(providers.first { $0.contains(id) } ?? [id])
            } else if let current = providers.first(where: { !$0.isDisjoint(with: previous) }) {
                scope = .node(current)
            } else {
                scope = .everything
            }
        }
    }
}
