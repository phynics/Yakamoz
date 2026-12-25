import Foundation
import Observation

/// The state of the New Timeline sheet.
@MainActor
@Observable
public final class NewTimelineForm {
    public var title = ""
    /// Set it through ``selectRuntime(_:)``, which also loads the allowed folders.
    public private(set) var runtimeID: UUID?
    /// An absolute folder. Empty means a scratch folder that the Node manages.
    public var folder = ""
    /// The folders that the operator of the Node allows. Empty means: scratch only.
    public private(set) var allowedFolders: [String] = []
    public private(set) var isCreating = false
    public private(set) var errorMessage: String?

    private let actions: any NetworkTimelineActions

    public init(actions: any NetworkTimelineActions) {
        self.actions = actions
    }

    public var canCreate: Bool { !trimmedTitle.isEmpty && runtimeID != nil && !isCreating }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    public func selectRuntime(_ id: UUID?) async {
        runtimeID = id
        allowedFolders = []
        folder = ""
        guard let id else { return }
        // An older Runtime does not list folders. Then only a scratch folder is offered.
        let folders = (try? await actions.projectRoots(runtimeInstanceID: id)) ?? []
        guard runtimeID == id else { return }
        allowedFolders = folders
    }

    /// Returns the ID of the new Timeline, or `nil` after a refusal.
    public func create() async -> UUID? {
        guard canCreate, let runtimeID else { return nil }
        isCreating = true
        defer { isCreating = false }
        let folder = folder.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let id = try await actions.createTimeline(
                title: trimmedTitle, runtimeInstanceID: runtimeID, projectPath: folder.isEmpty ? nil : folder
            )
            errorMessage = nil
            return id
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}
