import SwiftUI
import YakamozNetwork

/// The Turns of one network Timeline, oldest first.
struct NetworkTranscriptView: View {
    let model: NetworkTimelineModel
    let isOnline: Bool
    /// Follows the first visible Turn, which then keeps its place when older ones appear above it.
    @State private var position = ScrollPosition(idType: String.self)

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Outside the target layout: as the first target, it would keep the place itself.
                if model.history.hasOlder {
                    Button("Load Earlier Messages") { Task { await model.loadOlder() } }
                        .buttonStyle(.link)
                        .disabled(model.isLoadingHistory)
                }
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(model.turns) { turn in
                        NetworkTurnView(turn: turn, model: model, isOnline: isOnline)
                    }
                }
                .scrollTargetLayout()
            }
            .padding()
        }
        .defaultScrollAnchor(.bottom)
        .scrollPosition($position)
        // At the bottom, follow the answer that grows and not the first visible Turn.
        .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height - $0.visibleRect.maxY < 2 } action: { _, isAtBottom in
            if isAtBottom { position.scrollTo(edge: .bottom) }
        }
        .onChange(of: model.sendCount) { position.scrollTo(edge: .bottom) }
    }
}

private struct NetworkTurnView: View {
    let turn: NetworkTranscriptTurn
    let model: NetworkTimelineModel
    let isOnline: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if turn.prompt.isEmpty {
                Text("The start of this Turn is not loaded.").font(.callout).foregroundStyle(.secondary)
            } else {
                Text(turn.prompt)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityLabel("You: \(turn.prompt)")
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

            if let activity = turn.activity {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(activity)
                    Text(turn.startedAt, style: .timer).monospacedDigit()
                }
                .foregroundStyle(.secondary)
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
            DisclosureGroup("Thinking") {
                Text(text)
                    .font(.callout)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(.secondary)
        case let .tool(id):
            if let tool = turn.tools.first(where: { $0.id == id }) { NetworkToolView(tool: tool) }
        }
    }

    private func noticeView(_ notice: NetworkTurnNotice) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Label(notice.text, systemImage: notice.isError ? "exclamationmark.triangle" : "info.circle")
                .foregroundStyle(notice.isError ? Color.red : Color.secondary)
            switch notice.action {
            case .tryAgain: Button("Try Again") { model.retry(turn.id) }
            case .checkAgain: Button("Check Again") { model.retry(turn.id) }
            case .loadRest:
                Button("Load the Rest") { Task { await model.loadLater() } }.disabled(model.isLoadingHistory)
            case nil: EmptyView()
            }
        }
        .font(.callout)
    }
}

private struct NetworkToolView: View {
    let tool: NetworkTurnTool

    var body: some View {
        if let content = tool.content, !content.isEmpty {
            DisclosureGroup {
                Text(content)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } label: { label }
        } else {
            label
        }
    }

    private var label: some View {
        Label(tool.title ?? "Tool \(tool.id)", systemImage: symbol)
            .font(.callout)
            .foregroundStyle(tool.status == .failed ? Color.red : Color.secondary)
            .accessibilityLabel("Tool \(tool.title ?? tool.id), \(tool.status.rawValue)")
    }

    private var symbol: String {
        switch tool.status {
        case .completed: "checkmark.circle"
        case .failed: "xmark.circle"
        case .pending, .inProgress, .unknown: "gearshape"
        }
    }
}

private struct NetworkPlanView: View {
    let plan: NetworkTurnPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Plan").font(.callout.weight(.semibold))
            ForEach(plan.entries.indices, id: \.self) { index in
                Label(plan.entries[index].content, systemImage: symbol(plan.entries[index].status))
                    .font(.callout)
            }
            if plan.isTruncated {
                Text("The Node shortened this plan.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func symbol(_ status: String) -> String {
        switch status {
        case "completed": "checkmark.circle.fill"
        case "in_progress": "circle.dotted"
        default: "circle"
        }
    }
}

private struct NetworkPermissionView: View {
    let permission: NetworkTurnPermission
    let isAnswerSent: Bool
    let onAnswer: (Bool) -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Label(permission.title, systemImage: "hand.raised")
                    .textSelection(.enabled)
                Text("The Runtime may have omitted details of this action.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if isAnswerSent {
                Text("Answer sent").foregroundStyle(.secondary)
            } else {
                Button("Deny") { onAnswer(false) }
                Button("Allow") { onAnswer(true) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Permission request: \(permission.title)")
    }
}
