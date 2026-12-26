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
    var pane: NetworkPanes.Pane = .first
    var split = false
    var activate: () -> Void = {}

    @Environment(\.networkWorkspaceController) private var workspaceController
    @State private var pendingAttach: NetworkWorkspaceRef?
    var focusRequest: Binding<UUID?> = .constant(nil)
    var scroll: Binding<ScrollPosition> = .constant(ScrollPosition(idType: String.self))
    @State private var sendFocusToken = 0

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

    private var workspaceMenu: NetworkWorkspaceMenu? {
        guard let workspaceController, timeline != nil else { return nil }
        return NetworkWorkspaceMenu(
            timelineKey: key, session: session, controller: workspaceController, pendingAttach: $pendingAttach
        )
    }

    private var isComposerDisabled: Bool { availability != .ready || model.history.isQuarantined }

    private func stop() {
        if let runningTurn, !runningTurn.isStopping { Task { await model.cancel(runningTurn.id) } }
    }

    private var commands: TimelineCommands {
        var focus: (@MainActor () -> Void)?
        var cancel: (@MainActor () -> Void)?
        if !isComposerDisabled { focus = { sendFocusToken += 1 } }
        if runningTurn?.isStopping == false { cancel = { stop() } }
        return TimelineCommands(
            key: key,
            focusComposer: focus,
            stop: cancel,
            workspaceMenu: workspaceMenu
        )
    }

    @ViewBuilder
    var body: some View {
        if pane == .second {
            chat.focusedSceneValue(\.besideCommands, commands)
        } else {
            chat.focusedSceneValue(\.timelineCommands, commands)
        }
    }

    private var chat: some View {
        let notice = NetworkChatNotice(blocked: availability.reason, quarantined: model.history.isQuarantined, error: model.errorMessage)
        return VStack(spacing: 0) {
            if split {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(timeline?.title ?? "Timeline").font(.headline).lineLimit(1)
                        Text(runtime?.name ?? "No Runtime").font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 4)
                    if let workspaceMenu { workspaceMenu.fixedSize() }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                Divider()
            }
            if let notice {
                switch notice {
                case let .locked(reason):
                    NetworkNoticeBanner(text: reason)
                case let .action(message):
                    HStack {
                        NetworkNoticeBanner(text: message)
                        Button("Dismiss", systemImage: "xmark", action: model.dismissError)
                            .labelStyle(.iconOnly).buttonStyle(.borderless).padding(.trailing)
                    }
                }
                Divider()
            }
            content
            Divider()
            ComposerView(
                // A button in the other pane can be clicked without taking keyboard focus.
                // A subsequent keystroke here should route commands back to this pane.
                text: Binding(get: { model.draft }, set: { value in
                    activate()
                    model.draft = value
                }),
                isSending: runningTurn != nil,
                isStopping: runningTurn?.isStopping == true,
                onSend: send,
                onCancel: stop,
                focusToken: sendFocusToken,
                isDisabled: isComposerDisabled,
                disabledReason: notice?.reason,
                maximumPromptBytes: model.maximumPromptBytes, onFocus: activate
            )
        }
        .onChange(of: focusRequest.wrappedValue, initial: true) { _, request in
            if request != nil {
                focusRequest.wrappedValue = nil
                sendFocusToken += 1
            }
        }
        .toolbar {
            if !split, let workspaceMenu {
                ToolbarItem(placement: .automatic) { workspaceMenu }
            }
        }
        // Runs again when the Timeline or its Runtime comes back, which also finds a lost Turn.
        .task(id: HistorySource(key: key, availability: availability)) {
            session.openSession(key)
            if availability.canReadHistory { await model.refresh() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !model.turns.isEmpty {
            NetworkTranscriptView(model: model, isOnline: availability.canReadHistory, position: scroll)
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
        activate()
        guard availability == .ready, model.sendDraft() else { return }
        sendFocusToken += 1
    }
}
