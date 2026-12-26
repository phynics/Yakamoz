import SwiftUI
import YakamozNetwork

/// Expanding a row never opens a retained session. It disappears with its advertisement.
struct NetworkRuntimeRow: View {
    let runtime: NetworkRuntime
    let timelines: [NetworkTimelineRef]
    let isUsable: Bool
    let dialogs: NetworkTimelineDialogs
    let open: (NetworkObjectKey) -> Void
    @Binding var expanded: Bool

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 10) {
                NetworkDetailsGrid(rows: [
                    ("Health", runtime.backendHealth.displayName),
                    ("Backend", runtime.backendKind ?? "—"),
                    ("Version", runtime.backendVersion ?? "—"),
                    ("Fingerprint", runtime.launchFingerprint ?? "—"),
                    ("Provider", runtime.key.providerID),
                    ("Protocol", runtime.compatibility.protocolMajor.map { "v\($0)" } ?? "—"),
                    ("Runtime ID", runtime.key.objectID.uuidString)
                ])
                if let fingerprint = runtime.launchFingerprint {
                    Button("Copy Fingerprint") { copyNetworkValue(fingerprint) }.buttonStyle(.link)
                }
                TranscriptOutput(title: "Capabilities", content: runtime.rawCapabilitiesJSON)
                if timelines.isEmpty { Text("No Timelines on this Runtime.").foregroundStyle(.secondary) }
                ForEach(timelines) { timeline in
                    Button(timeline.title) { open(timeline.key) }.buttonStyle(.link)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        } label: {
            HStack {
                Label(runtime.name, systemImage: "cpu")
                Spacer()
                Button("New Timeline…") { dialogs.create(on: runtime.key.objectID) }
                    .disabled(!isUsable)
            }
        }
    }
}

struct NetworkWorkspaceDetails: View {
    let workspace: NetworkWorkspaceRef
    let timelines: [NetworkTimelineRef]
    let open: (NetworkObjectKey) -> Void
    @Binding var expanded: Bool

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(workspace.uri).font(.callout.monospaced()).textSelection(.enabled)
                    Button("Copy URI", systemImage: "doc.on.doc") { copyNetworkValue(workspace.uri) }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).help("Copy URI")
                }
                NetworkDetailsGrid(rows: [
                    ("Access", workspace.trustLevel.displayName),
                    ("Status", workspace.effectiveStatus.displayName),
                    ("Provider status", workspace.status.displayName),
                    ("Provider", workspace.key.providerID),
                    ("Protocol", workspace.compatibility.protocolMajor.map { "v\($0)" } ?? "—"),
                    ("Workspace ID", workspace.key.objectID.uuidString)
                ])
                Text("Tools").fontWeight(.medium)
                ForEach(workspace.toolNames, id: \.self) { Label($0, systemImage: "wrench.and.screwdriver") }
                if let note = workspace.toolsNote { Text(note).foregroundStyle(.secondary) }
                Text("Attached Timelines").fontWeight(.medium)
                if timelines.isEmpty { Text("No attached Timelines.").foregroundStyle(.secondary) }
                ForEach(timelines) { timeline in
                    Button(timeline.title) { open(timeline.key) }.buttonStyle(.link)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        } label: {
            Label(workspace.displayName, systemImage: "externaldrive.connected.to.line.below")
        }
    }
}
