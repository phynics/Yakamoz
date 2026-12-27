# Yakamoz

A native macOS client for [Gnostic](https://github.com/phynics/Gnostic) networks. Yakamoz finds
the Nodes on a Gnostic network, shows their Timelines, and runs Turns on them: with streamed answers,
history, permission requests, and cancellation. The app stays a client
([ADR 0004](docs/adr/0004-yakamoz-is-a-gnostic-client.md)). It can supervise a separate Gnostic
installation on this Mac.

Yakamoz is a dev app, not a shipping product. Work is tracked as
[GitHub issues](https://github.com/phynics/Yakamoz/issues).
[ADR 0006](docs/adr/0006-timeline-hosting-by-platform.md) keeps the Mac service
optional. A future iPhone target may host a foreground Node once Gnostic
supports it. The [design decisions](docs/design/gnostic-contract-decisions.md)
describe what still needs review and testing.

## Prerequisites

- **macOS 26** (Tahoe) or later — the deployment target is `macOS 26.0` (required by
  the Gnostic/Axoloty client stack; see ADR 0002).
- **Xcode 27+** with the Swift 6.4 toolchain (Gnostic requires `swift-tools-version: 6.4`; the
  project builds with `SWIFT_VERSION = 6.0` and `SWIFT_STRICT_CONCURRENCY = complete`).
- **[XcodeGen](https://github.com/yonaskolb/XcodeGen)** (`brew install xcodegen`) — the
  `.xcodeproj` is generated from [`project.yml`](project.yml) and is not the source of truth.
- A Gnostic Node and its Zenoh router (Apple Silicon) or MQTT broker.
- On Apple Silicon the Makefile fetches the official Zenoh C SDK 1.10.0 into
  `.build/zenoh`, verifies its SHA-256 digest and links it statically. No system installation
  is required. Intel builds support MQTT only.

This repository is a **source release**, not a signed or notarized binary distribution. It does
not include Apple signing certificates, provisioning profiles, notarization credentials, or
export archives. Build and run it locally from source.

## Build, test, run

```bash
git clone git@github.com:phynics/Yakamoz.git
cd Yakamoz
make run
```

All commands run from this directory and go through the [`Makefile`](Makefile), which wraps
`xcodegen` + `xcodebuild` with a project-local `DerivedData`/`SourcePackages` path.

```bash
make generate     # regenerate Yakamoz.xcodeproj from project.yml
make build        # generate + build the app
make test         # generate + run the full test suite (macOS destination)
make verify       # generate + headless xcodebuild test, failing if zero tests execute
make check        # import rules that the compiler cannot check (no build)
make test-network # the same tests without a build of the app
make snapshots    # PNG files of the UI scenes into .build/snapshots
make run          # run the app with private data and settings
YAKAMOZ_APPEARANCE=dark make run  # check the window in dark mode (or use light)
make e2e          # live tests against a private MQTT broker and a real Gnostic Node
make e2e TRANSPORT=zenoh  # private Zenoh router, same Node and tests on Apple Silicon

# Run a single suite:
make test TEST_FILTER=NetworkTurnRunnerTests
```

CI is turned off, so run `make verify` locally before a merge. It parses the `xcodebuild` output and
fails if the executed test count is zero. The tests never touch the network: they use a fake
transport.

To run the app with your own settings, open the generated `Yakamoz.xcodeproj` in Xcode and run the
**Yakamoz** scheme.

### Live tests against a real Node

`make e2e` is not part of CI or `make verify`. It needs Node.js 22 or later with npm, and
Mosquitto (`brew install mosquitto`, or Nix). [`Scripts/node-harness.sh`](Scripts/node-harness.sh)
builds the `gnostic` command from the pinned checkout, starts a private broker on a free
port, and starts a Node whose Runtimes are Gnostic's deterministic test agent. No LLM and no
credentials are needed. The broker and the Node read and write only in `.build`. The first run
takes several minutes to build Gnostic. The logs are in `.build/node-harness/run`.

The live suites are in `Tests/YakamozNetworkTests/Live`. They are disabled without the
harness.

## Using Yakamoz

**Connect.** Open **Settings** (⌘,), enter the host, port and namespace, then turn on
**Connect to a Gnostic network**. Use **Reconnect** to apply changes to a live connection.
New installations on Apple Silicon use Zenoh (port 7447), the default for Gnostic 0.5 Nodes.
**Anyone who can reach this Zenoh router can read the Timelines.** Use a trusted network.
Yakamoz sends no username or password to Zenoh.

Existing MQTT profiles keep their settings. To use MQTT (port 1883), run
`gnostic config broker set --transport mqtt` on the Node and select MQTT in Yakamoz.

**Keep Timelines on this Mac** is off by default. To serve work from this Mac, open
**Settings → This Mac**. Choose a trusted installed `gnostic` executable matching the pinned
release, its schema 2 JSON configuration and the folder you use for `GNOSTIC_STATE_HOME`.
Use the same folder for every launch of that Node. The configuration determines what it
shares and where. Use the same transport, host, port and namespace under **Network**.
The service can keep running when you disconnect the client.

Turn on the switch to start the service now and each time you launch Yakamoz. **Ready on
this network** requires a startup report from Gnostic and one matching machine in discovery.
If another process holds the state folder or a matching machine is visible, Yakamoz leaves
it alone. Choose **Retry** when the conflict clears or after an unexpected exit.

Closing a window leaves Gnostic running. Quitting Yakamoz or switching off supervision asks
its own service to stop. This can interrupt local Turns. Journals stay in the state folder.
No login item is installed. If Yakamoz crashes, a surviving service must be stopped separately.

**Attention.** Press ⌘1 to review pending approvals, failed Turns and work in progress
across connected Nodes, including Timelines you have never opened. Yakamoz checks for
running Turns on connection and refresh, then checks periodically in case an event was
lost. Attention warns when coverage is incomplete. The toolbar and Dock show the pending count.
Enable notifications in Settings to hear about requests while another app is active.
Notifications name the Timeline and Runtime. Open the Timeline to review the request.
A Node can omit details of the action. A sent answer is provisional until the Node
reports its decision. Decisions remain visible during this session.

**Sidebar.** Yakamoz combines Node lists with live advertisements to show older Timelines too.
Choose **View → Group by Node** to organize Timelines by their host. Press ⌘F to filter
this window by title, Runtime name, Node ID or Workspace path. Timelines waiting for approval stay visible.
Runtime and Workspace matches open their details on the Network page.
If a list fails, refresh with ⌘R. Each row shows the holder and current activity. The plus button creates a Timeline on a Runtime
that you choose, in a scratch folder or in a project folder that the Node's operator allows. When
the Node's answer is lost, the Timeline may exist all the same, and the sheet says so. The context
menu of a Timeline renames it, or closes it in this app.

**Turns.** A Turn belongs to its Node. A remote Turn can keep running when you change
Timelines, quit or lose the connection. Yakamoz looks for it again. You can type the next message while it runs, and
send it afterwards. A draft stays with its Timeline until you close the Timeline or quit. **Stop**
asks the Node to cancel it. When the Runtime asks for permission, answer it in the transcript. When
a lost connection swallows the answer, Yakamoz offers the request again. If a message was refused
for a temporary reason such as a busy Timeline, **Try Again** submits it again. If the reply
gets lost, **Check Again** reads updates and history without submitting another prompt.

**Images.** An image in an answer is shown as a link, and Yakamoz loads nothing until you open it. A
remote Runtime could otherwise make this Mac send data to any server.

**Timeline bar.** Open a part below the title to see the holder, Executor, starting Folder
and attached Workspaces. The current protocol can omit the Folder and model destination.
Use **+** to attach a Workspace or its menu to detach it. A Folder does not confine a shell.
When a required part is unavailable, the Timeline goes **On hold**. Read loaded history and
keep typing. Send stays off until the required parts and the current Turn can be checked.

**Network.** Press ⌘0. **Machines** shows connection details, problems and the
Timelines each machine holds. **Executors** and **Workspaces** show related
Timelines. Expand an Executor to inspect its capabilities or create a Timeline
on it. Expand a Workspace to see its access and tools. Refresh reads the
machines again. A silent machine leaves the other cards usable.

The current release cannot confirm a machine tier, a model destination,
Executor capacity or live file locks. “Busy” applies to the machine. The
Network page omits private Timeline titles. Gnostic 0.5 treats the private
flag as a label and can still transmit those Timelines. Use a trusted network.

**Inspector.** ⌘I toggles the Inspector. Status shows the active Timeline’s Session, journal,
Runtime, Node and Workspaces. Events keeps the last 500 events in memory for this window.
Pause holds the displayed rows while recording continues. Filter by Timeline, Node or the
whole network, select a row and use Copy JSON to copy its envelope and original payload.
Events can be dropped, and a truncated payload can hide the Timeline ID.

**Quick Open.** Press ⌘K for pending approvals, running Timelines and recent selections in this
window. Type to find a Timeline, Executor, Workspace, Attention or Network. Use ↑ and ↓ to
choose, Return to open, Option-Return to open a Timeline beside the first pane, or Escape to cancel.

**Limits.** One Turn runs at a time on a Timeline. The Node limits the length of a message. History
holds messages and outcomes, but no tools, plans, or thoughts. No operation deletes a remote
Timeline.

Use **Open Beside** on a Timeline to compare it with the first pane. The sidebar changes
the first pane. The line above a pane identifies the target of commands and the Inspector.
The second pane can stay open while you visit Network or Attention. If space is tight,
the Inspector closes to leave room for both panes. **Open in New Window** gives a Timeline
its own window. The two views share drafts and Turn state.

**Back and Forward.** Press ⌘[ or ⌘] to revisit a destination in the active pane.
Scroll up to keep reading earlier messages while new replies arrive. Choose **Latest**
to follow the conversation again. A send from this pane also returns it to Latest.
Returning to a saved position starts at the loaded Turn. Each pane remembers up to 50 visits
in memory. A completion or missed decision stays unread until its result comes into view
in the front window.

When macOS restores a window, Yakamoz looks for its saved object IDs until the first
discovery and Timeline lists finish. Choosing another destination ends the wait. Only
IDs and window state are saved. Discussions, drafts, event payloads and searches stay in memory.

**Window → Merge All Windows** combines them into macOS tabs. Timeline commands act on the
front window. Closing a Timeline removes it from every window that shares it.

| Shortcut | Action |
| --- | --- |
| ⌘N | New Timeline |
| ⇧⌘N | New Window |
| ⌘[ / ⌘] | Back / Forward in the active pane |
| ⌘0 | Network |
| ⌘1 | Attention |
| ⌘F | Filter the sidebar |
| ⌘K | Quick Open |
| ⌃⌘2 | Hide or reopen the second pane |
| ⌘I | Toggle the inspector |
| ⌥⌘1 / ⌥⌘2 | Show Status / Events |
| ⌘L | Focus the composer |
| ⌘. | Stop the running Turn |
| ⇧⌘R | Rename the Timeline |
| ⌘R | Refresh discovery and Timeline lists |
| ⌥⌘R | Reconnect to apply settings or retry a failed connection |
| ⌘, | Settings |
| ↑ / ↓ | Move through the sidebar |
| ↩ | In the sidebar, focus the composer. In the composer, send. |
| ⇧↩ | Insert a newline |

## Where data is stored

Timelines and their history stay on their Node. Yakamoz stores connection and notification
preferences, local service choices and the three selected paths in `UserDefaults` and the MQTT password in a separate suite. If you opt in,
macOS can retain notification text including Timeline and Runtime names.

**⚠️ The password is stored in plain text**, in
`~/Library/Preferences/me.atkn.Yakamoz.secrets.plist`. Any process that runs as the user can read
it, and unencrypted backups include it. This is a deliberate tradeoff for a local dev app without
Keychain prompts. Do not adopt it where secrecy matters. The app is not sandboxed.

Versions before [ADR 0005](docs/adr/0005-remove-local-chat.md) also had a local chat. Yakamoz does
not open or delete its files; the ADR lists them.

## Architecture boundary

- `Sources/Yakamoz` is the app: views and their wiring. It imports Apple frameworks, `MarkdownUI`,
  and `YakamozNetwork`.
- `Sources/YakamozNetwork` is everything else: the session, the catalog, Turns, settings, the secret
  store, and logging. `Transport/LiveGnosticClientTransport.swift` is the only file under
  `Sources/` that imports a Gnostic module.
- `LiveGnosticClientTransportMappingTests.swift` is the only test file that imports one, to build
  catalog fixtures.

`make check` enforces the rules for Gnostic and PositronicKit imports under `Sources`. It does not
read `Tests`.

**Pin:** Yakamoz pins Gnostic 0.5.0-rc.1 (protocol major 3, ADR 0004, #42).
Run the same Gnostic version on every
participant of a network. Objects from any other protocol major stay listed, marked incompatible,
with the reason shown.

## License

Yakamoz is released under the Apache License, Version 2.0. See [`LICENSE`](LICENSE).
