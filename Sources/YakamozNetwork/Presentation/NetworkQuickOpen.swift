import Foundation

public extension NetworkSidebarContent {
    /// Empty searches are a window's working set. A nonempty search shares the
    /// sidebar matcher and never injects unrelated pending requests into the results.
    func quickOpen(
        _ query: String, recent: [UUID], activity: (NetworkTimelineItem) -> NetworkTimelineActivity
    ) -> [Match] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var results: [Match] = []
        var running: [Match] = []
        var previous: [UUID: Match] = [:]
        for item in timelines where item.matches(text) {
            let state = activity(item)
            let result = Match(id: .timeline(item.id), title: item.timeline.title,
                               detail: "\(item.subtitle) · \(state.label)", symbol: "bubble.left")
            if !text.isEmpty { results.append(result); continue }
            switch state {
            case .waiting: results.append(result)
            case .running: running.append(result)
            default: previous[item.id.objectID] = result
            }
        }
        if text.isEmpty { return results + running + recent.compactMap { previous.removeValue(forKey: $0) } }
        results.append(contentsOf: networkMatches(text))
        let pages = [
            Match(id: .attention, title: "Attention", detail: "Page", symbol: "hand.raised"),
            Match(id: .network, title: "Network", detail: "Page", symbol: "network")
        ]
        return results + pages.filter { $0.title.localizedStandardContains(text) }
    }
}
