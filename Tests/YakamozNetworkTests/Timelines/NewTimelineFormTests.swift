import Foundation
import Testing
@testable import YakamozNetwork

@Suite("New Timeline form")
@MainActor
struct NewTimelineFormTests {
    @MainActor
    private final class Actions: NetworkTimelineActions {
        var folders: [String] = []
        var refusal: NetworkCallError?
        private(set) var created: [(title: String, runtime: UUID, path: String?)] = []
        let newID = UUID()
        var folderError: NetworkCallError?
        /// While `true`, each call waits. Set it to `false` to let the calls answer.
        var isHeld = false
        /// The number of one call that can answer although the others wait.
        var released: Int?
        private(set) var waiting = 0

        private func hold() async {
            waiting += 1
            let number = waiting
            while isHeld, released != number { await Task.yield() }
        }

        func projectRoots(runtimeInstanceID _: UUID) async throws -> [String] {
            let answer = folderError.map { Result<[String], any Error>.failure($0) } ?? .success(folders)
            await hold()
            return try answer.get()
        }
        func createTimeline(title: String, runtimeInstanceID: UUID, projectPath: String?) async throws -> UUID {
            await hold()
            if let refusal { throw refusal }
            created.append((title, runtimeInstanceID, projectPath))
            return newID
        }
        func renameTimeline(_: UUID, to _: String) async throws {}
    }

    private let actions = Actions()
    private let runtime = UUID()

    @Test func `needs a title and a Runtime`() async {
        let form = NewTimelineForm(actions: actions)
        form.title = "  "
        await form.selectRuntime(runtime)
        #expect(!form.canCreate)
        form.title = "Chat"
        #expect(form.canCreate)
        await form.selectRuntime(nil)
        #expect(!form.canCreate)
    }

    @Test func `an empty folder means scratch`() async {
        let form = NewTimelineForm(actions: actions)
        form.title = " Chat "
        await form.selectRuntime(runtime)
        #expect(await form.create() == actions.newID)
        #expect(actions.created.map(\.title) == ["Chat"])
        #expect(actions.created.map(\.path) == [nil])
    }

    @Test func `another Runtime clears the folder`() async {
        actions.folders = ["/work"]
        let form = NewTimelineForm(actions: actions)
        await form.selectRuntime(runtime)
        #expect(form.allowedFolders == ["/work"])
        form.folder = "/work/a"
        await form.selectRuntime(UUID())
        #expect(form.folder.isEmpty)
    }

    @Test func `a refusal keeps the form and shows the reason`() async {
        actions.refusal = NetworkCallError(reasonCode: "projectNotAllowed")
        let form = NewTimelineForm(actions: actions)
        form.title = "Chat"
        await form.selectRuntime(runtime)
        form.folder = "/etc"
        #expect(await form.create() == nil)
        #expect(form.errorMessage == "The operator of the Node does not allow this folder.")
        #expect(form.folder == "/etc")
        #expect(form.canCreate)
    }

    @Test(arguments: ["callTimedOut", "transportFailure", "invalidResponse", "providerMismatch"])
    func `an unknown outcome warns about a second Timeline`(reasonCode: String) async throws {
        actions.refusal = NetworkCallError(reasonCode: reasonCode)
        let form = NewTimelineForm(actions: actions)
        form.title = "Chat"
        await form.selectRuntime(runtime)
        #expect(await form.create() == nil)
        let warning = try #require(form.duplicateWarning)
        #expect(warning.contains("“Chat” may exist"))
        #expect(warning.contains("sidebar"))

        // A later refusal says nothing about the first try.
        actions.refusal = NetworkCallError(reasonCode: "projectNotAllowed")
        form.title = "Other"
        #expect(await form.create() == nil)
        #expect(form.duplicateWarning == warning)
    }

    @Test(arguments: ["projectNotAllowed", "notConnected", "callNotSent"])
    func `a Create that did not run gives no warning`(reasonCode: String) async {
        actions.refusal = NetworkCallError(reasonCode: reasonCode)
        let form = NewTimelineForm(actions: actions)
        form.title = "Chat"
        await form.selectRuntime(runtime)
        #expect(await form.create() == nil)
        #expect(form.errorMessage != nil)
        #expect(form.duplicateWarning == nil)
    }

    // MARK: - Issue #68, gap-3

    @Test func `no Create while the folders load`() async throws {
        actions.folders = ["/work"]
        actions.isHeld = true
        let form = NewTimelineForm(actions: actions)
        form.title = "Chat"
        let select = Task { await form.selectRuntime(runtime) }
        try await eventually("the folder call") { actions.waiting == 1 }
        #expect(form.folders == .loading)
        #expect(!form.canCreate)

        actions.isHeld = false
        await select.value
        #expect(form.folders == .loaded(["/work"]))
        #expect(form.canCreate)
    }

    @Test func `scratch does not wait for the folders`() async throws {
        actions.folders = ["/work"]
        actions.isHeld = true
        let form = NewTimelineForm(actions: actions)
        form.title = "Chat"
        let select = Task { await form.selectRuntime(runtime) }
        try await eventually("the folder call") { actions.waiting == 1 }
        #expect(!form.canCreate)
        form.useScratchFolder()
        #expect(form.canCreate)

        // The late answer does not reopen the choice.
        actions.isHeld = false
        await select.value
        #expect(form.folders == .loaded([]))
        #expect(await form.create() == actions.newID)
        #expect(actions.created.map(\.path) == [nil])
    }

    @Test(arguments: ["callTimedOut", "transportFailure", "notConnected", "runtimeInstanceUnavailable", "notRunning", "internalError"])
    func `a failed folder call shows the reason and can run again`(reasonCode: String) async {
        let error = NetworkCallError(reasonCode: reasonCode)
        actions.folderError = error
        let form = NewTimelineForm(actions: actions)
        form.title = "Chat"
        await form.selectRuntime(runtime)
        #expect(form.folders == .failed(error.localizedDescription))
        // The user sees the failure, so a scratch folder is a choice now.
        #expect(form.canCreate)

        actions.folderError = nil
        actions.folders = ["/work"]
        await form.retryFolders()
        #expect(form.folders == .loaded(["/work"]))
    }

    @Test(arguments: ["capabilityUnavailable", "unknownTimelineOperation"])
    func `a Runtime that cannot list folders offers scratch`(reasonCode: String) async {
        actions.folderError = NetworkCallError(reasonCode: reasonCode)
        let form = NewTimelineForm(actions: actions)
        await form.selectRuntime(runtime)
        #expect(form.folders == .loaded([]))
    }

    @Test func `an old folder answer does not replace a newer one`() async throws {
        actions.folderError = NetworkCallError(reasonCode: "callTimedOut")
        actions.isHeld = true
        let form = NewTimelineForm(actions: actions)
        let old = Task { await form.selectRuntime(runtime) }
        try await eventually("the first call") { actions.waiting == 1 }
        actions.folderError = nil
        actions.folders = ["/work"]
        let new = Task { await form.selectRuntime(runtime) }
        try await eventually("the second call") { actions.waiting == 2 }
        actions.released = 2
        await new.value
        #expect(form.folders == .loaded(["/work"]))
        actions.isHeld = false
        await old.value
        #expect(form.folders == .loaded(["/work"]))
    }

    // MARK: - Issue #68, app-cancel-create-still-opens

    @Test func `a Timeline that is created after Cancel is not returned`() async throws {
        let form = NewTimelineForm(actions: actions)
        form.title = "Chat"
        await form.selectRuntime(runtime)
        actions.isHeld = true
        let create = Task { await form.create() }
        try await eventually("the create call") { form.isCreating && actions.waiting == 2 }
        form.cancel()
        actions.isHeld = false
        #expect(await create.value == nil)
        // The Node made it all the same.
        #expect(actions.created.map(\.title) == ["Chat"])
    }
}
