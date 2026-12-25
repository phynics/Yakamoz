# Yakamoz

A native macOS chat client that puts the **prompt pipeline under glass**. Yakamoz drives
the shared [`PositronicKit`](https://github.com/phynics/PositronicKit) agent runtime and, for every assistant turn,
exposes exactly what was assembled, sent, journaled, and returned — through a five-tab
inspector. It is a showcase/dev app, not a shipping product. Work is tracked as
[GitHub issues](https://github.com/phynics/Yakamoz/issues).

## Prerequisites

- **macOS 26** (Tahoe) or later — the deployment target is `macOS 26.0` (required by
  the Gnostic/Axoloty client stack; see ADR 0002).
- **Xcode 27+** with the Swift 6.4 toolchain (PositronicKit 7 requires
  `swift-tools-version: 6.4`; the project builds with `SWIFT_VERSION = 6.0` and
  `SWIFT_STRICT_CONCURRENCY = complete`).
- **[XcodeGen](https://github.com/yonsei/XcodeGen)** (`brew install xcodegen`) — the
  `.xcodeproj` is generated from [`project.yml`](project.yml) and is not the source of truth.
- This repository is a **source release**, not a signed or notarized binary distribution.
  It does not include Apple signing certificates, provisioning profiles, notarization
  credentials, or export archives. Build and run it locally from source.

## Build, test, run

Clone and enter the repository:

```bash
git clone git@github.com:phynics/Yakamoz.git
cd Yakamoz
```

`make generate` resolves [`PositronicKit`](https://github.com/phynics/PositronicKit)
through SwiftPM from its public GitHub repository.

All commands run from this directory and go through the [`Makefile`](Makefile), which wraps
`xcodegen` + `xcodebuild` with a project-local `DerivedData`/`SourcePackages` path.

```bash
make generate   # regenerate Yakamoz.xcodeproj from project.yml
make build      # generate + build the app
make test       # generate + run the full test suite (macOS destination)
make verify     # generate + headless xcodebuild test, failing if zero tests execute
make check      # import rules that the compiler cannot check (no build)
make test-network # the network client tests only
make snapshots  # PNG files of the UI scenes into .build/snapshots
make run        # run the app with private data and settings
make e2e        # opt-in: live tests against a private broker and a real Gnostic Node

# Run a single Swift Testing suite or XCTest class:
make test TEST_FILTER=InspectableChatIntegrationTests
```

`make verify` is the CI gate. It runs `xcodegen generate`, then
`xcodebuild test -scheme Yakamoz -destination 'platform=macOS' -skipMacroValidation`,
and parses the `xcodebuild` output to fail the command if the executed test count is zero.

### Live tests against a real Node

`make e2e` is not part of CI or `make verify`. It needs Node.js 22 or later with npm, and
Mosquitto (`brew install mosquitto`, or Nix). [`Scripts/node-harness.sh`](Scripts/node-harness.sh)
builds the `gnostic` command from the pinned checkout, starts a private broker on a free
port, and starts a Node whose Runtimes are Gnostic's deterministic test agent. No LLM and no
credentials are needed. The broker and the Node read and write only in `.build`. The first run
takes several minutes to build Gnostic. The logs are in `.build/node-harness/run`.

The live suites are in `Tests/YakamozNetworkTests/Live`. They are disabled without the
harness.

To run the app, open the generated `Yakamoz.xcodeproj` in Xcode and run the **Yakamoz**
scheme (the app target links `YakamozCore` and `YakamozNetwork`; see the boundary note below).

## Providers, presets, and secret storage

Provider configuration lives in **Settings** (⌘,) and is backed by `ProviderSettings`.
Four presets ship, each mapped to a `PositronicKit` provider adapter:

| Preset       | Adapter                | Notes                                        |
| ------------ | ---------------------- | -------------------------------------------- |
| **OpenAI**   | `PKOpenAIProvider`     | Default. `https://api.openai.com/v1`.        |
| **OpenRouter** | `PKOpenRouterProvider` | `https://openrouter.ai/api` (the adapter appends `/v1`). |
| **Ollama**   | `PKOllamaProvider`     | Local; typically no API key required.        |
| **Custom**   | `PKOpenAIProvider`     | OpenAI-compatible; defaults to `http://localhost:8080/v1` and requires an API key. |

- **API keys are stored in `UserDefaults`, in plaintext.** Keys are stored in a dedicated
  preferences suite under provider-specific accounts, so switching presets does not clobber
  another provider's key. Keys are written **only** on an explicit **Apply** in Settings.
- **⚠️ Security tradeoff, accepted deliberately.** Unlike the Keychain, `UserDefaults` is not
  encrypted: values land in a `.plist` file under `~/Library/Preferences/`, readable by any
  process running as the user (no Keychain prompt, no ACL) and included in unencrypted backups
  of that directory. This is acceptable for Yakamoz as a local, single-user showcase app — do
  not adopt this pattern for anything that needs real secrecy guarantees.
- A health badge in Settings runs a one-shot `healthCheck()` against the selected provider.

## Folder access and the non-sandbox choice

Yakamoz can attach a **folder workspace** to a conversation, which jails a set of read-only
filesystem tools (`cat`/`ls`/`find`/`search_files`/`grep`/`change_directory`) to that folder.
To keep folder access friction-free for a local dev tool, **the app is not sandboxed**. A
security-scoped bookmark is still captured when a folder is attached so the path survives
relaunches. If you harden this into a sandboxed build, you must resolve and `startAccessing`
those bookmarks before tool use.

## Terminal workspaces and the unjailed-shell tradeoff

A folder workspace can also spin up a **terminal workspace** (**Workspaces ▸ New Terminal…**
in the conversation toolbar, or **Create Terminal Here** on an attached folder): a persistent, PTY-backed shell the agent drives through five tools (`terminal_run` plus
`terminal_read`/`terminal_send_input`/`terminal_interrupt`/`terminal_wait`). The shell is a real
login shell rooted at the folder, and is **not confined** to that folder — it can `cd` anywhere
the user can. This is inherent to offering a usable shell and is **accepted deliberately**,
consistent with Yakamoz being a non-sandboxed, single-user local dev/showcase app.

It is mitigated by a **per-command user permission prompt**: every `terminal_run` is gated by a
default-deny approval (`TerminalCommandApproving` / `MainActorApprover`) surfaced as an in-chat
banner — Approve, Deny, or "Allow for this terminal" (per-terminal opt-out of further prompts).
If no approver is wired, every command is denied, so the backend is never an un-gated
arbitrary-exec primitive. Sessions are kept alive across timeline switches and are torn down when
the terminal is detached, when its conversation is deleted, and on app quit; **live shell state
does not survive relaunch** (only the attachment does).
Do not copy this unconfined-shell pattern into anything that requires real isolation.

## Where data is stored

On a normal (non-sandboxed) run the SwiftData database lives under the user's
`~/Library/Application Support/` directory. The app creates its storage directory if needed
and reports the resolved path if the persistent container fails to open. Tests use in-memory
or temporary `ModelContainer`s and do not touch this location.

## The inspector — five tabs

Open with the toolbar's inspector button or **⌘I**. The inspector is glass only
([ADR 0003](docs/adr/0003-inspector-is-glass.md)): it follows the latest assistant turn, or
the turn whose reply you click (its **Latest** button resumes following), in five tabs:

1. **Prompt** — the assembled section tree (role, priority, compression, cache policy,
   estimated tokens, and per-section compression outcome).
2. **Sent** — the exact `LLMMessage` array sent to the provider, plus a pretty-printed,
   selectable JSON view.
3. **Journal** — the turn's `PromptJournal` evolution: changed/added/removed semi-stable
   sections, stable-prefix count, and whether compaction ran.
4. **Response** — reconstructed text/thinking, model, finish reason, and token usage.
5. **Tools** — every tool call in the turn, with status, output/error, and elapsed time.

Conversation setup lives in the toolbar, where each menu shows its current state:
**Operator**, **Workspaces** (attach folders or terminals, attach from or manage the library),
**Tools** (per-group toggles and Automatic Titles & Sections), and the **model** menu, which is
app-wide. Operator profile and vault open in a separate operator window (**Edit Operator…**).
See [docs/design/interaction-paradigm.md](docs/design/interaction-paradigm.md).

Keyboard: **⌘1…⌘5** jump directly to an inspector tab (opening the inspector if closed).

## Exact-vs-projected data boundary

The inspector distinguishes **what actually happened** from **a derived view of it**:

- **Exact / captured:** the Sent tab's `LLMMessage` payloads, the Journal diff, and the
  persisted `ResponseDTO` (reconstructed text, model, finish reason, token usage, and the
  turn's **tool traces**) are recorded by `SwiftDataTurnInspector` and survive relaunch.
- **Projected:** the Prompt tab's section tree and compression summary are *projections* of
  the rendered prompt (`InspectionSectionDTO`, built with `String(describing:)` for the
  non-`Codable` trait enums) — faithful, but a presentation shape, not the live IR.

### Tool-trace persistence

Tool traces are persisted on the turn's `ResponseDTO.tools` (as `ToolTraceDTO`s). A reloaded
conversation reads historical tool calls from disk; the **in-flight** turn falls back to the
live, in-memory `ChatTurnState` until its response is persisted. Because a single user send
can drive several engine LLM round-trips (one per tool loop), the final response and traces
are attached to the engine's **last** inspection turn for the conversation.

## No live calls in tests

The test suite never touches the network. `YakamozRuntime` exposes an `llmServiceFactory`
seam; tests inject `PKTestSupport.MockLLMService` and drive completion through scripted
stream continuations (no `Task.sleep`-based timing). The end-to-end
`InspectableChatIntegrationTests` runs a full user → tool call → tool result → assistant
response turn through a real `PositronicKit` stack on an in-memory `ModelContainer`, then
reopens the conversation from a fresh `SwiftDataTurnInspector` to prove everything round-trips
from disk.

## Keyboard shortcuts

| Shortcut | Action                         |
| -------- | ------------------------------ |
| ⌘N       | New conversation               |
| ⌘I       | Toggle the inspector           |
| ⌘1 … ⌘5  | Select an inspector tab        |
| ↩        | Send (⇧↩ inserts a newline)    |

The composer regains focus after each send.

## Out of scope

The following PositronicKit capabilities are intentionally **out of scope** for Yakamoz's
showcase build and are not wired up: the embeddings / vector-recall pipeline (semantic
memory, embedding-backed context gathering) and the broader multi-stage retrieval cluster.
The runtime composes without them so the inspector story stays focused on prompt assembly,
sending, journaling, response, tools, and workspaces.

If/when an embeddings pipeline lands, any Yakamoz document/note/workspace ingestion must
apply `EmbeddingInputBudget.default` before calling local embeddings: 64 texts per batch,
64 KiB per text, and 256 KiB total per batch. Larger inputs should be chunked within that
budget or rejected before invoking PositronicKit.

## Architecture boundary

The **app target** (`Sources/Yakamoz`) imports only `SwiftUI`, `SwiftData`,
`YakamozCore`, and `YakamozNetwork`. It never names a `PositronicKit`/`PKContracts` type
directly — boundary mirror types (e.g. `AppHealthStatus`, `UICoordinator`) live in the
app/core so the optimized test build's linker never needs the unembedded framework
metadata. All shared runtime logic lives in `YakamozCore` (which links PositronicKit),
`YakamozNetwork` (which links `GnosticClient` and `GnosticProtocol`), or upstream in `PositronicKit` itself.

**Gnostic boundary** (ADR 0002): the Gnostic consumer client lives in `YakamozNetwork`,
which depends on `YakamozCore` one-way. Neither the app target nor `YakamozCore` names a
Gnostic type; `Sources/YakamozNetwork/Transport/LiveGnosticClientTransport.swift` is the
only file under `Sources/` that imports a Gnostic module.
`LiveGnosticClientTransportMappingTests.swift` is the only test file that imports one, to
build catalog fixtures.

**Pins:** Yakamoz pins PositronicKit `7.0.0-rc.3` and Gnostic commit
`b4c7aa533f24b8397414b3f1415d0a0d553522d0` (protocol major 3), because Gnostic 0.5.0 is
unreleased (ADR 0004, #42). That commit requires exactly that PositronicKit version, so the
two pins move together. Objects from any other protocol major stay listed, marked
incompatible, with the reason shown.

**Your own Node:** run the Gnostic version that Yakamoz pins, because Gnostic can change its
wire names without a new protocol major. Yakamoz connects over MQTT only. Later Gnostic
versions use Zenoh for new Nodes by default; set such a Node to MQTT with
`gnostic config broker set --transport mqtt`.

## License

Yakamoz is released under the Apache License, Version 2.0. See [`LICENSE`](LICENSE).
