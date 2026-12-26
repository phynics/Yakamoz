import SwiftUI
import YakamozNetwork

/// Typed environment key for the diagnostics and the raw events of the network.
private struct NetworkInspectionKey: EnvironmentKey {
    static let defaultValue: (any NetworkInspectionTransport)? = nil
}

/// Typed environment key for the network workspace attach/detach state (issue #12).
private struct NetworkWorkspaceControllerKey: EnvironmentKey {
    static let defaultValue: NetworkWorkspaceController? = nil
}

extension EnvironmentValues {
    var networkInspection: (any NetworkInspectionTransport)? {
        get { self[NetworkInspectionKey.self] }
        set { self[NetworkInspectionKey.self] = newValue }
    }

    var networkWorkspaceController: NetworkWorkspaceController? {
        get { self[NetworkWorkspaceControllerKey.self] }
        set { self[NetworkWorkspaceControllerKey.self] = newValue }
    }
}

@main
enum YakamozMain {
    /// Not `async`: inside an asynchronous `main`, `App.main()` blocks the main actor.
    @MainActor static func main() {
        #if DEBUG
            if let folder = SnapshotMode.folder { SnapshotMode.start(folder) }
        #endif
        YakamozApp.main()
    }
}

struct YakamozApp: App {
    @AppStorage private var groupedByNode: Bool
    private let settings: NetworkSettings
    private let secrets: any SecretStoring
    /// The only object that touches a Gnostic module.
    private let transport: LiveGnosticClientTransport
    private let session: NetworkClientSession
    private let timelines: NetworkTimelineStore
    private let workspaceController: NetworkWorkspaceController
    private let notifications: ApprovalNotifications

    init() {
        YakamozLogging.bootstrap()

        // `make run` sets a profile, so that it does not use the user's own settings. macOS keeps
        // preferences outside the home folder that `CFFIXED_USER_HOME` names.
        let profile = ProcessInfo.processInfo.environment["YAKAMOZ_PROFILE"].map { "me.atkn.Yakamoz.\($0)" }
        let defaults = profile.flatMap { UserDefaults(suiteName: $0) } ?? .standard
        _groupedByNode = AppStorage(wrappedValue: false, "sidebar.groupByNode", store: defaults)
        settings = NetworkSettings(defaults: defaults)
        secrets = UserDefaultsSecretStore(
            suiteName: profile.map { $0 + ".secrets" } ?? UserDefaultsSecretStore.defaultSuiteName
        )

        // Invalid settings give a session that is off. The settings pane shows what is wrong.
        let configuration = settings.configuration(secrets: secrets)
        transport = LiveGnosticClientTransport()
        timelines = NetworkTimelineStore(transport: transport)
        workspaceController = NetworkWorkspaceController(transport: transport)
        session = NetworkClientSession(
            configuration: configuration, transport: transport,
            turnDiscovery: NetworkTurnDiscovery(transport: transport, timelines: timelines),
            onNetworkChange: { [timelines, workspaceController] in
                timelines.reset()
                workspaceController.reset()
            },
            onTimelineConflict: timelines.close
        )
        notifications = ApprovalNotifications(defaults: defaults, profile: profile, session: session, timelines: timelines)

        // Begin observing transport events and connect if the pane is enabled.
        Task { [session] in await session.start() }
    }

    var body: some Scene {
        WindowGroup(id: "main", for: TimelineWindow.self) { request in
            NetworkRootView(session: session, timelines: timelines, actions: transport,
                            groupedByNode: groupedByNode, initialTimeline: request.wrappedValue?.key)
                .frame(minWidth: 900, minHeight: 620)
                .environment(\.approvalNotifications, notifications)
                .environment(\.networkInspection, transport)
                .environment(\.networkWorkspaceController, workspaceController)
        }
        .commands { YakamozCommands(session: session, timelines: timelines, groupedByNode: $groupedByNode) }
        .defaultSize(width: 1200, height: 820)

        Settings {
            NetworkSettingsView(settings: settings, session: session, secrets: secrets)
                .environment(\.approvalNotifications, notifications)
                .frame(minWidth: 480, minHeight: 540)
        }
    }
}
