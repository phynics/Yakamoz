import SwiftUI
import YakamozNetwork

/// The inspector of a network Timeline: what its Node says about it, and the raw events
/// this client sees.
struct NetworkInspectorView: View {
    let timelineID: UUID
    let isOnline: Bool
    let transport: any NetworkInspectionTransport

    @State private var log = NetworkWireLog()
    @State private var diagnostics: Result<NetworkTimelineDiagnostics, any Error>?
    @State private var selection: Int?
    @State private var refreshes = 0

    private static let kinds = [
        "advertise", "deadvertise", "discover", "resolve", "query", "retrieve",
        "update", "complete", "call", "returnEvent", "channel",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form { diagnosticsSection }
                .formStyle(.grouped)
                .frame(maxHeight: 230)
            Divider()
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
            Text("The network can drop events, so this list can have gaps.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
            events
        }
        .task(id: isOnline) { if isOnline { await log.record(from: transport) } }
        .task(id: [timelineID.uuidString, "\(isOnline)", "\(refreshes)"]) { await loadDiagnostics() }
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
            .frame(minHeight: 120)
            if let row = rows.first(where: { $0.id == selection }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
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

    private func loadDiagnostics() async {
        guard isOnline else { diagnostics = nil; return }
        let result: Result<NetworkTimelineDiagnostics, any Error>
        do { result = .success(try await transport.timelineDiagnostics(timelineID)) } catch { result = .failure(error) }
        // A newer load replaced this one.
        guard !Task.isCancelled else { return }
        diagnostics = result
    }
}
