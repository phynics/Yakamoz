#if DEBUG
import SwiftUI
import YakamozNetwork

/// One picture of the user interface with fixed data.
@MainActor
struct SnapshotScene {
    let name: String
    var size = CGSize(width: 720, height: 620)
    let view: @MainActor () async -> AnyView

    static let all: [SnapshotScene] = [
        SnapshotScene(name: "settings-mqtt", size: CGSize(width: 520, height: 740)) { await settings(.mqtt) },
        SnapshotScene(name: "settings-zenoh", size: CGSize(width: 520, height: 580)) { await settings(.zenoh) },
        SnapshotScene(name: "settings-off", size: CGSize(width: 520, height: 580)) { await settings(.preferred, enabled: false) },
        SnapshotScene(name: "this-mac-off", size: CGSize(width: 520, height: 560)) { macSettings(.off) },
        SnapshotScene(name: "this-mac-ready", size: CGSize(width: 520, height: 560)) { macSettings(.ready) },
        SnapshotScene(name: "this-mac-in-use", size: CGSize(width: 520, height: 560)) { macSettings(.failed(.inUse)) },
        SnapshotScene(name: "this-mac-exit", size: CGSize(width: 520, height: 560)) { macSettings(.failed(.exited(1))) },
        SnapshotScene(name: "welcome-zenoh") {
            AnyView(NetworkWelcomeView(session: offline))
        },
        SnapshotScene(name: "welcome-online-empty") {
            let transport = FixtureNetworkTransport(objects: [objects[0]], page: .init(entries: []))
            return AnyView(NetworkWelcomeView(session: await Self.session(transport)))
        },
        SnapshotScene(name: "attention") { await attention() },
        SnapshotScene(name: "attention-narrow", size: CGSize(width: 400, height: 680)) { await attention(narrow: true) },
        SnapshotScene(name: "attention-incomplete") {
            AnyView(NetworkAttentionView(page: .init(), coverage: .incomplete) { _ in })
        },
        SnapshotScene(name: "attention-checking") {
            AnyView(NetworkAttentionView(page: .init(), coverage: .checking) { _ in })
        },
        SnapshotScene(name: "attention-empty") { AnyView(NetworkAttentionView(page: .init()) { _ in }) },
        SnapshotScene(name: "sidebar-activity", size: CGSize(width: 220, height: 550)) {
            let activities: [NetworkTimelineActivity] = [
                .incompatible, .offline, .waiting(answerSent: false), .waiting(answerSent: true),
                .attention(.refused), .attention(.undecided), .running, .limited, .finished, .quiet
            ]
            let longTitle = NetworkTimelineRef(
                key: timelineKey, title: "Fix the build and run the complete test suite", isArchived: false,
                isPrivate: false, runtimeInstanceID: runtimeID, attachedWorkspaceIDs: [],
                provenance: .init(providerID: provider), compatibility: compatible
            )
            let session = await Self.session(FixtureNetworkTransport(
                objects: [objects[0], .timeline(longTitle)], page: .init(entries: [])
            ))
            let items = NetworkSidebarContent(catalog: session.catalog).timelines
            return AnyView(List {
                if let item = items.first {
                    ForEach(activities.indices, id: \.self) { i in
                        NetworkTimelineRow(item: item, activity: activities[i], startedAt: .now.addingTimeInterval(-60),
                                           parts: NetworkCompositionCatalog(session.catalog).composition(of: item.timeline, online: i != 1))
                    }
                }
            }.listStyle(.sidebar))
        },
        SnapshotScene(name: "sidebar-offline", size: CGSize(width: 280, height: 320)) {
            sidebar(offline, transport: running)
        },
        SnapshotScene(name: "sidebar-incomplete", size: CGSize(width: 280, height: 500)) {
            let transport = FixtureNetworkTransport(objects: objects, page: .init(entries: []))
            transport.failsTimelineList = true
            let session = await Self.session(transport)
            for _ in 0..<100 where !session.hasIncompleteTimelineList { try? await Task.sleep(for: .milliseconds(10)) }
            return sidebar(session, transport: transport)
        },
        SnapshotScene(name: "composition-mixed", size: CGSize(width: 1180, height: 460)) {
            await composition(.mixed)
        },
        SnapshotScene(name: "composition-narrow", size: CGSize(width: 360, height: 480)) {
            await composition(.mixed)
        },
        SnapshotScene(name: "composition-local-narrow", size: CGSize(width: 360, height: 480)) {
            await composition(.local)
        },
        SnapshotScene(name: "hold-workspace", size: CGSize(width: 1020, height: 650)) {
            await composition(.workspace)
        },
        SnapshotScene(name: "hold-holder", size: CGSize(width: 360, height: 500)) {
            await composition(.holder)
        },
        SnapshotScene(name: "hold-executor", size: CGSize(width: 680, height: 450)) {
            await composition(.executor)
        },
        SnapshotScene(name: "composer-locked", size: CGSize(width: 560, height: 100)) {
            composer("", reason: "This Timeline is archived.")
        },
        SnapshotScene(name: "composer-near-limit", size: CGSize(width: 560, height: 140)) {
            composer(String(repeating: "Check the build. ", count: 5), reason: nil)
        },
        SnapshotScene(name: "chat-permissions-decided") {
            let statuses: [NetworkTurnPermission.Status] = [.selected, .denied, .unavailable, .connectionLost]
            let updates = statuses.enumerated().map { i, status in
                NetworkTurnUpdate(sequence: i + 1, permissions: [
                    .init(id: String(i), toolCallID: "t\(i)", title: "Run: brew install foo", status: status)
                ])
            }
            let transport = FixtureNetworkTransport(objects: objects, page: running.page, runningUpdates: updates)
            return await chat(transport)
        },
        SnapshotScene(name: "reader-pinned", size: CGSize(width: 520, height: 580)) {
            await reader(.turn("request"))
        },
        SnapshotScene(name: "reader-latest", size: CGSize(width: 520, height: 580)) {
            await reader(.latest)
        },
        SnapshotScene(name: "chat-running", size: CGSize(width: 720, height: 800)) { await chat(running) },
        SnapshotScene(name: "chat-wide", size: CGSize(width: 1400, height: 860)) {
            let view = await chat(detailed)
            return AnyView(view.environment(\.expandTranscriptDetails, true))
        },
        SnapshotScene(name: "chat-narrow", size: CGSize(width: 360, height: 850)) {
            await chat(detailed)
        },
        SnapshotScene(name: "chat-answer-sent", size: CGSize(width: 720, height: 800)) {
            await chat(running, answerSent: true)
        },
        SnapshotScene(name: "chat-outcomes", size: CGSize(width: 720, height: 900)) { await chat(outcomes) },
        SnapshotScene(name: "chat-images", size: CGSize(width: 720, height: 420)) { await chat(images) },
        SnapshotScene(name: "chat-empty") { await chat(FixtureNetworkTransport(objects: objects, page: .init(entries: []))) },
        SnapshotScene(name: "sidebar", size: CGSize(width: 280, height: 420)) {
            let session = await Self.session(running)
            return sidebar(session, transport: running)
        },
        SnapshotScene(name: "sidebar-two-nodes", size: CGSize(width: 280, height: 680)) {
            await groupedSidebar(filter: "")
        },
        SnapshotScene(name: "sidebar-filter", size: CGSize(width: 280, height: 560)) {
            await groupedSidebar(filter: "release")
        },
        SnapshotScene(name: "sidebar-no-match", size: CGSize(width: 220, height: 500)) {
            await groupedSidebar(filter: "database")
        },
        SnapshotScene(name: "welcome", size: CGSize(width: 640, height: 420)) {
            AnyView(NetworkWelcomeView(session: NetworkClientSession(
                configuration: .init(host: "", port: 1883, namespace: "", identity: "", isEnabled: false),
                transport: running
            )))
        },
        SnapshotScene(name: "window-restoring", size: CGSize(width: 640, height: 420)) {
            AnyView(RestoringTimelinesView())
        },
        SnapshotScene(name: "quick-open", size: CGSize(width: 510, height: 404)) {
            let transport = FixtureNetworkTransport(objects: objects + [.workspace(sampleWorkspace)],
                                                    page: running.page, runningUpdates: running.runningUpdates)
            let session = await Self.session(transport)
            let store = NetworkTimelineStore(transport: transport)
            await loadFixture(transport, into: store.model(for: timelineKey.objectID))
            return AnyView(QuickOpenView(session: session, timelines: store, recent: [], primary: nil,
                                         choose: { _, _ in }, query: "a"))
        },
        SnapshotScene(name: "window-two-timelines", size: CGSize(width: 1250, height: 830)) {
            await twoTimelines(sidebarWidth: 260)
        },
        SnapshotScene(name: "window-two-timelines-narrow", size: CGSize(width: 721, height: 830)) {
            await twoTimelines(sidebarWidth: 0)
        },
        SnapshotScene(name: "window", size: CGSize(width: 960, height: 620)) {
            // cacheDisplay cannot composite the sidebar material of a hidden
            // NavigationSplitView. Draw the actual panes without that material.
            let session = await Self.session(running)
            return AnyView(HStack(spacing: 0) {
                sidebar(session, transport: running).frame(width: 280)
                Divider()
                NetworkWelcomeView(session: session).frame(maxWidth: .infinity, maxHeight: .infinity)
            })
        },
        SnapshotScene(name: "workspace-unavailable", size: CGSize(width: 320, height: 120)) {
            let timeline = NetworkTimelineRef(
                key: timelineKey, title: "Fix the build", isArchived: false, isPrivate: false,
                runtimeInstanceID: runtimeID, attachedWorkspaceIDs: [runtimeID],
                provenance: .init(providerID: provider), compatibility: compatible
            )
            let transport = FixtureNetworkTransport(objects: [.timeline(timeline)], page: .init(entries: []))
            return AnyView(NetworkWorkspaceMenu(
                timelineKey: timelineKey, session: await Self.session(transport),
                controller: NetworkWorkspaceController(transport: transport)
            ).padding())
        },
        SnapshotScene(name: "new-timeline", size: CGSize(width: 420, height: 320)) {
            await newTimeline(running)
        },
        SnapshotScene(name: "new-timeline-unconfirmed", size: CGSize(width: 420, height: 400)) {
            await newTimeline(running) { _ = await $0.create() }
        },
        SnapshotScene(name: "new-timeline-creating", size: CGSize(width: 420, height: 400)) {
            let transport = FixtureNetworkTransport(objects: objects, page: .init(entries: []))
            transport.answersCreate = false
            return await newTimeline(transport) { form in
                Task { await form.create() }
                while !form.isCreating { await Task.yield() }
            }
        },
        SnapshotScene(name: "network-runtime-open", size: CGSize(width: 720, height: 850)) {
            await network(details: .runtime(.init(objectID: runtimeID, providerID: provider)))
        },
        SnapshotScene(name: "network-workspace-open", size: CGSize(width: 720, height: 850)) {
            await network(details: .workspace(sampleWorkspace.key))
        },
        SnapshotScene(name: "new-timeline-loading-folders", size: CGSize(width: 420, height: 320)) {
            let transport = FixtureNetworkTransport(objects: objects, page: .init(entries: []))
            transport.projectRoots = nil
            return await newTimeline(transport)
        },
        SnapshotScene(name: "new-timeline-folders-failed", size: CGSize(width: 420, height: 400)) {
            let transport = FixtureNetworkTransport(objects: objects, page: .init(entries: []))
            transport.projectRoots = .failure(NetworkCallError(reasonCode: "callTimedOut", isRetryable: true))
            return await newTimeline(transport)
        },
        SnapshotScene(name: "network-page", size: CGSize(width: 700, height: 850)) { await network() },
        SnapshotScene(name: "network-page-node-silent", size: CGSize(width: 700, height: 900)) { await network(silent: true) },
        SnapshotScene(name: "network-executors-narrow", size: CGSize(width: 360, height: 800)) {
            await network(scope: .executors)
        },
        SnapshotScene(name: "network-workspaces", size: CGSize(width: 700, height: 640)) {
            await network(scope: .workspaces)
        },
        SnapshotScene(name: "network-offline", size: CGSize(width: 360, height: 420)) {
            AnyView(NetworkPage(session: offline, reports: .init(), dialogs: .init(), open: { _ in }))
        },
        SnapshotScene(name: "inspector-status", size: CGSize(width: 360, height: 640)) { await inspector(.status) },
        SnapshotScene(name: "inspector-events", size: CGSize(width: 360, height: 640)) { await inspector(.events) },
        SnapshotScene(name: "inspector-network-events", size: CGSize(width: 360, height: 640)) {
            await inspector(.events, network: true)
        },
    ]

    // MARK: - Fixtures

    private static var offline: NetworkClientSession {
        NetworkClientSession(
            configuration: .init(transport: .zenoh, host: "localhost", port: 7447, namespace: "fixture", identity: "fixture", isEnabled: false),
            transport: running
        )
    }

    private static func settings(_ kind: NetworkTransportKind, enabled: Bool = true) async -> AnyView {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("yakamoz-snapshot-\(UUID())").path
        let settings = NetworkSettings(defaults: UserDefaults(suiteName: path)!)
        settings.transport = kind
        settings.isEnabled = enabled
        let secrets = UserDefaultsSecretStore(suiteName: path + ".secrets")
        let session = NetworkClientSession(configuration: settings.configuration(secrets: secrets), transport: running)
        await session.start()
        return AnyView(NetworkSettingsView(settings: settings, session: session, secrets: secrets))
    }

    private static func macSettings(_ status: MacService.Status) -> AnyView {
        let choices = MacServiceFiles(
            executable: URL(fileURLWithPath: "/opt/homebrew/bin/gnostic"),
            manifest: URL(fileURLWithPath: "/Users/demo/.gnostic/config.json"),
            stateFolder: URL(fileURLWithPath: "/Users/demo/Library/Application Support/Gnostic/Work")
        )
        return AnyView(MacServiceSettingsView(
            files: .constant(status == .off ? .init() : choices), enabled: .constant(status != .off),
            status: status, retry: {}
        ))
    }

    private static func composer(_ text: String, reason: String?) -> AnyView {
        AnyView(ComposerView(
            text: .constant(text), isSending: false, onSend: {}, onCancel: {},
            isDisabled: reason != nil, allowsDraft: reason == nil, disabledReason: reason, maximumPromptBytes: 100
        ))
    }

    private enum CompositionScene { case local, mixed, workspace, holder, executor }

    private static func composition(_ scene: CompositionScene) async -> AnyView {
        let files = NetworkWorkspaceRef(
            key: .init(objectID: sampleWorkspace.key.objectID, providerID: "Studio"),
            uri: "file:///projects/notes", trustLevel: .readOnly,
            status: scene == .workspace ? .missing : .active,
            effectiveStatus: scene == .workspace ? .unavailable : .available,
            toolNames: ["Read"], provenance: .init(providerID: "Studio"), compatibility: compatible
        )
        let timeline = NetworkTimelineRef(
            key: timelineKey, title: "Review release notes", isArchived: false, isPrivate: false,
            runtimeInstanceID: runtimeID, attachedWorkspaceIDs: scene == .mixed || scene == .workspace ? [files.key.objectID] : [],
            provenance: .init(providerID: provider), compatibility: compatible
        )
        var catalog: [DiscoveredNetworkObject] = [.timeline(timeline)]
        if scene != .executor { catalog.append(objects[0]) }
        if scene == .mixed || scene == .workspace { catalog.append(.workspace(files)) }
        let transport = FixtureNetworkTransport(
            objects: catalog,
            page: scene == .workspace ? running.page : .init(entries: [
                entry("notes", .prompt("What changed since Tuesday?")),
                entry("notes", .answer("The release notes now cover **approval reminders** and keyboard navigation.")),
                entry("notes", .outcome(.completed))
            ]), runningUpdates: scene == .workspace ? running.runningUpdates : []
        )
        let session = await Self.session(transport)
        let model = NetworkTimelineModel(timelineID: timelineKey.objectID, transport: transport)
        await loadFixture(transport, into: model)
        model.draft = "Add a note about offline work."
        if scene == .holder {
            session.openSession(timelineKey)
            await session.stop()
        }
        return AnyView(NetworkChatView(key: timelineKey, session: session, model: model, split: true)
            .environment(\.networkWorkspaceController, NetworkWorkspaceController(transport: transport)))
    }

    private static func twoTimelines(sidebarWidth: CGFloat) async -> AnyView {
        let key = NetworkObjectKey(objectID: UUID(), providerID: provider)
        let release = NetworkTimelineRef(
            key: key, title: "Prepare release", isArchived: false, isPrivate: false, runtimeInstanceID: runtimeID,
            attachedWorkspaceIDs: [], provenance: .init(providerID: provider), compatibility: compatible
        )
        let objects = Self.objects + [.timeline(release)]
        let left = FixtureNetworkTransport(objects: objects, page: detailed.page, runningUpdates: detailed.runningUpdates)
        let right = FixtureNetworkTransport(objects: objects, page: .init(entries: [
            entry("notes", .prompt("What should we include in the release notes?")),
            entry("notes", .answer("Start with **Network**. You can now see which Nodes are healthy and which Runtimes need attention.\n\n- Group Timelines by Node.\n- Find a Workspace with Quick Open.\n- Compare two Timelines side by side.")),
            entry("notes", .outcome(.completed))
        ]))
        let session = await Self.session(left)
        let store = NetworkTimelineStore(transport: left)
        let first = store.model(for: timelineKey.objectID)
        let second = NetworkTimelineModel(timelineID: key.objectID, transport: right)
        await loadFixture(left, into: first)
        await loadFixture(right, into: second)
        first.draft = "Check the linker flags too."
        second.draft = "Add a note about approvals."
        return AnyView(HStack(spacing: 0) {
            if sidebarWidth > 0 {
                // A hidden sidebar's selection material draws solid black in cacheDisplay (#74).
                // Leave the sample list unselected. Both panes still show their actual headers.
                NetworkSidebar(session: session, timelines: store, dialogs: .init(), groupedByNode: false,
                               selection: .constant(nil), filterRequest: .constant(nil), focusComposer: {})
                    .frame(width: sidebarWidth)
                Divider()
            }
            NetworkPane(isSplit: true, isActive: false, activate: {}) {
                NetworkChatView(key: timelineKey, session: session, model: first, split: true)
            }
            Divider()
            NetworkPane(isSplit: true, isActive: true, activate: {}) {
                NetworkChatView(key: key, session: session, model: second, pane: .second, split: true)
            }
        }.environment(\.networkWorkspaceController, NetworkWorkspaceController(transport: left)))
    }

    private static func inspector(_ tab: InspectorTab, network: Bool = false) async -> AnyView {
        let session = await Self.session(running)
        let log = NetworkWireLog()
        log.scope = .timeline(timelineKey.objectID)
        for n in 1...6 {
            log.append(.init(kind: "channel", sourceID: provider, channelID: "me.atkn.gnostic.turn.update",
                             payload: "{\"privateData\":{\"timelineID\":\"\(timelineKey.objectID)\",\"sequence\":\(n)}}"))
        }
        log.append(.init(kind: "advertise", sourceID: provider, objectType: "me.atkn.gnostic.RuntimeInstance", payload: "{}"))
        log.isPaused = true
        let timeline = network ? nil : NetworkSidebarContent(catalog: session.catalog).timelines.first
        return AnyView(NetworkInspectorView(timeline: timeline, session: session, transport: running,
                                           log: log, tab: .constant(tab), selection: 5)
            .onAppear {
                // Leaving a Timeline widens the scope after the page changes (#135).
                if network { log.scope = .everything }
            })
    }

    private static func network(
        silent: Bool = false, details: NetworkSidebarSelection? = nil, scope: NetworkPage.Scope = .machines
    ) async -> AnyView {
        let extra = NetworkRuntime(
            key: .init(objectID: UUID(), providerID: "worker-02"), name: "Package builder",
            backendHealth: .failed, backendKind: nil, backendVersion: nil,
            provenance: .init(providerID: "worker-02", nodeID: UUID(uuidString: "98B210AF-0000-4000-8000-000000000002")), compatibility: compatible
        )
        let shared = NetworkTimelineRef(
            key: .init(objectID: UUID(), providerID: provider), title: "Check release notes",
            isArchived: false, isPrivate: false, runtimeInstanceID: runtimeID, attachedWorkspaceIDs: [sampleWorkspace.key.objectID],
            provenance: .init(providerID: provider), compatibility: compatible
        )
        let hidden = NetworkTimelineRef(
            key: .init(objectID: UUID(), providerID: provider), title: "Private fixture",
            isArchived: false, isPrivate: true, runtimeInstanceID: runtimeID, attachedWorkspaceIDs: [sampleWorkspace.key.objectID],
            provenance: .init(providerID: provider), compatibility: compatible
        )
        var catalog = objects + [.workspace(sampleWorkspace), .timeline(shared), .timeline(hidden)]
        if details == nil {
            catalog.append(.runtime(extra))
            if scope == .workspaces {
                catalog.append(.timeline(NetworkTimelineRef(
                    key: .init(objectID: UUID(), providerID: extra.key.providerID), title: "Prepare package",
                    isArchived: false, isPrivate: false, runtimeInstanceID: extra.key.objectID,
                    attachedWorkspaceIDs: [sampleWorkspace.key.objectID],
                    provenance: extra.provenance, compatibility: compatible
                )))
            }
        }
        let transport = FixtureNetworkTransport(objects: catalog, page: .init(entries: []))
        if silent { transport.silentProviders = ["worker-02"] }
        return AnyView(NetworkPage(session: await Self.session(transport), reports: .init(), dialogs: .init(),
                                   target: details, open: { _ in }, scope: scope).environment(\.networkInspection, transport))
    }

    private static func sidebar(_ session: NetworkClientSession, transport: FixtureNetworkTransport) -> AnyView {
        AnyView(NetworkSidebar(
            session: session, timelines: NetworkTimelineStore(transport: transport), dialogs: NetworkTimelineDialogs(),
            groupedByNode: false, selection: .constant(nil), filterRequest: .constant(nil), focusComposer: {}
        ))
    }

    private static func groupedSidebar(filter: String) async -> AnyView {
        var catalog: [DiscoveredNetworkObject] = []
        let nodes = [
            ("41B0AA73", "Ada", ["Fix the build", "Review changes", "Update dependencies"]),
            ("9F27C1E0", "Swift", ["Draft release notes", "Investigate slow tests", "Prepare release"])
        ]
        for (prefix, name, titles) in nodes {
            let nodeID = UUID(uuidString: prefix + "-0000-4000-8000-000000000001")!
            let origin = NetworkProvenance(providerID: name, nodeID: nodeID)
            let runtime = NetworkObjectKey(objectID: UUID(), providerID: name)
            catalog.append(.runtime(NetworkRuntime(
                key: runtime, name: name, backendHealth: .healthy,
                backendKind: nil, backendVersion: nil, provenance: origin, compatibility: compatible
            )))
            for title in titles {
                let id = title == "Fix the build" ? timelineKey.objectID : UUID()
                catalog.append(.timeline(NetworkTimelineRef(
                    key: .init(objectID: id, providerID: name), title: title, isArchived: false, isPrivate: false,
                    runtimeInstanceID: runtime.objectID, attachedWorkspaceIDs: [],
                    provenance: .init(providerID: name), compatibility: compatible
                )))
            }
        }
        let transport = FixtureNetworkTransport(objects: catalog, page: running.page, runningUpdates: running.runningUpdates)
        let session = await Self.session(transport)
        let store = NetworkTimelineStore(transport: transport)
        let model = store.model(for: timelineKey.objectID)
        await loadFixture(transport, into: model)
        return AnyView(NetworkSidebar(
            session: session, timelines: store, dialogs: NetworkTimelineDialogs(),
            groupedByNode: true, selection: .constant(nil), filterRequest: .constant(nil), filter: filter, focusComposer: {}
        ))
    }

    private static func attention(narrow: Bool = false) async -> AnyView {
        let transport = FixtureNetworkTransport(
            objects: objects, page: running.page,
            runningUpdates: running.runningUpdates.dropLast() + [.init(sequence: 5, permissions: [
                .init(id: "1", toolCallID: "t2", title: narrow
                      ? "Run: brew install foo and update dependencies for the development environment in this Workspace"
                      : "Run: brew install foo", status: .pending)
            ])]
        )
        let store = NetworkTimelineStore(transport: transport)
        let model = store.model(for: timelineKey.objectID)
        await loadFixture(transport, into: model)
        let session = await Self.session(transport)
        let page = store.attention(in: .init(catalog: session.catalog))
        precondition(page.approvals.count == 1)
        return AnyView(NetworkAttentionView(page: page, back: {}) { _ in })
    }

    private static let provider = "node.fixture"
    private static let runtimeID = UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!
    private static let timelineKey = NetworkObjectKey(
        objectID: UUID(uuidString: "00000000-0000-4000-8000-0000000000B1")!, providerID: provider
    )
    private static let compatible = NetworkCompatibility(protocolMajor: 3, isCompatible: true)

    private static let objects: [DiscoveredNetworkObject] = [
        .runtime(NetworkRuntime(
            key: .init(objectID: runtimeID, providerID: provider), name: "Fixture Agent",
            launchFingerprint: "01dc4f88", rawCapabilitiesJSON: "{\n  \"tools\" : true\n}",
            backendHealth: .healthy, backendKind: "local-command", backendVersion: "0.5.0",
            provenance: .init(providerID: provider, nodeID: UUID(uuidString: "46279C5D-0000-4000-8000-000000000001")), compatibility: compatible
        )),
        .timeline(NetworkTimelineRef(
            key: timelineKey, title: "Fix the build", isArchived: false, isPrivate: false,
            runtimeInstanceID: runtimeID, attachedWorkspaceIDs: [],
            provenance: .init(providerID: provider), compatibility: compatible
        )),
    ]

    private static func entry(_ id: String, _ content: NetworkHistoryEntry.Content, running: Bool = false) -> NetworkHistoryEntry {
        NetworkHistoryEntry(clientTurnID: id, content: content, timestamp: .now, turnIsRunning: running)
    }

    private static let running = FixtureNetworkTransport(
        objects: objects,
        page: .init(entries: [
            entry("1", .prompt("Why does the build fail?")),
            entry("1", .answer("The **linker** cannot find `libfoo`:\n\n```\nld: library not found for -lfoo\n```\n\n1. Install it.\n2. Build again.")),
            entry("1", .outcome(.completed)),
            entry("2", .prompt("Install it for me."), running: true),
        ], startCursor: "start", hasMore: true),
        runningUpdates: [
            .init(sequence: 1, thought: "I need the package manager."),
            .init(sequence: 2, plans: [.init(id: "p", entries: [
                .init(content: "Find the package", priority: "high", status: "completed"),
                .init(content: "Install it", priority: "high", status: "in_progress"),
                .init(content: "Build", priority: "medium", status: "pending"),
            ])]),
            .init(sequence: 3, text: .append("I found the package `foo`.")),
            .init(sequence: 4, tools: [.init(id: "t1", title: "Search packages", status: .completed, content: "foo 1.2")]),
            .init(sequence: 5, permissions: [.init(id: "1", toolCallID: "t2", title: "Run: brew install foo", status: .pending)]),
        ]
    )

    private static let detailed = FixtureNetworkTransport(
        objects: objects,
        page: .init(entries: [
            entry("build", .prompt("Find out why the build fails on this Mac. Check the installed packages and show me the command you would use to fix the linker error before you change anything."), running: true)
        ]),
        runningUpdates: [
            .init(sequence: 1, plans: [.init(id: "build", entries: [
                .init(content: "Read the linker output", priority: "high", status: "completed"),
                .init(content: "Check installed packages", priority: "high", status: "in_progress"),
                .init(content: "Rebuild the project", priority: "medium", status: "pending")
            ])]),
            .init(sequence: 2, thought: "The linker found the system libraries. I’ll check where Homebrew installed libyaml."),
            .init(sequence: 3, tools: [.init(id: "list", title: "List installed packages", status: .completed,
                                           content: "libarchive 3.8.1\nlibpng 1.6.50\nlibxml2 2.14.4")]),
            .init(sequence: 4, text: .append("The linker needs **libyaml**. It’s missing from the installed packages.\n\n```sh\nbrew install libyaml\n```")),
            .init(sequence: 5, tools: [.init(id: "check", title: "Check the project dependencies", status: .inProgress, content: nil)]),
            .init(sequence: 6, permissions: [
                .init(id: "install", toolCallID: "install", title: "Install libyaml with Homebrew and update the development environment for this Workspace", status: .pending)
            ])
        ]
    )

    private static let outcomes = FixtureNetworkTransport(
        objects: objects,
        page: .init(entries: [
            ("cancelled", NetworkTurnOutcome.cancelled), ("ended", .endedUnspecified), ("unknown", .insertionUnknown),
            ("unavailable", .unavailable), ("failed", .failed(reasonCode: nil, message: nil)),
        ].flatMap { id, outcome in [entry(id, .prompt("Turn: \(id)")), entry(id, .outcome(outcome))] }
            + [entry("cut", .prompt("Turn: end not loaded")), entry("cut", .answer("The first part"))])
    )

    /// The view must load none of these images.
    private static let images = FixtureNetworkTransport(
        objects: objects,
        page: .init(entries: [
            entry("1", .prompt("Show me the build status.")),
            entry("1", .answer("""
            ![Diagram of the build](https://example.invalid/diagram.png)

            The status ![passing](https://example.invalid/status.png) is good. An image without a text: \
            ![](https://example.invalid/plain.png)

            [![Release badge](https://example.invalid/badge.png)](https://example.invalid/releases)

            In code, `![alt](url)` stays as it is.
            """)),
            entry("1", .outcome(.completed)),
        ])
    )

    private static func newTimeline(
        _ transport: FixtureNetworkTransport, then act: (NewTimelineForm) async -> Void = { _ in }
    ) async -> AnyView {
        let form = NewTimelineForm(actions: transport)
        form.title = "Fix the build"
        let select = Task { await form.selectRuntime(runtimeID) }
        if transport.projectRoots == nil {
            while form.folders != .loading { await Task.yield() }
        } else {
            await select.value
        }
        await act(form)
        let runtimes = objects.compactMap { if case let .runtime(runtime) = $0 { runtime } else { nil } }
        return AnyView(NewTimelineSheet(form: form, runtimes: runtimes, onCreate: { _ in }))
    }

    private static func session(_ transport: FixtureNetworkTransport) async -> NetworkClientSession {
        let session = NetworkClientSession(
            configuration: .init(host: "fixture", port: 1883, namespace: "fixture", identity: "fixture", isEnabled: true),
            transport: transport
        )
        await session.start()
        // The events stream publishes independently of start(). Capture the complete
        // fixture before building scenes that take a value snapshot of the catalog.
        for _ in 0..<100 where session.catalog.keys.count < transport.objects.count {
            try? await Task.sleep(for: .milliseconds(10))
        }
        precondition(session.catalog.keys.count == transport.objects.count, "Incomplete snapshot catalog")
        return session
    }

    private static let sampleWorkspace = NetworkWorkspaceRef(
        key: .init(objectID: UUID(uuidString: "00000000-0000-4000-8000-0000000000C1")!, providerID: provider),
        uri: "file:///Users/me/projects/app", trustLevel: .restricted, status: .active, effectiveStatus: .available,
        toolNames: ["Read file", "Search"], toolsComplete: false,
        provenance: .init(providerID: provider), compatibility: compatible
    )

    /// Running fixtures end their replay with a permission update. History alone
    /// can be ready before that replay, especially on a busy build host.
    private static func loadFixture(_ transport: FixtureNetworkTransport, into model: NetworkTimelineModel) async {
        await model.loadNewest()
        guard let expected = transport.runningUpdates.last?.permissions.last else { return }
        for _ in 0..<200 {
            if model.turns.last?.permissions.contains(expected) == true { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        preconditionFailure("Incomplete snapshot replay")
    }

    private static func reader(_ position: NetworkPanes.Position) async -> AnyView {
        let turns = [
            ("request", "What happens if the reply gets lost?", "Look up the original request before retrying. The holder may have accepted it already."),
            ("offline", "What if the laptop goes offline?", "Leave the draft in place and keep the transcript readable. Check again when the laptop returns."),
            ("check", "How do we test this?", "Drop the first reply, reconnect and query the same operation. Count how many times it actually ran."),
            ("receipt", "What does the holder keep?", "A receipt for the original operation. Ask for it again with the same request ID."),
            ("another", "What if someone sends a different request?", "Give it a new identity. Reusing the old one with different text must fail."),
            ("move", "Can I check from my other window?", "Yes. Both windows can read the same result and keep their own place."),
            ("result", "Did the second attempt repeat the work?", "No. The holder returned the original result. It ran once.")
        ]
        let transport = FixtureNetworkTransport(objects: objects, page: .init(entries: turns.flatMap { id, prompt, answer in
            [entry(id, .prompt(prompt)), entry(id, .answer(answer)), entry(id, .outcome(.completed))]
        }))
        let model = NetworkTimelineModel(timelineID: timelineKey.objectID, transport: transport)
        await loadFixture(transport, into: model)
        model.draft = "Try it with two windows."
        return AnyView(NetworkChatView(key: timelineKey, session: await Self.session(transport),
                                       model: model, reading: .constant(position)))
    }

    private static func chat(_ transport: FixtureNetworkTransport, answerSent: Bool = false) async -> AnyView {
        let model = NetworkTimelineModel(timelineID: timelineKey.objectID, transport: transport)
        await loadFixture(transport, into: model)
        if answerSent, let turn = model.turns.last, let permission = turn.pendingPermissions.first {
            await model.answer(permission, in: turn.id, approved: true)
        }
        return AnyView(NetworkChatView(key: timelineKey, session: await Self.session(transport), model: model))
    }
}
#endif
