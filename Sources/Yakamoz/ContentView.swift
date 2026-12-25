import SwiftData
import SwiftUI
import YakamozCore
import YakamozNetwork

struct ContentView: View {
    @State private var selection: SidebarSelection?

    @Environment(\.networkSession) private var networkSession
    @Environment(\.networkTimelineStore) private var networkTimelineStore

    @Query(sort: \AgentModel.createdAt) private var agents: [AgentModel]
    @Query(filter: ConversationListQuery.standardPredicate) private var conversations: [ConversationModel]

    var body: some View {
        NavigationSplitView {
            AgentSidebarView(selection: $selection)
                .navigationSplitViewColumnWidth(min: 220, ideal: 280)
        } detail: {
            localDetail
        }
    }

    @ViewBuilder
    private var localDetail: some View {
        switch selection {
        case let .agent(agentId):
            if let agent = agents.first(where: { $0.id == agentId }) {
                OperatorHomeView(agent: agent)
            } else {
                unavailable
            }
        case let .timeline(timelineId):
            if let conversation = conversations.first(where: { $0.id == timelineId }) {
                ChatView(conversation: conversation)
            } else {
                unavailable
            }
        case let .network(networkSelection):
            if let networkSession, let networkTimelineStore {
                networkDetail(
                    networkSelection,
                    session: networkSession,
                    timelines: networkTimelineStore
                )
            } else {
                unavailable
            }
        case nil:
            unavailable
        }
    }

    /// Timelines open the network chat; Ascendants and Workspaces open
    /// detail surfaces whose timeline links route back through the sidebar selection.
    @ViewBuilder
    private func networkDetail(
        _ networkSelection: NetworkSidebarSelection,
        session: NetworkClientSession,
        timelines: NetworkTimelineStore
    ) -> some View {
        let openTimeline: (NetworkObjectKey) -> Void = { selection = .network(.timeline($0)) }
        switch networkSelection {
        case let .timeline(key):
            NetworkChatView(key: key, session: session, model: timelines.model(for: key.objectID))
                // Not the whole key: a restarted Node offers the same Timeline under a new
                // provider ID, and the view must keep the draft.
                .id(key.objectID)
                .onChange(of: session.currentKey(for: key)) { openTimeline($1) }
        case let .ascendant(key):
            NetworkAscendantDetailView(key: key, session: session, onOpenTimeline: openTimeline)
                .onChange(of: session.currentKey(for: key)) { selection = .network(.ascendant($1)) }
        case let .workspace(key):
            NetworkWorkspaceDetailView(key: key, session: session, onOpenTimeline: openTimeline)
                .onChange(of: session.currentKey(for: key)) { selection = .network(.workspace($1)) }
        }
    }

    private var unavailable: some View {
        ContentUnavailableView(
            "No Conversation Selected",
            systemImage: "bubble.left.and.bubble.right",
            description: Text("Choose an operator or conversation in the sidebar, or press ⌘N to start one.")
        )
    }
}
