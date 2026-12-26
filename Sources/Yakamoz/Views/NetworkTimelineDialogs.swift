import SwiftUI
import YakamozNetwork

/// What the user creates or renames now.
@MainActor
@Observable
final class NetworkTimelineDialogs {
    var isCreating = false
    /// A created Timeline that its Node has not advertised yet.
    var createdID: UUID?
    var renamed: NetworkTimelineRef?
    var newTitle = ""

    func rename(_ timeline: NetworkTimelineRef) {
        newTitle = timeline.title
        renamed = timeline
    }
}

/// Shows the sheet for a new Timeline and the alerts for renaming one. It draws nothing itself.
///
/// Put it behind the list and not on a `Section`: SwiftUI gives the modifiers of a `Section`
/// to each of its rows, so every row would show its own sheet.
struct NetworkTimelineDialogsView: View {
    @Bindable var dialogs: NetworkTimelineDialogs
    let session: NetworkClientSession
    let actions: any NetworkTimelineActions
    /// Called when a created Timeline is on the network.
    let onOpen: (NetworkObjectKey) -> Void

    @Environment(\.uiCoordinator) private var coordinator
    @State private var errorMessage: String?

    var body: some View {
        Color.clear
            .sheet(isPresented: $dialogs.isCreating) {
                NewTimelineSheet(
                    form: NewTimelineForm(actions: actions), runtimes: session.usableRuntimes,
                    onCreate: { dialogs.createdID = $0 }
                )
            }
            .onChange(of: coordinator.newTimelineToken) { dialogs.isCreating = true }
            .onChange(of: dialogs.createdID.flatMap(session.timeline(id:))?.key) { _, key in
                guard let key else { return }
                dialogs.createdID = nil
                onOpen(key)
            }
            .alert(
                "Rename Timeline",
                isPresented: Binding(get: { dialogs.renamed != nil }, set: { if !$0 { dialogs.renamed = nil } }),
                presenting: dialogs.renamed
            ) { timeline in
                TextField("Title", text: $dialogs.newTitle)
                Button("Rename") { rename(timeline) }
                Button("Cancel", role: .cancel) {}
            }
            .errorAlert("Couldn't Rename the Timeline", message: $errorMessage)
    }

    private func rename(_ timeline: NetworkTimelineRef) {
        let title = dialogs.newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != timeline.title else { return }
        Task {
            // The selected owner can leave while the rename alert is open.
            guard session.canEditTimeline(timeline.key) else { return }
            do {
                try await actions.renameTimeline(timeline.key.objectID, to: title)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
