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
    public private(set) var folders = Folders.loaded([])
    public private(set) var isCreating = false
    public private(set) var errorMessage: String?
    /// Set after a Create with an unknown outcome. It stays, because a later refusal says
    /// nothing about the first try.
    public private(set) var duplicateWarning: String?

    private var isCancelled = false
    /// The number of the last folder call. The answers of earlier ones are out of date.
    private var folderCall = 0

    private let actions: any NetworkTimelineActions

    public init(actions: any NetworkTimelineActions) {
        self.actions = actions
    }

    /// The project folders that the operator of the Node allows.
    public enum Folders: Equatable, Sendable {
        /// The Node may have to start the Runtime first, so this can take a minute.
        case loading
        /// Empty means: scratch only.
        case loaded([String])
        /// The reason, for the user. Only a scratch folder is possible.
        case failed(String)
    }

    public var allowedFolders: [String] {
        if case let .loaded(folders) = folders { folders } else { [] }
    }

    /// `false` while the folders load, because the project of a Timeline cannot change later.
    public var canCreate: Bool {
        !trimmedTitle.isEmpty && runtimeID != nil && !isCreating && folders != .loading
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    public func selectRuntime(_ id: UUID?) async {
        runtimeID = id
        folder = ""
        await loadFolders()
    }

    /// Asks the Node again after ``Folders/failed(_:)``.
    public func retryFolders() async { await loadFolders() }

    /// Chooses a scratch folder without waiting for the allowed folders.
    public func useScratchFolder() {
        folderCall += 1
        folder = ""
        folders = .loaded([])
    }

    private func loadFolders() async {
        folderCall += 1
        guard let runtimeID else {
            folders = .loaded([])
            return
        }
        let call = folderCall
        folders = .loading
        let answer: Folders
        do {
            answer = .loaded(try await actions.projectRoots(runtimeInstanceID: runtimeID))
        } catch let error as NetworkCallError where Self.cannotListFolders.contains(error.reasonCode) {
            answer = .loaded([])
        } catch {
            answer = .failed(error.localizedDescription)
        }
        if call == folderCall { folders = answer }
    }

    /// The answers of a Runtime or a Node without project folders. Every other failure can
    /// hide folders that the user would choose.
    private static let cannotListFolders: Set = ["capabilityUnavailable", "unknownTimelineOperation"]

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
