import SwiftUI
import YakamozNetwork

/// App-wide UI intents raised by the macOS menu bar / keyboard shortcuts.
///
/// SwiftUI `.commands` live in the `Scene` and cannot reach into a specific view's
/// `@State`, so they publish coarse intents here instead. Views observe the matching
/// signal (a monotonically bumped token, so repeated presses re-fire) and act on it.
@MainActor
@Observable
final class UICoordinator {
    /// Bumped by Command-N. `NetworkSidebarSection` observes it to open the sheet for a new Timeline.
    private(set) var newTimelineToken = 0
    /// Bumped by Command-I. `NetworkChatView` observes it to toggle the inspector.
    private(set) var toggleInspectorToken = 0

    func requestNewTimeline() {
        newTimelineToken += 1
    }

    func requestToggleInspector() {
        toggleInspectorToken += 1
    }

    /// `nonisolated` so the environment-key default (read by SwiftUI off the main actor in
    /// theory) can construct one without a main-actor hop. The stored token properties are
    /// trivially `Sendable`, so a freshly-built instance is safe to hand to the main actor.
    nonisolated init() {}
}

private struct UICoordinatorKey: EnvironmentKey {
    /// Shared fallback used only when a view renders outside the app's injected coordinator
    /// (e.g. a snapshot scene). The real one is injected by `YakamozApp`.
    static let defaultValue = UICoordinator()
}

extension EnvironmentValues {
    var uiCoordinator: UICoordinator {
        get { self[UICoordinatorKey.self] }
        set { self[UICoordinatorKey.self] = newValue }
    }
}

/// Menu-bar commands wired to `UICoordinator`. Added to the `WindowGroup` via `.commands`.
struct YakamozCommands: Commands {
    let coordinator: UICoordinator
    let session: NetworkClientSession

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Timeline") { coordinator.requestNewTimeline() }
                .keyboardShortcut("n", modifiers: .command)
                // The same condition as for the plus button in the sidebar.
                .disabled(!session.state.isOnline || session.catalog.sortedRuntimes.isEmpty)
        }

        CommandMenu("Inspector") {
            Button("Toggle Inspector") { coordinator.requestToggleInspector() }
                .keyboardShortcut("i", modifiers: .command)
        }
    }
}
