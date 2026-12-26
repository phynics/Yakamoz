import SwiftUI
import YakamozNetwork

/// Browse, attach, and detach discovered network Workspaces for the selected
/// Timeline (issue #12).
///
/// Attached workspaces come first, each with its own Detach, also when no Node offers them
/// now; the rest follow with an Attach… action or — since macOS menus show no tooltips — the reason it can't be
/// attached, inline. Attachment always goes through an explicit confirmation; workspaces
/// whose advertisement is missing, malformed, ambiguous, unsupported, or currently
/// unusable cannot be attached (`NetworkWorkspaceController.canAttach`).
struct NetworkWorkspaceMenu: View {
    let timelineKey: NetworkObjectKey
    let session: NetworkClientSession
    let controller: NetworkWorkspaceController

    @State private var pendingAttach: NetworkWorkspaceRef?

    private var attachedIDs: [UUID] {
        guard case let .timeline(timeline)? = session.object(for: timelineKey) else { return [] }
        return timeline.attachedWorkspaceIDs
    }

    private var isWorking: Bool { controller.isWorking(on: timelineKey.objectID) }

    var body: some View {
        let content = NetworkWorkspaceMenuContent(catalog: session.catalog, attachedIDs: attachedIDs)
        Menu {
            if !session.catalog.isAdvertised(timelineKey) {
                Text("Workspaces on other Nodes require this Timeline to be advertised.")
            }
            if content.attached.isEmpty, content.available.isEmpty {
                Text("No network workspaces advertised")
            }
            if !content.attached.isEmpty {
                Section("Attached") {
                    ForEach(content.attached) { workspace in
                        Menu(workspace.displayName) {
                            if let trustLevel = workspace.workspace?.trustLevel {
                                Text(trustLevel.displayName)
                            } else {
                                Text("Not on the network now")
                                Text("ID \(workspace.id.uuidString.lowercased())")
                            }
                            Button("Detach", role: .destructive) {
                                Task {
                                    await controller.detach(
                                        workspaceID: workspace.id, from: timelineKey.objectID,
                                        name: workspace.workspace?.displayName
                                    )
                                }
                            }
                        }
                    }
                }
            }
            if !content.available.isEmpty {
                Section("Available") {
                    ForEach(content.available) { workspace in
                        availableItem(workspace)
                    }
                }
            }
        } label: {
            if isWorking {
                ProgressView()
                    .controlSize(.small)
            } else {
                Label(content.label, systemImage: "externaldrive.connected.to.line.below")
                    .labelStyle(.titleAndIcon)
            }
        }
        .disabled(isWorking || session.ambiguousTimelineIDs.contains(timelineKey.objectID))
        .help(content.attached.isEmpty
            ? "Attach a network workspace to this timeline"
            : "\(content.attached.count) network workspace\(content.attached.count == 1 ? "" : "s") attached")
        .accessibilityLabel("Network Workspaces")
        .task(id: content.refreshKey) {
            await controller.refreshStatuses(workspaceIDs: content.refreshKey.map(\.key.objectID))
        }
        .confirmationDialog(
            "Attach \u{201C}\(pendingAttach?.displayName ?? "")\u{201D}?",
            isPresented: Binding(
                get: { pendingAttach != nil },
                set: { if !$0 { pendingAttach = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let workspace = pendingAttach {
                Button("Attach") {
                    pendingAttach = nil
                    Task {
                        await controller.attach(
                            workspaceID: workspace.key.objectID, to: timelineKey.objectID,
                            name: workspace.displayName
                        )
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                pendingAttach = nil
            }
        } message: {
            if let workspace = pendingAttach {
                Text("The remote Runtime will be able to use its tools (\(workspace.trustLevel.displayName.lowercased())) during turns on this timeline.")
            }
        }
        .errorAlert("\(controller.failure(on: timelineKey.objectID)?.title ?? "")", message: Binding(
            get: { controller.failure(on: timelineKey.objectID)?.message },
            set: { if $0 == nil { controller.dismissFailure(on: timelineKey.objectID) } }
        ))
    }

    @ViewBuilder
    private func availableItem(_ workspace: NetworkWorkspaceRef) -> some View {
        switch controller.menuAction(workspaceID: workspace.key.objectID, attachedIDs: Set(attachedIDs)) {
        case .attach:
            Button("Attach \(workspace.displayName)…") {
                pendingAttach = workspace
            }
        case let .unavailable(reason):
            Button("\(workspace.displayName) — \(reason)") {}
                .disabled(true)
        case .detach:
            EmptyView()
        }
    }
}
