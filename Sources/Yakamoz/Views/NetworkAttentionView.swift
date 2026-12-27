import SwiftUI
import YakamozNetwork

struct NetworkAttentionView: View {
    let page: NetworkAttention
    var coverage: NetworkAttentionCoverage = .complete
    var back: (() -> Void)?
    var canRetry: (NetworkTimelineItem) -> Bool = { _ in false }
    let open: (NetworkObjectKey) -> Void

    // Keep the footprint of each resolved card for this visit. A quick second click
    // must never reach Allow on a different request when the Node answers instantly.
    @State private var slots: [NetworkAttentionEntry.ID] = []
    @State private var heights: [NetworkAttentionEntry.ID: CGFloat] = [:]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let back {
                    Button("Back to Timeline", systemImage: "chevron.backward", action: back)
                        .buttonStyle(.link)
                }
                if coverage != .complete {
                    coverageNotice
                } else if page.approvals.isEmpty && page.issues.isEmpty && page.running.isEmpty {
                    ContentUnavailableView(
                        "Nothing Waiting", systemImage: "checkmark.circle",
                        description: Text("No active Turns or pending requests on the connected Nodes.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 220)
                }
                approvals
                group("Needs attention", entries: page.issues)
                group("Running", entries: page.running)
                ApprovalNotificationSetting(offer: true)
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .onChange(of: page.approvals.map(\.id), initial: true) { _, ids in
            if ids.isEmpty {
                slots = []
                heights = [:]
            } else {
                slots.append(contentsOf: ids.filter { !slots.contains($0) })
            }
        }
    }

    @ViewBuilder
    private var coverageNotice: some View {
        switch coverage {
        case .unavailable:
            Label("Waiting for a connected Node.", systemImage: "network.slash")
        case .checking:
            Label("Checking Nodes for running Turns…", systemImage: "magnifyingglass")
        case .incomplete:
            Label("Some Timelines could not be checked. Yakamoz will try again.", systemImage: "exclamationmark.triangle")
                .fixedSize(horizontal: false, vertical: true)
        case .complete:
            EmptyView()
        }
    }

    @ViewBuilder
    private var approvals: some View {
        if !page.approvals.isEmpty {
            let cards = Dictionary(uniqueKeysWithValues: page.approvals.map { ($0.id, $0) })
            VStack(alignment: .leading, spacing: 12) {
                Text("Needs approval").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                ForEach(slots, id: \.self) { id in
                    if let card = cards[id] {
                        AttentionCard(entry: card) { open(card.item.id) }
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[id] = $0 }
                    } else {
                        Label("Request no longer pending", systemImage: "minus.circle")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: heights[id])
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func group(_ title: String, entries: [NetworkAttentionEntry]) -> some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                ForEach(entries) { entry in
                    AttentionCard(entry: entry, canRetry: canRetry(entry.item)) { open(entry.item.id) }
                }
            }
        }
    }
}

private struct AttentionCard: View {
    let entry: NetworkAttentionEntry
    var canRetry = false
    let open: () -> Void

    private var answer: String {
        entry.turn.segments.compactMap { segment -> String? in
            if case let .text(text) = segment { return text }
            return nil
        }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.item.timeline.title).font(.headline)
                    Text(entry.item.subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Open", action: open)
                    .accessibilityLabel("Open \(entry.item.timeline.title)")
            }
            if let permission = entry.permission {
                Text(entry.turn.prompt).lineLimit(1)
                if !answer.isEmpty {
                    Text(answer).lineLimit(3).truncationMode(.head).foregroundStyle(.secondary)
                }
                Divider()
                Label {
                    Text(permission.title).fontWeight(.medium).textSelection(.enabled)
                } icon: {
                    Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
                }
                Text("Details can be missing here. Open the Timeline to see more.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    if entry.askedAt != nil {
                        TimelineView(.periodic(from: .now, by: 10)) { context in
                            Text("Asked \(entry.ageInSeconds(at: context.date) ?? 0) s ago")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if entry.isAnswerSent {
                        Label("Answer sent", systemImage: "paperplane")
                            .foregroundStyle(.secondary)
                    } else {
                        Button("Deny") { answer(permission, approved: false) }
                        Button("Allow") { answer(permission, approved: true) }
                    }
                }
                .frame(minHeight: 26)
                .disabled(entry.turn.isStopping || entry.model.isSendingAnswer(permission, in: entry.turn.id))
                if let error = entry.model.errorMessage { Text(error).foregroundStyle(.red) }
            } else if case .attention(.undecided) = entry.activity {
                Text("The Node stopped waiting for an answer. Open the Timeline to see what happened.")
            } else if let notice = entry.turn.notice {
                Text(notice.text)
                switch notice.action {
                case .tryAgain: Button("Try Again") { entry.model.retry(entry.turn.id) }.disabled(!canRetry || entry.model.isBusy || entry.model.waitingForTurnStatus || entry.model.history.isQuarantined)
                case .checkAgain: Button("Check Again") { entry.model.retry(entry.turn.id) }
                default: EmptyView()
                }
            } else {
                HStack {
                    Text(entry.turn.activity ?? "Working…")
                    Text(entry.turn.startedAt, style: .timer).monospacedDigit()
                    Spacer()
                    Button("Stop") { Task { await entry.model.cancel(entry.turn.id) } }
                        .disabled(entry.turn.isStopping)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator) }
    }

    private func answer(_ request: NetworkTurnPermission, approved: Bool) {
        Task { await entry.model.answer(request, in: entry.turn.id, approved: approved) }
    }
}
