import SwiftData
import SwiftUI
import YakamozCore
import YakamozNetwork

/// Typed environment key for the composed `YakamozRuntime` (PositronicKit facade,
/// SwiftData-backed stores, turn inspector). `nil` when construction failed; views
/// that require it should fall back to an error/unavailable state rather than force-unwrap.
private struct YakamozRuntimeKey: EnvironmentKey {
    static let defaultValue: YakamozRuntime? = nil
}

/// Typed environment key for the observable provider settings (Task 5), shared by the
/// settings scene and any view that needs to read provider configuration.
private struct ProviderSettingsKey: EnvironmentKey {
    static let defaultValue: ProviderSettings? = nil
}

/// Typed environment key for the secret store (UserDefaults-backed in production — see
/// YAK-14), used by `SettingsView` to persist the API key on explicit Apply only.
private struct SecretStoringKey: EnvironmentKey {
    static let defaultValue: (any SecretStoring)? = nil
}

/// Typed environment key for the terminal command approver (YAK-T5). The same instance is
/// injected into `YakamozRuntime` (so `terminal_run` tools route approvals through it) and
/// exposed here so `ChatView` can render the approval banner from its pending list.
private struct TerminalApproverKey: EnvironmentKey {
    static let defaultValue: MainActorApprover? = nil
}

/// Typed environment key for the permissioned-tool approver (YAK-31). The same instance is injected
/// into `YakamozRuntime` (so `ToolRouter` routes any permissioned tool's approvals through it) and
/// exposed here so `ChatView` can render the approval banner from its pending list. YAK-47
/// auto-approves the read-only filesystem tools at the registration seam, so the banner is dormant
/// for the current tool set; this remains the seam for future write tools.
private struct ToolApproverKey: EnvironmentKey {
    static let defaultValue: MainActorToolApprover? = nil
}

/// Typed environment key for the shared provider status boundary (YAK-22).
/// Both `SettingsView` and `ProviderControlMenu` read from the same instance so model-list
/// and health state are not duplicated across surfaces.
private struct ProviderStatusKey: EnvironmentKey {
    static let defaultValue: ProviderStatusViewModel? = nil
}

/// Typed environment key for the observable Gnostic network settings (issue #7).
private struct NetworkSettingsKey: EnvironmentKey {
    static let defaultValue: NetworkSettings? = nil
}

/// Typed environment key for the Gnostic client session (issue #8). Injected so the
/// sidebar and settings pane share one connection lifecycle.
private struct NetworkSessionKey: EnvironmentKey {
    static let defaultValue: NetworkClientSession? = nil
}

/// Typed environment key for the opened network Timelines.
private struct NetworkTimelineStoreKey: EnvironmentKey {
    static let defaultValue: NetworkTimelineStore? = nil
}

/// Typed environment key for the diagnostics and the raw events of the network.
private struct NetworkInspectionKey: EnvironmentKey {
    static let defaultValue: (any NetworkInspectionTransport)? = nil
}

/// Typed environment key for creating and renaming network Timelines.
private struct NetworkTimelineActionsKey: EnvironmentKey {
    static let defaultValue: (any NetworkTimelineActions)? = nil
}

/// Typed environment key for the network workspace attach/detach state (issue #12).
private struct NetworkWorkspaceControllerKey: EnvironmentKey {
    static let defaultValue: NetworkWorkspaceController? = nil
}

extension EnvironmentValues {
    var yakamozRuntime: YakamozRuntime? {
        get { self[YakamozRuntimeKey.self] }
        set { self[YakamozRuntimeKey.self] = newValue }
    }

    var providerSettings: ProviderSettings? {
        get { self[ProviderSettingsKey.self] }
        set { self[ProviderSettingsKey.self] = newValue }
    }

    var secretStore: (any SecretStoring)? {
        get { self[SecretStoringKey.self] }
        set { self[SecretStoringKey.self] = newValue }
    }

    var terminalApprover: MainActorApprover? {
        get { self[TerminalApproverKey.self] }
        set { self[TerminalApproverKey.self] = newValue }
    }

    var toolApprover: MainActorToolApprover? {
        get { self[ToolApproverKey.self] }
        set { self[ToolApproverKey.self] = newValue }
    }

    var providerStatus: ProviderStatusViewModel? {
        get { self[ProviderStatusKey.self] }
        set { self[ProviderStatusKey.self] = newValue }
    }

    var networkSettings: NetworkSettings? {
        get { self[NetworkSettingsKey.self] }
        set { self[NetworkSettingsKey.self] = newValue }
    }

    var networkSession: NetworkClientSession? {
        get { self[NetworkSessionKey.self] }
        set { self[NetworkSessionKey.self] = newValue }
    }

    var networkTimelineStore: NetworkTimelineStore? {
        get { self[NetworkTimelineStoreKey.self] }
        set { self[NetworkTimelineStoreKey.self] = newValue }
    }

    var networkTimelineActions: (any NetworkTimelineActions)? {
        get { self[NetworkTimelineActionsKey.self] }
        set { self[NetworkTimelineActionsKey.self] = newValue }
    }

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
    private let modelContainer: ModelContainer?
    private let runtime: YakamozRuntime?
    private let settings: ProviderSettings
    private let secrets: any SecretStoring
    private let terminalApprover: MainActorApprover
    private let toolApprover: MainActorToolApprover
    private let providerStatus: ProviderStatusViewModel?
    private let networkSettings: NetworkSettings
    private let networkSession: NetworkClientSession
    private let networkTimelineStore: NetworkTimelineStore
    private let networkTimelineActions: any NetworkTimelineActions
    private let networkInspection: any NetworkInspectionTransport
    private let networkWorkspaceController: NetworkWorkspaceController
    private let setupError: String?

    @State private var coordinator = UICoordinator()

    init() {
        YakamozLogging.bootstrap()

        // `make run` sets a profile, so that it does not use the user's own settings. macOS keeps
        // preferences outside the home folder that `CFFIXED_USER_HOME` names.
        let profile = ProcessInfo.processInfo.environment["YAKAMOZ_PROFILE"].map { "me.atkn.Yakamoz.\($0)" }
        let defaults = profile.flatMap { UserDefaults(suiteName: $0) } ?? .standard

        let settings = ProviderSettings(defaults: defaults)
        let secrets = UserDefaultsSecretStore(
            suiteName: profile.map { $0 + ".secrets" } ?? UserDefaultsSecretStore.defaultSuiteName
        )
        self.settings = settings
        self.secrets = secrets

        // Gnostic client mode (ADR 0002, issues #7/#8). Settings and the client session are
        // owned here and injected into the environment; the transport is the only object that
        // touches a Gnostic module. The session stays disconnected unless the pane's toggle is on.
        let networkSettings = NetworkSettings(defaults: defaults)
        self.networkSettings = networkSettings
        let initialNetworkConfiguration = (try? networkSettings.brokerConfiguration(secrets: secrets))
            ?? NetworkBrokerConfiguration(
                host: NetworkSettingsDefaults.host,
                port: NetworkSettingsDefaults.port,
                namespace: NetworkSettingsDefaults.namespace,
                identity: NetworkSettingsDefaults.identity,
                isEnabled: false
            )
        let networkTransport = LiveGnosticClientTransport()
        let networkSession = NetworkClientSession(
            configuration: initialNetworkConfiguration,
            transport: networkTransport
        )
        self.networkSession = networkSession
        // Owned here so the same instance backs both the runtime's terminal tools (approval
        // gate) and ChatView's approval banner (pending list).
        let approver = MainActorApprover()
        terminalApprover = approver
        // Owned here so the same instance backs both the runtime's permissioned-tool gate and
        // ChatView's approval banner (pending list). YAK-31.
        let toolApprover = MainActorToolApprover()
        self.toolApprover = toolApprover
        networkTimelineStore = NetworkTimelineStore(transport: networkTransport)
        networkTimelineActions = networkTransport
        networkInspection = networkTransport
        networkWorkspaceController = NetworkWorkspaceController(transport: networkTransport)

        var resolvedStoreDescription = "(store URL not yet resolved)"
        var builtRuntime: YakamozRuntime?
        do {
            let storeURL = try Self.resolveStoreURL()
            resolvedStoreDescription = storeURL.path
            Self.migrateLegacyDefaultStoreIfNeeded(to: storeURL)
            Self.migrateLegacyBundleIdStoreIfNeeded(to: storeURL)
            let schema = Schema(YakamozSchema.models)
            let configuration = ModelConfiguration(schema: schema, url: storeURL)
            let container = try ModelContainer(for: schema, migrationPlan: YakamozMigrationPlan.self, configurations: configuration)
            WorkspaceAttachmentSupport.pruneOrphanWorkspaces(modelContext: container.mainContext)
            let rt = try YakamozRuntime(
                modelContainer: container,
                settings: settings,
                secrets: secrets,
                terminalApprover: approver,
                toolApprovalPolicy: toolApprover
            )
            modelContainer = container
            builtRuntime = rt
            setupError = nil
        } catch {
            modelContainer = nil
            Log.appError("runtime init failed", metadata: ["storePath": "\(resolvedStoreDescription)"])
            setupError = "\(Log.userFriendlyErrorMessage(for: error)) (store path: \(resolvedStoreDescription))"
        }
        runtime = builtRuntime
        providerStatus = builtRuntime.map { ProviderStatusViewModel(settings: settings, secrets: secrets, runtime: $0) }

        // Begin observing transport events and connect if the pane is enabled.
        Task { await networkSession.start() }
    }

    /// Bundle identifier used as the per-app subdirectory under Application Support, and as
    /// the basis for the secret store's `UserDefaults` suite name (YAK-14). Hard-coded rather
    /// than read from `Bundle.main.bundleIdentifier` so both locations stay stable even if the
    /// bundle id is ever changed in `project.yml` (a change there must be a deliberate,
    /// migration-aware decision — YAK-7, YAK-13).
    private static let storeBundleIdentifier = "me.atkn.Yakamoz"

    /// The previous bundle identifier, before the YAK-13 rename. Used only by
    /// `migrateLegacyBundleIdStoreIfNeeded` to relocate a pre-rename store/suite once.
    private static let legacyBundleIdentifier = "com.atakandulker.Yakamoz"

    /// Resolves the explicit SwiftData store location:
    /// `~/Library/Application Support/me.atkn.Yakamoz/Yakamoz.store`.
    /// Creates the containing directory if it does not yet exist.
    private static func resolveStoreURL() throws -> URL {
        let fileManager = FileManager.default
        let appSupport = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let storeDirectory = appSupport.appendingPathComponent(storeBundleIdentifier, isDirectory: true)
        try fileManager.createDirectory(at: storeDirectory, withIntermediateDirectories: true)
        return storeDirectory.appendingPathComponent("Yakamoz.store", isDirectory: false)
    }

    /// One-time relocation of a store left at SwiftData's *implicit* default location
    /// (`~/Library/Application Support/default.store`, the path used before YAK-7 made
    /// the location explicit) to the new explicit `destination`.
    ///
    /// Only runs when a legacy store exists *and* nothing is present at the new path,
    /// so it never clobbers data and becomes a no-op on every subsequent launch (and
    /// on fresh installs, where there is nothing to move). SwiftData keeps the store as
    /// three files — `default.store` plus `-shm`/`-wal` sidecars — so all three are
    /// moved together. Best-effort: any failure is swallowed and the container simply
    /// opens fresh at `destination`, matching the pre-YAK-7 fresh-start behavior.
    private static func migrateLegacyDefaultStoreIfNeeded(to destination: URL) {
        let fileManager = FileManager.default
        guard let appSupport = try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        ) else { return }

        let legacyStore = appSupport.appendingPathComponent("default.store", isDirectory: false)
        // Don't move anything if the legacy store is absent or the new store already exists.
        guard fileManager.fileExists(atPath: legacyStore.path),
              !fileManager.fileExists(atPath: destination.path) else { return }

        for suffix in ["", "-shm", "-wal"] {
            let source = appSupport.appendingPathComponent("default.store\(suffix)", isDirectory: false)
            let target = URL(fileURLWithPath: destination.path + suffix)
            guard fileManager.fileExists(atPath: source.path) else { continue }
            try? fileManager.moveItem(at: source, to: target)
        }
    }

    /// One-time relocation of a store left under the *old* bundle identifier's directory
    /// (`~/Library/Application Support/com.atakandulker.Yakamoz/`, used before the YAK-13
    /// rename to `me.atkn.Yakamoz`) to the new explicit `destination`.
    ///
    /// Same shape as `migrateLegacyDefaultStoreIfNeeded`: only runs when a legacy store exists
    /// *and* nothing is present at the new path, so it never clobbers data and is a no-op on
    /// every subsequent launch and on fresh installs. Moves the `Yakamoz.store` file plus its
    /// `-shm`/`-wal` sidecars. Best-effort: any failure is swallowed and the container simply
    /// opens fresh at `destination`.
    private static func migrateLegacyBundleIdStoreIfNeeded(to destination: URL) {
        let fileManager = FileManager.default
        guard let appSupport = try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        ) else { return }

        let legacyDirectory = appSupport.appendingPathComponent(legacyBundleIdentifier, isDirectory: true)
        let legacyStore = legacyDirectory.appendingPathComponent("Yakamoz.store", isDirectory: false)
        // Don't move anything if the legacy store is absent or the new store already exists.
        guard fileManager.fileExists(atPath: legacyStore.path),
              !fileManager.fileExists(atPath: destination.path) else { return }

        for suffix in ["", "-shm", "-wal"] {
            let source = legacyDirectory.appendingPathComponent("Yakamoz.store\(suffix)", isDirectory: false)
            let target = URL(fileURLWithPath: destination.path + suffix)
            guard fileManager.fileExists(atPath: source.path) else { continue }
            try? fileManager.moveItem(at: source, to: target)
        }
    }

    /// Injects the shared model container and app services into a scene's root view.
    private func appEnvironment(
        _ content: some View,
        modelContainer: ModelContainer,
        runtime: YakamozRuntime
    ) -> some View {
        content
            .modelContainer(modelContainer)
            .environment(\.yakamozRuntime, runtime)
            .environment(\.providerSettings, settings)
            .environment(\.secretStore, secrets)
            .environment(\.terminalApprover, terminalApprover)
            .environment(\.toolApprover, toolApprover)
            .environment(\.uiCoordinator, coordinator)
            .environment(\.providerStatus, providerStatus)
            .environment(\.networkSettings, networkSettings)
            .environment(\.networkSession, networkSession)
            .environment(\.networkTimelineStore, networkTimelineStore)
            .environment(\.networkTimelineActions, networkTimelineActions)
            .environment(\.networkInspection, networkInspection)
            .environment(\.networkWorkspaceController, networkWorkspaceController)
    }

    var body: some Scene {
        WindowGroup {
            if let modelContainer, let runtime {
                appEnvironment(ContentView(), modelContainer: modelContainer, runtime: runtime)
                    .frame(minWidth: 900, minHeight: 620)
                    .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                        // Best-effort teardown of any live terminal shells on quit. This detached
                        // task is not awaited during app termination; we rely on macOS closing the
                        // PTY master and reaping any remaining child shells on process exit if the
                        // explicit cleanup does not finish in time. Sessions are not persisted.
                        Task { await runtime.terminalRegistry.terminateAll() }
                    }
            } else {
                ContentUnavailableView(
                    "Yakamoz Failed to Start",
                    systemImage: "exclamationmark.triangle",
                    description: Text(setupError ?? "An unknown error occurred while initializing the app.")
                )
                .frame(minWidth: 900, minHeight: 620)
            }
        }
        .commands {
            YakamozCommands(coordinator: coordinator)
        }
        .defaultSize(width: 1200, height: 820)

        // The operator window (Profile + Vault), opened from the conversation toolbar's
        // operator menu or the sidebar (docs/design/interaction-paradigm.md §3.5).
        WindowGroup("Operator", id: OperatorWindow.id, for: UUID.self) { $agentId in
            if let modelContainer, let runtime {
                appEnvironment(OperatorWindow(agentId: agentId), modelContainer: modelContainer, runtime: runtime)
            }
        }
        .defaultSize(width: 720, height: 560)

        Settings {
            if let providerStatus {
                SettingsView(
                    providerStatus: providerStatus,
                    settings: settings,
                    networkSettings: networkSettings,
                    networkSession: networkSession,
                    secrets: secrets
                )
            } else {
                ContentUnavailableView(
                    "Settings Unavailable",
                    systemImage: "exclamationmark.triangle",
                    description: Text(setupError ?? "The app runtime failed to initialize.")
                )
            }
        }
    }
}
