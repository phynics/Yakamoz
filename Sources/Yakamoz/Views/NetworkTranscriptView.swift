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
    /// Follows the first visible Turn, which then keeps its place when older ones appear above it.
    @Binding var position: ScrollPosition

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Outside the target layout: as the first target, it would keep the place itself.
                if model.history.hasOlder {
                    Button("Load Earlier Messages") { Task { await model.loadOlder() } }
                        .buttonStyle(.link)
                        .disabled(!isOnline || model.isLoadingHistory)
                }
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(model.turns) { turn in
                        NetworkTurnView(turn: turn, model: model, isOnline: isOnline, canSend: canSend)
                    }
                }
                .scrollTargetLayout()
            }
            .frame(maxWidth: Self.readingWidth)
            .padding(.horizontal, Self.inset)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.bottom)
        .scrollPosition($position)
        // At the bottom, follow the answer that grows and not the first visible Turn.
        .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height - $0.visibleRect.maxY < 2 } action: { _, isAtBottom in
            if isAtBottom { position.scrollTo(edge: .bottom) }
        }
        .onChange(of: model.sendCount) { position.scrollTo(edge: .bottom) }
    }

    static func promptWidth(in viewport: CGFloat) -> CGFloat {
        max(0, min(readingWidth, viewport - 2 * inset)) * 0.72
    }
}

private struct NetworkTurnView: View {
    let turn: NetworkTranscriptTurn
    let model: NetworkTimelineModel
    let isOnline: Bool
    let canSend: Bool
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
