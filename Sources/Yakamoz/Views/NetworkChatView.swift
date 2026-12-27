import SwiftUI
import YakamozNetwork

/// The store owns the transcript and draft. Each pane verifies its route before enabling Send.
struct NetworkChatView: View {
    let key: NetworkObjectKey
    let session: NetworkClientSession
    let model: NetworkTimelineModel
    var pane: NetworkPanes.Pane = .first
    var split = false
    var activate: () -> Void = {}
    var create: () -> Void = {}
    var show: (NetworkSidebarSelection) -> Void = { _ in }

    @Environment(\.networkWorkspaceController) private var workspaceController
    @State private var pendingAttach: NetworkWorkspaceRef?
    var focusRequest: Binding<UUID?> = .constant(nil)
    var reading: Binding<NetworkPanes.Position> = .constant(.latest)
    @State private var sendFocusToken = 0
    @State private var verified: HistorySource?
    @State private var failed: HistorySource?
    @State private var revision = 0

    private var timeline: NetworkTimelineRef? {
        guard case let .timeline(timeline)? = session.object(for: key) else { return nil }
        return timeline
    }

    private struct HistorySource: Equatable {
        let key: NetworkObjectKey
        let availability: NetworkChatAvailability
        let executor: NetworkObjectKey?
        let attachments: [NetworkTimelineComposition.Attachment]
        let revision: Int
    }

    private func composition(_ timeline: NetworkTimelineRef) -> NetworkTimelineComposition {
        let index = NetworkCompositionCatalog(session.catalog, effective: workspaceController?.effectiveStatuses ?? [:])
        return session.composition(of: timeline, in: index)
    }

    private func source(_ timeline: NetworkTimelineRef, _ parts: NetworkTimelineComposition) -> HistorySource {
        var availability = NetworkChatAvailability.resolve(
            connection: session.state, status: .of(timeline, isOffline: !parts.holderAvailable),
            isArchived: timeline.isArchived, hasRuntime: parts.executorAvailable
        )
        if availability == .ready, let hold = parts.hold { availability = .readOnly(reason: hold.reason) }
        return HistorySource(key: key, availability: availability, executor: parts.executor?.key,
                             attachments: parts.workspaces, revision: revision)
    }

    private var runningTurn: NetworkTranscriptTurn? {
        model.turns.last { $0.phase == .running }
    }

    private var workspaceMenu: NetworkWorkspaceMenu? {
        guard let workspaceController, timeline != nil else { return nil }
        return NetworkWorkspaceMenu(
            timelineKey: key, session: session, controller: workspaceController, pendingAttach: $pendingAttach
        )
    }

    private var allowsDraft: Bool {
        timeline?.isArchived == false && timeline?.compatibility.isCompatible == true && !model.history.isQuarantined
    }

    private func stop() {
        if let runningTurn, !runningTurn.isStopping { Task { await model.cancel(runningTurn.id) } }
    }

    private var commands: TimelineCommands {
        var focus: (@MainActor () -> Void)?
        var cancel: (@MainActor () -> Void)?
        if allowsDraft { focus = { sendFocusToken += 1 } }
        if runningTurn?.isStopping == false { cancel = { stop() } }
        var latest: (@MainActor () -> Void)?
        if reading.wrappedValue != .latest { latest = { reading.wrappedValue = .latest } }
        return TimelineCommands(key: key, showLatest: latest, focusComposer: focus, stop: cancel, workspaceMenu: workspaceMenu)
    }

    @ViewBuilder
    var body: some View {
        if let timeline {
            let parts = composition(timeline)
            let chat = self.chat(timeline, parts: parts, source: source(timeline, parts))
            if pane == .second {
                chat.focusedSceneValue(\.besideCommands, commands)
            } else {
                chat.focusedSceneValue(\.timelineCommands, commands)
            }
        }
    }

    private func chat(_ timeline: NetworkTimelineRef, parts: NetworkTimelineComposition, source: HistorySource) -> some View {
        let canRead = source.availability.canReadHistory
        let hold = allowsDraft ? parts.hold : nil
        let notice = NetworkChatNotice(blocked: source.availability.reason, quarantined: model.history.isQuarantined,
                                       error: model.errorMessage)
        let canSend = allowsDraft && source.availability == .ready && verified == source && !model.waitingForTurnStatus
        let reason: String? = if hold == .checking { "Checking availability…" }
            else if hold != nil { "Send is off while on hold." }
            else if let reason = notice?.reason { reason }
            else if model.waitingForTurnStatus { "Waiting for the running Turn to be checked." }
            else { canSend ? nil : "Waiting for current history." }
        return VStack(spacing: 0) {
            if split {
                Text(timeline.title).font(.headline).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.top, 8)
            }
            NetworkCompositionBar(parts: parts, workspaceMenu: workspaceMenu, canCreate: session.canCreateTimeline,
                                  create: { activate(); create() }, show: show)
            Divider()
            if let hold {
                NetworkHoldView(hold: hold, model: model, holder: parts.holder, canRefresh: session.state.isOnline) {
                    revision += 1
                    Task {
                        await session.forceRefresh()
                        await workspaceController?.refreshStatuses(workspaceIDs: timeline.attachedWorkspaceIDs)
                    }
                }
                Divider()
            } else if failed == source {
                HStack {
                    NetworkNoticeBanner(text: model.errorMessage ?? "Couldn’t check the latest Turn.")
                    Button("Check Again") { revision += 1 }.padding(.trailing)
                }
                Divider()
            } else if let notice {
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
            content(canRead: canRead, canSend: canSend)
            Divider()
            if let warning = model.resendWarning { NetworkNoticeBanner(text: warning) }
            ComposerView(
                text: Binding(get: { model.draft }, set: { value in
                    activate()
                    model.draft = value
                }),
                isSending: runningTurn != nil,
                isStopping: runningTurn?.isStopping == true,
                onSend: send, onCancel: stop, focusToken: sendFocusToken,
                isDisabled: !canSend, allowsDraft: allowsDraft, disabledReason: reason,
                maximumPromptBytes: model.maximumPromptBytes, onFocus: activate
            )
        }
        .onChange(of: focusRequest.wrappedValue, initial: true) { _, request in
            if request != nil {
                focusRequest.wrappedValue = nil
                sendFocusToken += 1
            }
        }
        .task(id: source) {
            session.openSession(key)
            verified = nil
            failed = nil
            guard canRead else { return }
            let success = await model.refresh()
            guard !Task.isCancelled else { return }
            if success { verified = source } else { failed = source }
        }
    }

    @ViewBuilder
    private func content(canRead: Bool, canSend: Bool) -> some View {
        if !model.turns.isEmpty {
            NetworkTranscriptView(model: model, isOnline: canRead, canSend: canSend, reading: reading)
        } else if model.isLoadingHistory {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !model.hasLoadedHistory {
            ContentUnavailableView("Messages Not Loaded", systemImage: "exclamationmark.triangle")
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
        guard let timeline, allowsDraft, runningTurn == nil else { return }
        let current = source(timeline, composition(timeline))
        guard current.availability == .ready, verified == current, model.sendDraft() else { return }
        reading.wrappedValue = .latest
        sendFocusToken += 1
    }
}

private struct NetworkHoldView: View {
    let hold: NetworkTimelineComposition.Hold
    let model: NetworkTimelineModel
    let holder: String
    let canRefresh: Bool
    let check: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: hold == .checking ? "magnifyingglass" : "pause.fill")
                .foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                if hold == .checking {
                    Text(hold.reason)
                } else {
                    Text("On hold").fontWeight(.medium)
                    Text(hold.reason + (hold == .holder ? model.lastSeenTurn.map { " \($0)" } ?? "" : ""))
                        .fixedSize(horizontal: false, vertical: true)
                    if hold == .holder, let contact = model.lastContact {
                        Text("Last contact \(contact, format: .dateTime.hour().minute())").foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
            if hold != .checking {
                Menu("Options") {
                    Button("Check Again", action: check).disabled(!canRefresh)
                    Button("Mend…") {}.disabled(true)
                    Text(hold == .holder ? "Only \(holder) can change this Timeline’s parts." :
                         "This version of Gnostic can’t replace missing parts.")
                    Text("You can wait and keep writing. There is no placed copy to fork from.")
                }
                .fixedSize().menuStyle(.borderlessButton)
            }
        }
        .font(.callout)
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Color.secondary.opacity(0.07))
    }
}
