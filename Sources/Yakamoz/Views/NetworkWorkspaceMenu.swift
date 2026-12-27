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

    @Binding var pendingAttach: NetworkWorkspaceRef?

    init(
        timelineKey: NetworkObjectKey, session: NetworkClientSession, controller: NetworkWorkspaceController,
        pendingAttach: Binding<NetworkWorkspaceRef?> = .constant(nil)
    ) {
        self.timelineKey = timelineKey
        self.session = session
        self.controller = controller
        _pendingAttach = pendingAttach
    }

    private var attachedIDs: [UUID] {
        guard case let .timeline(timeline)? = session.object(for: timelineKey) else { return [] }
        return timeline.attachedWorkspaceIDs
    }

    private var isWorking: Bool { controller.isWorking(on: timelineKey.objectID) }

    var isDisabled: Bool {
        isWorking || !session.state.isOnline || session.ambiguousTimelineIDs.contains(timelineKey.objectID)
            || session.catalog.timelines[timelineKey]?.compatibility.isCompatible != true
    }

    private func canConfirm(_ workspace: NetworkWorkspaceRef) -> Bool {
        !isDisabled && content.canConfirm(workspace) && controller.canAttach(workspaceID: workspace.key.objectID)
    }

    private var content: NetworkWorkspaceMenuContent {
        NetworkWorkspaceMenuContent(catalog: session.catalog, attachedIDs: attachedIDs)
    }

    /// Both menus present the same actions. The bar owns the confirmation
    /// dialog so it can present in the window even after the menu bar closes.
    @ViewBuilder
    var items: some View {
        if !session.catalog.isAdvertised(timelineKey) {
            Text("Workspaces on other machines require this Timeline to be advertised.")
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
                            if let item = workspace.workspace { tools(item) }
                        } else {
                            Text(workspace.isAmbiguous ? "Several machines offer this Workspace ID." : "Not on the network now")
                            Text("ID \(workspace.id.uuidString.lowercased())")
                        }
                        detachButton(workspace.id, name: workspace.workspace?.displayName)
                    }
                }
            }
        }
        if !content.available.isEmpty {
            Section("Available") {
                ForEach(content.available) { workspace in
                    Menu(workspace.displayName) {
                        tools(workspace)
                        availableItem(workspace)
                    }
                }
            }
        }
    }

    func detachButton(_ id: UUID, name: String?) -> some View {
        Button("Detach", role: .destructive) {
            guard !isDisabled, attachedIDs.contains(id) else { return }
            Task { await controller.detach(workspaceID: id, from: timelineKey.objectID, name: name) }
        }
        .disabled(isDisabled)
    }

    var body: some View {
        let content = content
        Menu {
            items
        } label: {
            if isWorking {
                ProgressView()
                    .controlSize(.small)
            } else {
                if let plus = NSImage(systemSymbolName: "plus", accessibilityDescription: "Attach Workspace") {
                    Image(nsImage: plus)
                } else {
                    Text("Attach Workspace…")
                }
            }
        }
        .menuIndicator(.hidden)
        .disabled(isDisabled)
        .help(isDisabled ? "Workspace changes are unavailable." : "Attach Workspace…")
        .accessibilityLabel("Attach Workspace")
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
                        guard canConfirm(workspace) else { return }
                        await controller.attach(
                            workspaceID: workspace.key.objectID, to: timelineKey.objectID,
                            name: workspace.displayName
                        )
                    }
                }
                .disabled(!canConfirm(workspace))
            }
            Button("Cancel", role: .cancel) {
                pendingAttach = nil
            }
        } message: {
            if let workspace = pendingAttach, !canConfirm(workspace) {
                Text("The Workspace or its availability changed. Reopen the menu to check it again.")
            } else if let workspace = pendingAttach {
                Text("The Executor will be able to use its tools (\(workspace.trustLevel.displayName.lowercased())) during turns on this timeline.")
            }
        }
        .errorAlert("\(controller.failure(on: timelineKey.objectID)?.title ?? "")", message: Binding(
            get: { controller.failure(on: timelineKey.objectID)?.message },
            set: { if $0 == nil { controller.dismissFailure(on: timelineKey.objectID) } }
        ))
    }

    @ViewBuilder
    private func tools(_ workspace: NetworkWorkspaceRef) -> some View {
        ForEach(workspace.toolNames, id: \.self) { name in Text(name) }
        if let note = workspace.toolsNote { Text(note) }
        Divider()
    }

    @ViewBuilder
    private func availableItem(_ workspace: NetworkWorkspaceRef) -> some View {
        switch controller.menuAction(workspaceID: workspace.key.objectID, attachedIDs: Set(attachedIDs)) {
        case .attach:
            Button("Attach \(workspace.displayName)…") {
                pendingAttach = workspace
            }
            .disabled(!canConfirm(workspace))
        case let .unavailable(reason):
            Button("\(workspace.displayName) — \(reason)") {}
                .disabled(true)
        case .detach:
            EmptyView()
        }
    }
}
