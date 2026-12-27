import SwiftUI
import YakamozNetwork

struct QuickOpenView: View {
    let session: NetworkClientSession
    let timelines: NetworkTimelineStore
    let recent: [UUID]
    let primary: NetworkObjectKey?
    let choose: (NetworkSidebarSelection, Bool) -> Void
    @State var query = ""
    @State private var highlighted: NetworkSidebarSelection?
    @FocusState private var searching: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let content = NetworkSidebarContent(catalog: session.catalog, openSessions: session.openSessions)
        let results = content.quickOpen(query, recent: recent, activity: timelines.activity(for:))
        let index = results.firstIndex { $0.id == highlighted } ?? 0
        let current = results.isEmpty ? nil : results[index]
        return VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find a Timeline, Executor, Workspace or page", text: $query)
                    .accessibilityLabel("Quick Open")
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($searching)
                    .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                        guard !hasMarkedText else { return .ignored }
                        guard !results.isEmpty else { return .handled }
                        let next = max(0, min(results.count - 1, index + (press.key == .downArrow ? 1 : -1)))
                        highlighted = results[next].id
                        return .handled
                    }
                    .onKeyPress(keys: [.return]) { key in
                        guard !hasMarkedText else { return .ignored }
                        guard let current else { return .handled }
                        let beside = key.modifiers.contains(.option)
                        if !beside || canOpenBeside(current.id) { open(current.id, beside: beside) }
                        return .handled
                    }
                Button("Close", systemImage: "xmark.circle.fill") { dismiss() }
                    .buttonStyle(.plain).labelStyle(.iconOnly).keyboardShortcut(.cancelAction)
            }
            .padding(16)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(results) { item in
                            let selected = current?.id == item.id
                            Button { open(item.id, beside: false) } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: item.symbol).frame(width: 22)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.title).lineLimit(1)
                                        Text(item.detail).foregroundStyle(.secondary).font(.caption).lineLimit(1)
                                    }
                                    Spacer()
                                    if selected { Image(systemName: "return").foregroundStyle(.secondary) }
                                }
                                .padding(9)
                                .background(selected ? Color.accentColor.opacity(0.15) : .clear,
                                            in: RoundedRectangle(cornerRadius: 7))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(item.id)
                            .accessibilityLabel("\(item.title), \(item.detail)")
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .padding(8)
                }
                .overlay {
                    if current == nil {
                        Text(query.isEmpty ? "Type to search the network." : "No matches.").foregroundStyle(.secondary)
                    }
                }
                .onChange(of: current?.id, initial: true) { _, id in
                    if let id, let current {
                        proxy.scrollTo(id)
                        AccessibilityNotification.Announcement("\(current.title), \(current.detail)").post()
                    }
                }
            }
            Divider()
            HStack {
                Text("↑ ↓  Move")
                Spacer()
                if let current, canOpenBeside(current.id) {
                    Button("Open Beside  ⌥↩") { open(current.id, beside: true) }.buttonStyle(.plain)
                }
                Text("Open  ↩")
            }
            .font(.callout).foregroundStyle(.secondary).padding(12)
        }
        .frame(width: 510, height: 404)
        .onAppear { searching = true }
        .onChange(of: query) { highlighted = nil }
    }

    private var hasMarkedText: Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true
    }

    private func canOpenBeside(_ item: NetworkSidebarSelection) -> Bool {
        guard case let .timeline(key) = item else { return false }
        return primary?.objectID != key.objectID
    }

    private func open(_ item: NetworkSidebarSelection, beside: Bool) {
        dismiss()
        choose(item, beside)
    }
}
