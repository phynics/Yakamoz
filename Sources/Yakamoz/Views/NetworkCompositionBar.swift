import SwiftUI
import YakamozNetwork

/// Each pane owns its menus. The compact menu exposes the same commands as the full bar.
struct NetworkCompositionBar: View {
    let parts: NetworkTimelineComposition
    let workspaceMenu: NetworkWorkspaceMenu?
    let canCreate: Bool
    let create: () -> Void
    let show: (NetworkSidebarSelection) -> Void

    private var holderTitle: String {
        let state = parts.hold == .checking ? ", checking" : ", unavailable"
        return "Held by \(parts.holder)" + (parts.holderAvailable ? "" : state)
    }

    private var executorTitle: String {
        let name = parts.executor.map { "Executor · " + $0.name } ?? "Executor"
        let state = parts.hold == .checking ? ", checking" : ", unavailable"
        return "\(name) on \(parts.holder)" + (parts.executorAvailable ? "" : state)
    }

    var body: some View {
        HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                if parts.machineCount > 1 || parts.hold != nil {
                    HStack(spacing: 10) {
                        segments
                        Spacer(minLength: 0)
                        NetworkDestinationLabel()
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 10) { segments }
                        NetworkDestinationLabel()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 8) {
                    compact
                    Spacer(minLength: 0)
                    NetworkDestinationLabel()
                }
                VStack(alignment: .leading, spacing: 3) {
                    compact
                    NetworkDestinationLabel()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let workspaceMenu { workspaceMenu.fixedSize() }
        }
        .labelStyle(.titleAndIcon)
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .font(.callout)
        .padding(.horizontal, 12).padding(.vertical, 7)
    }

    private var compact: some View {
        Menu {
            segments
        } label: {
            Label(parts.summary, systemImage: "desktopcomputer")
                .lineLimit(1)
        }
        .background { if parts.hold != nil { MissingPattern() } }
        .accessibilityHint("Show the holder, Executor, Folder and Workspaces")
    }

    @ViewBuilder private var segments: some View {
        Menu {
            Text("The holder keeps the history and accepts new Turns.")
            Button("Show in Network") { show(.network) }.disabled(!parts.holderAvailable)
            Divider()
            Button("Take Over…") {}.disabled(true)
            Button("Put a Copy on…") {}.disabled(true)
            Text("This version of Gnostic can’t move or copy Timelines.")
            Button("Continue in a New Timeline…", action: create).disabled(!canCreate)
            Text(canCreate ? "Starts an independent Timeline. No history is transferred." : "No Executor is available to create a Timeline.")
        } label: {
            Label(holderTitle, systemImage: "desktopcomputer")
        }
        .background { if !parts.holderAvailable { MissingPattern() } }
        .accessibilityHint("Show holder details and actions")

        Menu {
            Text("Executor on \(parts.holder)")
            Text(NetworkDestinationLabel.explanation)
            if parts.executor?.backendHealth == .failed { Text("The next Turn may restart this Executor.") }
            if let key = parts.executor?.key {
                Button("Show in Network") { show(.runtime(key)) }.disabled(!parts.holderAvailable)
            }
            Divider()
            Button("Change Executor…") {}.disabled(true)
            Text("This version of Gnostic can’t replace an Executor.")
        } label: {
            Label(executorTitle, systemImage: "cpu")
        }
        .background { if !parts.executorAvailable { MissingPattern() } }
        .help(NetworkDestinationLabel.explanation)
        .accessibilityHint(NetworkDestinationLabel.explanation)

        Menu {
            Text("Starting folder on \(parts.holder)")
            Text("A shell can also access files outside this folder.")
            Divider()
            Button("Copy Path") {}.disabled(true)
            Text("This version of Gnostic doesn’t report the starting path.")
        } label: {
            Label("Folder unknown", systemImage: "folder")
        }
        .accessibilityHint("Starting folder on \(parts.holder)")

        ForEach(parts.workspaces) { attachment in
            Menu {
                Text(attachment.label)
                if let workspace = attachment.workspace {
                    Button("Show in Network") { show(.workspace(workspace.key)) }
                }
                Button("Access…") {}.disabled(true)
                Text("This version of Gnostic can’t change access.")
                if let workspaceMenu {
                    workspaceMenu.detachButton(attachment.id, name: attachment.name)
                }
            } label: {
                Label(attachment.workspace == nil ? attachment.label : "Workspace · \(attachment.label)", systemImage: "externaldrive")
            }
            .background { if attachment.problem != nil { MissingPattern() } }
        }
    }
}

/// The pinned release declares no model destination, even for a local command.
struct NetworkDestinationLabel: View {
    static let explanation = "It is not known where this Executor sends text."

    var body: some View {
        Text("Model destination unknown")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .help(Self.explanation)
    }
}

// macOS extracts a native menu title. Draw the pattern behind the control itself.
private struct MissingPattern: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            for x in stride(from: -size.height, to: size.width, by: 6) {
                path.move(to: .init(x: x, y: size.height))
                path.addLine(to: .init(x: x + size.height, y: 0))
            }
            context.stroke(path, with: .color(.secondary.opacity(0.25)), lineWidth: 2)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
