import SwiftUI
import YakamozNetwork

/// The transcript and the composer of a selected network Timeline.
///
/// The view owns no Turn: `model` comes from ``NetworkTimelineStore`` and outlives it, so the
/// draft is there too.
struct NetworkChatView: View {
    let key: NetworkObjectKey
    let session: NetworkClientSession
    let model: NetworkTimelineModel

    @Environment(\.networkWorkspaceController) private var workspaceController
    @Environment(\.networkInspection) private var inspection
    @Environment(\.uiCoordinator) private var coordinator
    @SceneStorage("networkInspector.isOpen") private var isInspectorOpen = false
    @State private var composerFocusToken = 0

    private var timeline: NetworkTimelineRef? {
        guard case let .timeline(timeline)? = session.object(for: key) else { return nil }
        return timeline
    }

    private var runtime: NetworkRuntime? {
        timeline.flatMap { session.catalog.runtime(for: $0) }
    }

    private struct HistorySource: Equatable {
        let key: NetworkObjectKey
        let availability: NetworkChatAvailability
    }

    private var availability: NetworkChatAvailability {
        guard let timeline else { return .blocked(reason: "This Timeline is no longer on the network.") }
        return .resolve(
            connection: session.state,
            status: .of(timeline, isOffline: !session.isLive(key)),
            isArchived: timeline.isArchived,
            hasRuntime: runtime != nil
        )
    }

    /// The Turn that the Stop button cancels.
    private var runningTurn: NetworkTranscriptTurn? {
        model.turns.last { $0.phase == .running }
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            if let reason = availability.reason {
                NetworkNoticeBanner(text: reason)
                Divider()
            } else if model.history.isQuarantined {
                NetworkNoticeBanner(text: "The Node found a damaged journal for this Timeline. It is read-only.")
                Divider()
            }
            if let message = model.errorMessage {
                NetworkNoticeBanner(text: message)
                Divider()
            }
            content
            Divider()
            ComposerView(
                text: $model.draft,
                isSending: runningTurn != nil,
                isStopping: runningTurn?.isStopping == true,
                onSend: send,
                onCancel: { if let runningTurn { Task { await model.cancel(runningTurn.id) } } },
                focusToken: composerFocusToken,
                isDisabled: availability != .ready || model.history.isQuarantined,
                disabledReason: availability.reason
            )
        }
        .navigationTitle(timeline?.title ?? "Timeline")
        .navigationSubtitle(NetworkSidebarContent(catalog: session.catalog, openSessions: session.openSessions)
            .timelines.first { $0.id == key }?.subtitle ?? "")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Inspector", systemImage: "sidebar.trailing") { isInspectorOpen.toggle() }
                    .help(isInspectorOpen ? "Hide inspector (⌘I)" : "Show inspector (⌘I)")
            }
            if let workspaceController, timeline != nil {
                ToolbarItem(placement: .automatic) {
                    NetworkWorkspaceMenu(timelineKey: key, session: session, controller: workspaceController)
                }
            }
        }
        .inspector(isPresented: $isInspectorOpen) {
            if let inspection {
                NetworkInspectorView(timelineID: key.objectID, isOnline: session.state == .online, transport: inspection)
                    .inspectorColumnWidth(min: 280, ideal: 360, max: 640)
            }
        }
        .onChange(of: coordinator.toggleInspectorToken) { isInspectorOpen.toggle() }
        // Runs again when the Timeline or its Runtime comes back, which also finds a lost Turn.
        .task(id: HistorySource(key: key, availability: availability)) {
            session.openSession(key)
            if availability.canReadHistory { await model.refresh() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !model.turns.isEmpty {
            NetworkTranscriptView(model: model, isOnline: availability.canReadHistory)
        } else if model.isLoadingHistory {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !model.hasLoadedHistory {
            ContentUnavailableView {
                Label("Messages Not Loaded", systemImage: "exclamationmark.triangle")
            } actions: {
                Button("Try Again") { Task { await model.loadNewest() } }
                    .disabled(!availability.canReadHistory)
            }
            .frame(maxHeight: .infinity)
        } else {
            ContentUnavailableView(
                "No Messages",
                systemImage: "bubble.left.and.bubble.right",
                description: Text("This Timeline has no Turns yet.")
            )
            .frame(maxHeight: .infinity)
        }
    }

    private func send() {
        guard availability == .ready, model.sendDraft() else { return }
        composerFocusToken += 1
    }
}
