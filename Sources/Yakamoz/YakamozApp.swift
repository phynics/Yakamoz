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

/// A window can close while a Turn is running. Only application termination
/// ends supervision. No process identifiers survive the app.
@MainActor
private final class ServiceLifecycle: NSObject, NSApplicationDelegate {
    weak var service: MacService?

    #if DEBUG
    // Rehearse the real sidebar material without changing the Mac's appearance.
    func applicationDidFinishLaunching(_ notification: Notification) {
        let environment = ProcessInfo.processInfo.environment
        guard environment["YAKAMOZ_PROFILE"] != nil else { return }
        switch environment["YAKAMOZ_APPEARANCE"] {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
    }
    #endif

    func applicationWillTerminate(_ notification: Notification) {
        service?.shutdown()
    }
}

struct YakamozApp: App {
    @NSApplicationDelegateAdaptor(ServiceLifecycle.self) private var lifecycle
    private let service: MacService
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

        service = MacService(defaults: defaults, session: session)
        lifecycle.service = service

        // Give discovery a chance to identify an existing Node before restoring the opt-in.
        Task { [session, service] in
            await session.start()
            service.startIfEnabled()
        }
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
            TabView {
                Tab("Network", systemImage: "network") {
                    NetworkSettingsView(settings: settings, session: session, secrets: secrets)
                        .environment(\.approvalNotifications, notifications)
                }
                Tab("This Mac", systemImage: "desktopcomputer") {
                    MacServiceSettingsView(
                        files: Bindable(service).files,
                        enabled: Binding(get: { service.isEnabled }, set: service.setEnabled),
                        status: service.status, retry: service.retry
                    )
                }
            }
            .frame(minWidth: 520, minHeight: 560)
        }
    }
}
