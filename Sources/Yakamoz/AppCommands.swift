import SwiftUI
import YakamozNetwork

/// Each request opens a fresh window, even for a Timeline already on screen.
/// The Scene saves the current destinations. Never restore a stale launch request.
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
    let showQuickOpen: @MainActor () -> Void
    let back: (@MainActor () -> Void)?
    let forward: (@MainActor () -> Void)?
    let toggleSecond: (@MainActor () -> Void)?
    let inspect: @MainActor (InspectorTab?) -> Void
    let showNetwork: @MainActor () -> Void
    let reports: NetworkNodeReports
    let showAttention: @MainActor () -> Void
    let filterTimelines: @MainActor () -> Void
}

struct TimelineCommands: FocusedValueKey {
    typealias Value = Self
    let key: NetworkObjectKey
    let showLatest: (@MainActor () -> Void)?
    let focusComposer: (@MainActor () -> Void)?
    let stop: (@MainActor () -> Void)?
    let workspaceMenu: NetworkWorkspaceMenu?
}

private struct BesideCommands: FocusedValueKey {
    typealias Value = TimelineCommands
}

extension FocusedValues {
    var besideCommands: TimelineCommands? {
        get { self[BesideCommands.self] }
        set { self[BesideCommands.self] = newValue }
    }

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

    @FocusedValue(\.besideCommands) private var beside

    private var active: TimelineCommands? {
        if let beside, window?.selectedTimeline == beside.key { return beside }
        guard let chat, window?.selectedTimeline == chat.key else { return nil }
        return chat
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Timeline…") { window?.dialogs.create() }
                .keyboardShortcut("n")
                .disabled(window == nil || !session.canCreateTimeline)
            Button("New Window") { openWindow(value: TimelineWindow(key: nil)) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }

        CommandGroup(after: .sidebar) {
            Button("Back") { window?.back?() }
                .keyboardShortcut("[")
                .disabled(window?.back == nil)
            Button("Forward") { window?.forward?() }
                .keyboardShortcut("]")
                .disabled(window?.forward == nil)
            Divider()
            Button("Network") { window?.showNetwork() }
                .keyboardShortcut("0")
                .disabled(window == nil)
            Button("Attention") { window?.showAttention() }
                .keyboardShortcut("1")
                .disabled(window == nil)
            Button("Toggle Inspector") { window?.inspect(nil) }
                .keyboardShortcut("i")
                .disabled(window == nil)
            Button("Show Status") { window?.inspect(.status) }
                .keyboardShortcut("1", modifiers: [.command, .option])
                .disabled(window?.selectedTimeline == nil)
            Button("Show Events") { window?.inspect(.events) }
                .keyboardShortcut("2", modifiers: [.command, .option])
                .disabled(window == nil)
            Divider()
            Button("Second Pane") { window?.toggleSecond?() }
                .keyboardShortcut("2", modifiers: [.control, .command])
                .disabled(window?.toggleSecond == nil)
            Toggle("Group by Node", isOn: $groupedByNode)
            Button("Quick Open…") { window?.showQuickOpen() }
                .keyboardShortcut("k")
                .disabled(window == nil)
            Button("Filter Network") { window?.filterTimelines() }
                .keyboardShortcut("f")
                .disabled(window == nil || !session.state.isOnline)
        }

        CommandMenu("Timeline") {
            Button("Show Latest") { active?.showLatest?() }
                .disabled(active?.showLatest == nil)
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
