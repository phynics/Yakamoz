import SwiftUI
import YakamozNetwork

extension EnvironmentValues {
    @Entry var expandTranscriptDetails = false
}

/// The Turns of one network Timeline, oldest first.
struct NetworkTranscriptView: View {
    private static let readingWidth: CGFloat = 740
    private static let inset: CGFloat = 20
    let model: NetworkTimelineModel
    let isOnline: Bool
    let canSend: Bool
    @Binding var reading: NetworkPanes.Position
    @State private var position: ScrollPosition
    @State private var scrolling = false
    @State private var firstVisible: String?

    private struct Viewport: Equatable {
        let visible: CGRect
        let content: CGSize
        var atBottom: Bool { content.height - visible.maxY < 2 }
    }

    init(model: NetworkTimelineModel, isOnline: Bool, canSend: Bool, reading: Binding<NetworkPanes.Position>) {
        self.model = model
        self.isOnline = isOnline
        self.canSend = canSend
        _reading = reading
        switch reading.wrappedValue {
        case .latest: _position = State(initialValue: ScrollPosition(idType: String.self))
        case let .turn(id): _position = State(initialValue: ScrollPosition(id: id, anchor: .top))
        }
    }

    private func pin(_ id: String?) {
        if let id, reading != .turn(id) { reading = .turn(id) }
    }

    var body: some View {
        let turns = model.turns
        ScrollView {
            VStack(spacing: 20) {
                // Outside the target layout: as the first target, it would keep the place itself.
                if model.history.hasOlder {
                    Button("Load Earlier Messages") { Task { await model.loadOlder() } }
                        .buttonStyle(.link)
                        .disabled(!isOnline || model.isLoadingHistory)
                }
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(turns) { turn in
                        NetworkTurnView(turn: turn, model: model, isOnline: isOnline, canSend: canSend,
                                        isLatest: turn.id == turns.last?.id)
                    }
                }
                .scrollTargetLayout()
            }
            .frame(maxWidth: Self.readingWidth)
            .padding(.horizontal, Self.inset)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.bottom, for: .alignment)
        .defaultScrollAnchor(reading == .latest ? .bottom : .top, for: .initialOffset)
        .defaultScrollAnchor(reading == .latest ? .bottom : .top, for: .sizeChanges)
        .scrollPosition($position)
        .onScrollPhaseChange { _, phase in
            scrolling = phase == .interacting || phase == .decelerating
        }
        .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.01) { ids in
            let visible = Set(ids)
            firstVisible = turns.first { visible.contains($0.id) }?.id
            // Visibility can arrive one layout pass after the offset change.
            // Use the new top Turn even for a scroll initiated by VoiceOver.
            if reading != .latest { pin(firstVisible) }
        }
        .onScrollGeometryChange(for: Viewport.self) {
            Viewport(visible: $0.visibleRect, content: $0.contentSize)
        } action: { old, new in
            // Scroll bars and accessibility actions can change the offset without
            // an interacting phase. Resizing and growing answers change the extent.
            guard old.visible.minY != new.visible.minY,
                  scrolling || (old.visible.size == new.visible.size && old.content == new.content) else { return }
            if new.atBottom {
                if reading != .latest { reading = .latest }
            } else if reading == .latest && new.visible.minY < old.visible.minY {
                pin(firstVisible ?? position.viewID(type: String.self))
            }
        }
        .onChange(of: reading) {
            if reading == .latest { position.scrollTo(edge: .bottom) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if reading != .latest {
                HStack {
                    Text("Reading earlier messages").foregroundStyle(.secondary)
                    Spacer()
                    Button("Latest", systemImage: "arrow.down") { reading = .latest }
                        .help("Show the latest message and follow new replies")
                }
                .font(.callout)
                .padding(.horizontal, 16).padding(.vertical, 6)
                .background(.bar)
            }
        }
    }

    static func promptWidth(in viewport: CGFloat) -> CGFloat {
        max(0, min(readingWidth, viewport - 2 * inset)) * 0.72
    }
}

/// Track the actual end of a result, even when a single answer fills several screens.
private struct ResultVisibility: View {
    let model: NetworkTimelineModel
    let turnID: String
    let result: NetworkTimelineStore.Result
    @Environment(NetworkTimelineStore.self) private var store: NetworkTimelineStore?
    @Environment(\.appearsActive) private var active
    @Environment(\.scenePhase) private var phase
    @State private var visible = false

    var body: some View {
        Color.clear.frame(height: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onScrollVisibilityChange { visible = $0 }
            .onChange(of: visible && active && phase == .active, initial: true) { _, inFront in
                if inFront { store?.markSeen(result, turnID: turnID, in: model) }
            }
    }
}

private struct NetworkTurnView: View {
    let turn: NetworkTranscriptTurn
    let model: NetworkTimelineModel
    let isOnline: Bool
    let canSend: Bool
    let isLatest: Bool
    @Environment(\.expandTranscriptDetails) private var expandDetails
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if turn.prompt.isEmpty {
                Text("The start of this Turn is not loaded.").font(.callout).foregroundStyle(.secondary)
            } else {
                Text(turn.prompt)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityLabel("You: \(turn.prompt)")
                    .contextMenu {
                        Button("Copy Prompt", systemImage: "doc.on.doc") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(turn.prompt, forType: .string)
                        }
                    }
                    .containerRelativeFrame(.horizontal, alignment: .trailing) { width, _ in
                        NetworkTranscriptView.promptWidth(in: width)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            ForEach(turn.plans) { NetworkPlanView(plan: $0) }

            // Segments only grow or get replaced as a whole, so the index is a stable ID.
            ForEach(turn.segments.indices, id: \.self) { index in
                segment(turn.segments[index])
            }

            ForEach(turn.permissions) { permission in
                if let decision = permission.decision {
                    Text(decision).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                        .overlay(alignment: .bottom) {
                            if isLatest && permission.endedWithoutDecision {
                                ResultVisibility(model: model, turnID: turn.id, result: .decision(permission.id))
                            }
                        }
                } else if isOnline {
                    NetworkPermissionView(permission: permission, isAnswerSent: model.isAnswerSent(permission, in: turn.id)) { approved in
                        Task { await model.answer(permission, in: turn.id, approved: approved) }
                    }
                    .disabled(turn.isStopping || model.isSendingAnswer(permission, in: turn.id))
                }
            }

            if isOnline, let activity = turn.activity {
                HStack(spacing: 6) {
                    if reduceMotion { Image(systemName: "ellipsis.circle") }
                    else { ProgressView().controlSize(.small) }
                    Text(activity)
                    Text(turn.startedAt, style: .timer).monospacedDigit()
                }
                .foregroundStyle(.secondary)
            }

            if !isOnline, turn.phase == .running {
                Text("Result not known. This Turn may still be running.").foregroundStyle(.secondary)
            }
            if let notice = turn.notice { noticeView(notice) }
        }
        .overlay(alignment: .bottom) {
            if isLatest, case .ended = turn.phase {
                ResultVisibility(model: model, turnID: turn.id, result: .end)
            }
        }
    }

    @ViewBuilder
    private func segment(_ segment: NetworkTurnSegment) -> some View {
        switch segment {
        case let .text(text):
            AnswerTextView(text: text, isRunning: turn.phase == .running)
        case let .thought(text):
            NetworkThoughtView(text: text, isExpanded: expandDetails)
        case let .tool(id):
            if let tool = turn.tools.first(where: { $0.id == id }) {
                NetworkToolView(tool: tool, isExpanded: expandDetails)
            }
        }
    }

    private func noticeView(_ notice: NetworkTurnNotice) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Label(notice.text, systemImage: notice.isError ? "exclamationmark.triangle" : "info.circle")
                .foregroundStyle(notice.isError ? Color.red : Color.secondary)
            switch notice.action {
            case .tryAgain: Button("Try Again") { model.retry(turn.id) }.disabled(!canSend || model.isBusy)
            case .checkAgain: Button("Check Again") { model.retry(turn.id) }.disabled(!isOnline)
            case .loadRest:
                Button("Load the Rest") { Task { await model.loadLater() } }.disabled(!isOnline || model.isLoadingHistory)
            case nil:
                if turn.phase == .ended(.cancelled), !turn.prompt.isEmpty {
                    if model.draft.isEmpty && canSend {
                        Button("Send Again…") { model.prepareResend(turn.id) }
                            .help("Put this message in the composer for review")
                    } else {
                        Button("Copy Message") { copyNetworkValue(turn.prompt) }
                    }
                }
            }
        }
        .font(.callout)
    }
}

private struct NetworkThoughtView: View {
    let text: String
    @State var isExpanded: Bool

    var body: some View {
        DisclosureGroup("Thinking", isExpanded: $isExpanded) {
            Text(text)
                .font(.callout)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 12)
                .padding(.vertical, 4)
                .overlay(alignment: .leading) { Capsule().fill(.tertiary).frame(width: 2) }
        }
        .foregroundStyle(.secondary)
    }
}

private struct NetworkToolView: View {
    let tool: NetworkTurnTool
    @State var isExpanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let content = tool.content, !content.isEmpty {
            DisclosureGroup(isExpanded: $isExpanded) {
                TranscriptOutput(title: "Tool output", content: content)
                    .padding(.top, 4)
            } label: { label }
        } else {
            label
        }
    }

    private var label: some View {
        HStack(spacing: 6) {
            switch tool.status {
            case .completed: Image(systemName: "checkmark.circle").foregroundStyle(.green)
            case .failed: Image(systemName: "xmark.circle").foregroundStyle(.red)
            case .pending, .inProgress:
                if reduceMotion { Image(systemName: "ellipsis.circle") }
                else { ProgressView().controlSize(.mini) }
            case .unknown: Image(systemName: "questionmark.circle")
            }
            Text(tool.title ?? "Tool \(tool.id)")
        }
        .font(.callout)
        .foregroundStyle(tool.status == .failed ? Color.red : Color.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tool \(tool.title ?? tool.id), \(tool.status == .inProgress ? "in progress" : tool.status.rawValue)")
    }
}

private struct NetworkPlanView: View {
    let plan: NetworkTurnPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Plan").fontWeight(.semibold)
                Spacer()
                Text("\(plan.completedCount) of \(plan.entries.count)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            ForEach(plan.entries.indices, id: \.self) { index in
                let step = plan.entries[index]
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    indicator(step.status).frame(width: 14)
                    Text(step.content)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityLabel("\(step.content), \(step.stateLabel)")
            }
            if plan.isTruncated {
                Text("The holder shortened this plan.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .padding(12)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator.opacity(0.6)))
    }

    @ViewBuilder
    private func indicator(_ status: String) -> some View {
        switch status {
        case "completed": Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case "in_progress": Image(systemName: "circle.dotted").foregroundStyle(Color.accentColor)
        case "pending": Image(systemName: "circle").foregroundStyle(.secondary)
        default: Image(systemName: "questionmark.circle").foregroundStyle(.secondary)
        }
    }
}

private struct NetworkPermissionView: View {
    let permission: NetworkTurnPermission
    let isAnswerSent: Bool
    let onAnswer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(isAnswerSent ? "Waiting for confirmation" : "The Executor is waiting for approval")
                    .font(.callout.weight(.semibold))
            } icon: {
                Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
            }
            Text(verbatim: permission.title)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Text("The Executor may have omitted details of this action.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                if isAnswerSent {
                    Label("Answer sent", systemImage: "paperplane").foregroundStyle(.secondary)
                } else {
                    Button("Deny", systemImage: "xmark") { onAnswer(false) }
                    Button("Allow", systemImage: "checkmark") { onAnswer(true) }
                        .buttonStyle(.borderedProminent)
                }
            }
            .labelStyle(.titleAndIcon)
            .frame(minHeight: 26)
        }
        .padding(12)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.orange.opacity(0.45)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Permission request")
    }
}
