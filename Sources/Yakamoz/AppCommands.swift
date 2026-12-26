import SwiftUI
import YakamozNetwork

/// Each request opens a fresh window, even for a Timeline already on screen.
/// Only the request identity participates in macOS window restoration.
struct TimelineWindow: Hashable, Codable {
    var id = UUID()
    var key: NetworkObjectKey?

    private enum CodingKeys: CodingKey { case id }
}

/// The key window supplies the dialog presenter and navigation action. An
/// Attention page can keep a transcript mounted without exposing its commands.
struct WindowCommands: FocusedValueKey {
    typealias Value = Self
    let dialogs: NetworkTimelineDialogs
    let selectedTimeline: NetworkObjectKey?
    let showNetwork: @MainActor () -> Void
    let reports: NetworkNodeReports
    let showAttention: @MainActor () -> Void
    let filterTimelines: @MainActor () -> Void
}

struct TimelineCommands: FocusedValueKey {
    typealias Value = Self
    let key: NetworkObjectKey
    let toggleInspector: @MainActor () -> Void
    let focusComposer: (@MainActor () -> Void)?
    let stop: (@MainActor () -> Void)?
    let workspaceMenu: NetworkWorkspaceMenu?
}

extension FocusedValues {
    var windowCommands: WindowCommands? {
        get { self[WindowCommands.self] }
        set { self[WindowCommands.self] = newValue }
    }

    var timelineCommands: TimelineCommands? {
        get { self[TimelineCommands.self] }
        set { self[TimelineCommands.self] = newValue }
    }
}

struct YakamozCommands: Commands {
    let session: NetworkClientSession
    let timelines: NetworkTimelineStore
    @Binding var groupedByNode: Bool

    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.windowCommands) private var window
    @FocusedValue(\.timelineCommands) private var chat

    private var active: TimelineCommands? {
        guard let chat, window?.selectedTimeline == chat.key else { return nil }
        return chat
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Timeline…") { window?.dialogs.isCreating = true }
                .keyboardShortcut("n")
                .disabled(window == nil || !session.canCreateTimeline)
            Button("New Window") { openWindow(value: TimelineWindow(key: nil)) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }

        CommandGroup(after: .sidebar) {
            Button("Network") { window?.showNetwork() }
                .keyboardShortcut("0")
                .disabled(window == nil)
            Button("Attention") { window?.showAttention() }
                .keyboardShortcut("1")
                .disabled(window == nil)
            Button("Toggle Inspector") { active?.toggleInspector() }
                .keyboardShortcut("i")
                .disabled(active == nil)
            Divider()
            Toggle("Group by Node", isOn: $groupedByNode)
            Button("Filter Timelines") { window?.filterTimelines() }
                .keyboardShortcut("f")
                .disabled(window == nil || !session.state.isOnline)
        }

        CommandMenu("Timeline") {
            Button("Focus Composer") { active?.focusComposer?() }
                .keyboardShortcut("l")
                .disabled(active?.focusComposer == nil)
            Button("Stop Turn") { active?.stop?() }
                .keyboardShortcut(".")
                .disabled(active?.stop == nil)
            Divider()
            Button("Rename…") {
                if let key = active?.key, let timeline = session.catalog.timelines[key] {
                    window?.dialogs.rename(timeline)
                }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(active.map { !session.canEditTimeline($0.key) } ?? true)
            Button("Close Timeline") {
                guard let key = active?.key else { return }
                session.closeSession(key)
                timelines.close(key.objectID)
            }
            .disabled(active.map { session.openSessions[$0.key] == nil } ?? true)
            Divider()
            Menu("Workspaces") {
                if let menu = active?.workspaceMenu { menu.items }
            }
            .disabled(active?.workspaceMenu?.isDisabled ?? true)
        }

        CommandMenu("Network") {
            Button("Refresh") {
                window?.reports.revision += 1
                Task { await session.forceRefresh() }
            }
                .keyboardShortcut("r")
                .disabled(!session.state.isOnline)
            Button("Reconnect") { Task { await session.reconnect() } }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(!session.canReconnect)
        }
    }
}
