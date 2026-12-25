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
    /// Set after a Create with an unknown outcome. It stays, because a later refusal says
    /// nothing about the first try.
    public private(set) var duplicateWarning: String?

    private var isCancelled = false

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

    /// Call it when the user closes the sheet. A Create that runs cannot be taken back from
    /// the Node, but ``create()`` does not return its Timeline any more.
    public func cancel() { isCancelled = true }

    /// Returns the ID of the new Timeline, or `nil` after a refusal or ``cancel()``.
    public func create() async -> UUID? {
        guard canCreate, let runtimeID else { return nil }
        isCreating = true
        defer { isCreating = false }
        // The user can edit the field while the call runs.
        let title = trimmedTitle
        let folder = folder.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let id = try await actions.createTimeline(
                title: title, runtimeInstanceID: runtimeID, projectPath: folder.isEmpty ? nil : folder
            )
            errorMessage = nil
            return isCancelled ? nil : id
        } catch {
            errorMessage = error.localizedDescription
            if Self.mayHaveCreated(error) {
                duplicateWarning = "The Timeline “\(title)” may exist. Cancel and look for it in the sidebar before you create it again."
            }
            return nil
        }
    }

    private static func mayHaveCreated(_ error: any Error) -> Bool {
        guard let error = error as? NetworkCallError else { return true }
        return switch error.reasonCode {
        // Without a connection, the call was never sent.
        case "notConnected": false
        // The Node answered, but this client cannot use the answer.
        case "invalidResponse", "providerMismatch": true
        default: error.leavesOutcomeUnknown
        }
    }
}
