# Part 2: Fleet, Errands, chat, notify, and iPhone

Author: Gemini Neon. Covers scenarios S4, S6, S7, forks and handovers, and the iPhone app. Paths use
`A:` for `an Axoloty checkout`, `G:` for `a Gnostic checkout`, and `Y:` for this
repository. Labels match the canonical table in Part 1 (`D08a`).

## 1. S4: Composing across machines without moving

A Timeline has one **holder** (the Node keeping its journal), one **Executor** (a Runtime instance on
any Node), one starting **Folder** on the Executor's machine, and any number of attached **Workspaces**
on any Node (`B01` to `B03`, `G02`). Opening a Timeline follows it; pressing **Send** interacts with
it. Neither moves custody (`B04`).

### Creating a composed Timeline

1. **Person sees and presses.** On `laptop` (a pure Yakamoz client, `Y:docs/adr/0004-yakamoz-is-a-gnostic-client.md`),
   press `⌘N`. The **New Timeline** sheet (`Y:Sources/Yakamoz/Views/NewTimelineSheet.swift:12-66`)
   replaces today's single `Runtime` picker with five controls (`B09`, `B10`):
   - **Title:** `Investigate framing latency`
   - **Executor:** `Claude · tower (model: Anthropic)` (shows declared tier and model data destination, `C-04`)
   - **Folder:** `/srv/gnostic` (on `tower`, loaded from `projectRoots`, `G:Sources/GnosticClient/GnosticTimelineClient.swift:89-99`)
   - **Workspaces:** `+ Add` -> `repo-gnostic · mini (read only)`, `instrument · bench (read only)`
   - **Held by:** defaults to `tower (same as Executor)`; user changes it to `mini` so the history stays on an always-on Ground host. On an older machine without `G02`, **Held by** is locked to the Executor's machine with caption `"Older machine: history stays on Executor's machine."` (`B09`, `B20`).
   - **Reach:** `My machines` (default on Mac; `Only on this machine` disables cross-machine Executors and Workspaces; `May leave to chat` allows opt-in chat answers, `C-41`, `D18`).
   Press **Create**.
2. **What each machine does.**
   - `laptop` generates an `operationID` (`C-05`) and calls `timeline.create(operationID, title, executorRef: tower/Claude, folder: /srv/gnostic, workspaceRefs, reach: .fleet)` on `mini` (extending `G:Sources/GnosticClient/GnosticTimelineClient.swift:62-79`, which today requires `runtimeInstanceID` to live on the addressed provider).
   - `mini` checks `operationID` against its durable operation ledger (`G05`), journals `timelineCreated(custodyTerm: 1, compositionGen: 1, executorRef: tower/Claude, reach: .fleet)`, and sends `executor.bind(timelineID, term: 1, gen: 1, folder: /srv/gnostic)` to `tower` (`G02`, `G04`).
   - `tower` validates `/srv/gnostic` inside its operator-allowed roots, opens a new ACP Session, and returns `sessionID`.
   - `mini` journals `sessionBound` and each `workspaceAttached`, then answers `laptop` with `TimelineStatus`. On cold restart later, `mini` restores every active held Timeline and its attachment intents even if `tower` is remote or offline (`A-new-2`, fixing `G:Sources/GnosticCore/Runtime/NodeRegistry.swift:162-177`).
   - Nothing moves: `mini` stores the journal and intents, `tower` keeps the live ACP Session, `bench` keeps `instrument`, and `laptop` stores nothing on disk.
3. **Running a Turn across three machines.** User types `"Measure p99 on main"` and presses **Send**.
   - `laptop` calls `turn.submit(timelineID, clientTurnID, prompt)` on `mini` (`C-06`). `mini` checks `custodyTerm` and `compositionGen` (`G04`), journals `turnAdmitted`, and returns a receipt immediately; Yakamoz shows `"Accepted · waiting for Executor"` (`D15`).
   - `mini` calls `executor.start(timelineID, term: 1, gen: 1, clientTurnID, prompt)` on `tower` (`G02`, sized under the Turn payload budget `N-new-2`). `tower` checks its per-Executor `maxConcurrentTurns` (`G13`), journals the attempt, prompts Claude, and confirms admission; Yakamoz transitions to `"Working"` (`D15`).
   - When Claude invokes `instrument.sample`, `tower` sends `tool.request` through `mini` (the holder), not directly to `bench` (`A-new-3`). `mini` verifies `term`, `gen`, active Turn, and attachment, then invokes `bench`'s `MultiplexedWorkspaceProvider`, which independently checks `mini` as current holder (`G:Sources/GnosticCore/Runtime/NodeRuntime.swift:455-478`) and verifies any signed `permission.decide` receipt (`G12`, `C-43`). Both `tool.request` and `workspace.invoke` return an immediate receipt with an `effectID` (`D20`); results return via Channel hint and `workspace.status(effectID)` under a default 60 s execution deadline after admission (or the approval deadline while waiting), with no automatic repeat. File reads (`G11`) and writes (`D10`) share the 16 KiB raw (32,768 B value / 36,864 B event) budget, staging larger writes in pages.
   - `tower` publishes `Channel` wake hints (`A:Source/Runtime/AxolotyRuntimeOperations.swift:11`); `mini` reads ordered update pages from `tower` (targeting 65,536 B per page, allowing one larger update its own page up to 520,192 B and digest-bound byte pages above that, `D16b`), journals every ACP update, and streams them to `laptop`.

### Opening existing work and reverse lookup

Clicking any Timeline in the sidebar opens its transcript (`B04`). The composition bar under the title reads:
`Held by mini · Claude on tower · Folder: /srv/gnostic (tower) · + repo-gnostic (mini, read only), instrument (bench, read only)`.
Clicking any segment changes only that part (`B01`). In **Network (`⌘0`)**, a segmented switch **Machines | Executors | Workspaces** (`B11`) lists every Timeline using a given Executor or Workspace, grouped by declared tier with literal states `Looking up`, `Silent`, and `Offline` (`C-33`).

### S4 failure states and exact screen text

| Failure | Screen text and controls |
|---|---|
| Create reply lost | `"Checking…"` (replaces `NewTimelineSheet.swift:59`'s duplicate warning; queries `operationID` on `mini` via `G05`, never creates a second Timeline, `D15`). |
| `tower` at Turn limit (`G13`) | `"Refused · Claude on tower is busy (4 of 4: Plan, Audit, Docs, Bench). Nothing was queued."` Draft stays; offers **Try Again** and **Change Executor…** (`B13`, `D08a`, `D15`; names only Timelines visible to the viewer). |
| `tower` declines bind after Create | `"Created on mini. Claude on tower declined: folder not allowed."` with **Change Executor…** (`B06`, `D08a`). |
| `bench` offline (`D05`) | `"On hold · no contact with bench since 14:02. Missing: instrument."` Draft stays and **Send** is off. **Mend…** offers *Keep and wait*, *Replace with…*, and *Detach*. An already-running Turn continues and its calls to `instrument` fail. |
| `mini` (holder) disappears | `"Holder unavailable. Last seen at Turn 8."` **Send** and **Mend…** disabled; **Wait** active; **Fork from Copy…** enabled only if an explicitly placed copy under `C05b` exists on a reachable machine (`A-new-1`, `D08a`). |

## 2. S6: Subagents, Errands, forks, and handovers

Errands remain an optional inline layer (`B14`, `C-01`). Forks and Converge work independently without opening an Errand (`B15`, `G23`).

### Opening and running a multi-seat Errand

1. **Person sees and presses.** At Turn 14 of `Plan` (held by `mini`), press `⌥⌘↩` (**Ask Another Executor…**). The composer sheet collects offers with one `AxolotyRuntime.collect` query (`C-03`, `C-44`, `A:Source/Runtime/AxolotyRuntimeScopeCalls.swift:178`) diffed against `NetworkCatalog`:
   - `◉ tower · Codex (has commit, 1/4 Turns, model: OpenAI)`
   - `◉ mini · Claude (idle, model: Anthropic)`
   - `- nas · declines: does not have this repository`
   - `? laptop · visible, no reply`
   If any reply dropped or truncated, the header says `"Incomplete offer list: one reply may be lost"` (`C-44`). A warning above **Send** states: `"Every machine on this namespace can read this brief."` (`C-45`, `G:Sources/GnosticCore/Compatibility/AxolotyCompatibility.swift:327-330`).
   User selects two live seats (`Codex @ tower` with `repo-gnostic` on `mini`, and `Claude @ mini`), adds a third seat filled by an existing finished Turn (`Trace · mini, Turn 6`, `C-09`), sets `May: read only (asked, not enforced for its shell)` and `Limit: 30 min · cannot open Errands` (`C-07`), and presses **Send**.
2. **What each machine does.**
   - `mini` (keeper of `Plan`) journals `errandOpened(errandID, revision: 1, seats, allowance)` (`C-02`, `C-39`).
   - For each live seat, the seat's Timeline defaults its holder to its Executor's machine (`B10`, while still allowing any composition via `G02`). `mini` calls idempotent `timeline.create` + `turn.submit` (`C-05`, `C-06`) carrying `ReadGrant(throughAnchor: 14)` (`G22`).
   - Workers run independently, send `Channel` wake hints on finish, and `mini` reads and journals each `Result` with its verified `JournalPosition` (`C-11`).
3. **Inline Errand card and selection.** Inside `Plan`, one **Errand card** (`C-32`) folds seat Timelines out of the sidebar (approvals still surface in Attention and the sidebar) and toggles `[List | Lanes]` (`C-34`):
   - `✓ Codex · tower · Done: use a 4-byte length prefix [Open Beside] [Use in Plan]`
   - `✋ Claude · mini · Waits for you: swift test (complete) [Review]`
   - `↩ Trace · mini, Turn 6 · Existing Turn: p99 rose 8 ms -> 17 ms [Open Beside] [Use in Plan]`
   Pressing **Use in Plan** commits selection on `mini` against `(errandRevision, destinationHead, spanID)` (`C-39`) and quotes the answer into the composer without sending (`C-10`). If `Plan` advanced to Turn 15 meanwhile, Yakamoz shows `"Plan moved from Turn 14 to 15. Review change before confirming."`

### Seat on hold, Errands during Take Over, forks, and handovers

- **Seat on hold (`B14`, `D14`):** Other seats and `Plan` continue normally when one seat loses contact, and what the person can do depends on who holds the seat Timeline:
  - If `tower` holds the seat Timeline (the `B10` default) and disappears: show `"Seat holder unavailable · may still be working."`, disable **Mend Seat…**, offer **Wait** and (only with a copy placed under `C05b`) **Fork from Copy…**; **Stop** records a request at the keeper and stays unconfirmed until `tower` answers (`D14`).
  - If `mini` holds the seat Timeline and only its remote Executor (`tower`) is missing: **Mend Seat…** opens the ordinary Mend sheet (`C01a`), where *Wait for its result* is preselected and closing as `"Result not known"` warns that changes already started can still happen and repeating the request may change things twice (`D04`, `D08a`), never auto-re-inserting the prompt. Write locks and unresolved file mutations follow Part 3 §3.6 (the old attempt's rights are retired and conflicting writes remain blocked until the Workspace owner confirms retirement and drains admitted effects). A late answer appears under its seat as `"Late result from tower, not used"` with **View** and **Quote** (`B08`, `D08a`).
- **Errand moves with Take Over (`C06a`):** Because an Errand lives in its opening Timeline's journal, taking `Plan` over from `laptop` to `mini` (`G01`) moves keeper custody to `mini` at `term + 1`. Workers resolve `Plan`'s new holder and report results to `mini` instead of stranding on a sleeping laptop.
- **Independent Fork and Bring Back (`B15`, `G23`, `D08a`):** Right-click Turn 14 -> **Fork from Here…** opens a sheet picking `Executor`, `Folder`, `Held by`, and `Read access` (`Link only` or `Read through Turn 14`, `G22`). On a Git-backed Project, a writing fork gets its own Git worktree (`C-14`, `G10`). Creating the fork writes `timelineForked(operationID, sourceAnchor: Plan@T14)` with no keeper and no seat (`C-15`). Later, **Bring Back to "Plan"…** records verified `TimelineLink`s and opens an editable synthesis draft (`C-10`, `D08a`). While `Plan`'s holder is away, **Fork from Copy…** works **only** from a fixed read-only copy explicitly placed on a reachable machine via **Put a Copy on…** (`C05b`, `D08a`); a transfer staging copy, retained journal, or transcript never permits an offline fork.
- **Take Over vs. fallback handover (`B05`, `G01`, `D11`, `D13`, `D19`):** Clicking `Held by phone` -> **Take Over…** previews what moves (`Timeline + 14 Turns + open Errands`) and what stays (`Executor + Folder on phone`). `timeline.move` refuses any Timeline whose reach is `this Node` (`D11`). When the Timeline is idle and already shared (`reach: fleet`), an enrolled Mac executes Take Over in one click without a second tap on the phone (`N-new-3`), copying the journal in resumable 64 KiB byte pages (`O-new-4`, showing `"Copying 2.1 of 5.0 MB"`). After Take Over, the former holder's retained copy never displaces the new holder in Workspace authorization (`D13`). Before Build Step 5 (`G02` remote Executor), the **Take Over…** sheet offers picking a local Executor and Folder on the new holder (applied in one recorded step after the move) or keeping the remote Executor on hold until mended (`D01`, `D19`). If a Node lacks `G01`, the button relabels to **Continue in a New Timeline…** (`B05`, `B20`, Council 1 `C-16`/`C-46`).

## 3. S7: Chat gateways (Telegram, Discord) and `notify`

### `gnostic-chat` architecture and pairing

`gnostic-chat` runs as a separate outer client process on an always-on Ground host (`mini`), using `GnosticConsumerSession` (`G:Sources/GnosticClient/GnosticConsumerSession.swift:355-425`) to obtain Turn, Timeline, and Workspace clients without hosting a Node (`C-22`). It connects outward only: Telegram first via `getUpdates` long polling and `answerCallbackQuery`, Discord second via Gateway interactions with a 3-second defer (`C-22`). It runs under its own OS user so ACP Runtime shells cannot read bot tokens or its enrolled signing key (`C-17`). It stores only account pairings, topic/thread bindings, and command receipts, never Timeline history.

- **Pairing (`C-37`):** In Yakamoz **Settings -> Reach me -> Pair Telegram…** (or **Pair Discord…**), Yakamoz shows a one-time 8-character code and rights checkboxes (`Read`, `Reply`, `Start`, `Approve`; `Approve` is off by default). User sends `/pair <code>` in a private bot DM; `gnostic-chat` verifies the code, stores the immutable numeric platform user ID and private chat/guild ID, enrolls its client key with those rights, and ignores all other users, bots, and forwarded messages.
- **Binding and reach (`C-23`, `C-41`):** One Telegram forum topic or Discord thread binds 1-to-1 to a Timeline. Timelines with reach `this Node` (`Only on this machine`) cannot be bound; `fleet` (`My machines`) Timelines allow signals only; `may leave` (`May leave to chat`) Timelines allow opt-in answers. By default, a binding exports only an **opaque alias and state** (`amber-7 · Working`); title, machine name, and answers are each opt-in (`C-23`). The holder Node rechecks binding, reach, account rights, and `custodyTerm` on every action (`C-22`, `G20`).

### Both directions in chat

| Person action | Chat text and backend flow |
|---|---|
| Read | One status card edited every 1.5 to 2 s: `"amber-7 · Accepted · waiting for Executor"` then `"amber-7 · Working 2 min"` (`D15`). Answers (if opted in) truncate at 4,000 chars with `"Open in Yakamoz"`. |
| Reply | Text in topic calls `turn.submit(clientTurnID: "<platform>:<chat>:<msgID>")` (`C-06`). Before dispatch on local error: `"Not sent"`; lost reply after dispatch: `"Checking…"`; busy refusal: `"Refused · amber-7 is busy. Nothing was queued."` (`C-42`, `D15`). |
| Start / Fork / Mend | `/new`, `/errand`, `/fork`, and `/mend` work only from Yakamoz-configured presets and require tapping **Confirm** (`C02+`). No preset replies `"Set a preset in Yakamoz first."` Take Over is unavailable in chat (`"Take Over is available only in Yakamoz."`). |
| Approve | Card shows `"amber-7 · Waits for you"` with **Deny** and **Review**. Tapping **Review** fetches full details (`C-20`) and shows **Allow** (`D08a`) only if the request is marked complete, disclosable under reach, and the account has `Approve` right; otherwise `"Review in Yakamoz."` Tapping **Allow** or **Deny** sends signed `Call` `permission.decide` (`C-17`, `C-43`, `G12`), shows `"Answer sent"` until receipt returns, then updates to `"Allowed"`, `"Denied"`, `"Already answered"` (`D08a`), or `"Expired"`. |

### Take Over, On hold, and away failures in chat

- **Take Over (`C07a`):** Because Take Over preserves the Timeline ID and journaled `reach`, an active chat binding follows the new holder at `term + 1` automatically (rechecking `G20` generation). Only widening `reach` requires fresh consent; a Fork always starts unbound.
- **On hold:** Status card updates to `"amber-7 · On hold: a part is missing"` with **Mend…** (if preset exists) and **Tell Me When Back**. Typing a reply answers `"Not sent. amber-7 is on hold."`
- **Holder away / Gateway restart:** Away holder answers `"Not sent. Holder is away."` before dispatch (or `"Checking…"` if contact dropped after dispatch, `D15`) and disables approval buttons (`C-42`). After a Gateway outage, `gnostic-chat` reconciles bound cards from `timeline.status` and durable operation lookup (`G05`, not evictable `AscendantTurnUpdateStore` replay alone, `G:Sources/GnosticCore/Runtime/AscendantTurnUpdateStore.swift:1059-1066`), discards expired buttons, and asks `"Sent 3 h ago. Run it?"` before running messages older than 10 minutes.

### Phone alerts via `notify`

The current **holder Node** runs `notify [-p min|low|default|high|urgent] [-t title] [-c click-url]` directly without a shell, passing message text on stdin (`C-24`). Nodes without `notify` (including iPhone) relay to one named **watcher** (`mini`), which also reports lost Nodes (`C-24`). The holder claims each `eventID` durably before launching `notify` and carries those claims across Take Over (`G21`); an ambiguous crash never falls back to the watcher, and Attention stays authoritative. No prompt, command, or secret ever enters `notify`. Titles use the Timeline's chat alias rule (`amber-7`). `-c` carries the bound chat topic URL (actionable on phone) or `yakamoz://timeline/<id>` on Mac (navigation only, access rechecked, `C-36`).

| Event | Priority | Emitter |
|---|---|---|
| Approval open >15 s, or active Turn on hold with pending approval | `high` (`C02b`) | Holder (or watcher relay) |
| Active Turn on hold >60 s (debounces brief iPhone locks; deduplicated with approval trigger) | `high` (`C02b`) | Holder (or watcher relay) |
| Errand done/failed, long direct Turn (>10 min) ended, Node lost with work | `default` | Holder / Watcher |
| No Errand taker after 10 min, late result arrived | `low` | Holder |

## 4. The iPhone app

### Platform constraints verified in code

- **No CLI subprocesses:** `G:Sources/GnosticACPRuntime/ACPAscendantBackend.swift:1030-1046` spawns `Foundation.Process()` via `/usr/bin/perl`. `Process` does not exist on iOS, so Codex CLI cannot run on iPhone.
- **Transport:** `G:Package.swift:72` and `A:Packages/AxolotyZenoh/Package.swift:10` exclude iOS from `AxolotyZenoh`. iPhone therefore uses `AxolotyMQTT` (`A:Package.swift:10-13`, `A:docs/SUPPORT_MATRIX.md:107`), where keepalive is 30 s (`A:Packages/AxolotyMQTT/Sources/AxolotyMQTT/RuntimeMQTTClient.swift:136`) and brokers detect silent loss in ~45 s.
- **No Notes SDK and bounded background time:** iOS exposes app containers and Files (`UIDocumentPickerViewController`) plus EventKit/Photos, but no Apple Notes API. iOS suspends apps shortly after lock/background (~30 s typical background task, no guaranteed bound).
- **On-device model window:** Apple's `SystemLanguageModel` (`LanguageModelSession`) has a 4,096-token context window on current iOS 26 devices (8,192 on newer hardware), which one large Mac folder can fill.

### App architecture, Executors, and Workspace

Yakamoz for iPhone embeds a **foreground iOS Node** (`G08`) that starts standalone with no broker (`G06`, lifting `G:Sources/GnosticCore/Runtime/NodeRuntimeHost.swift:136`), stores its Timeline journals in the app container, and joins a fleet only when told to (`C04`). New Timelines made on iPhone start as `"Only on this iPhone"` (`D18`). Its local **iPhone Workspace** exposes only an app-owned folder and user-picked Files folders (no shell, never full device access).

Its in-process Executor adapter (`G07`) offers two clearly labeled choices (`B17`, `O-new-3`, `D09`):

| Executor | Sends data to | Requirements and limits |
|---|---|---|
| **OpenAI API · iPhone** (preselected once key saved) | OpenAI over HTTPS | User API key in iOS Keychain; shows `"Sends messages and file contents to OpenAI · API charges apply"` before first use. Compact bar shows `"Held on iPhone · OpenAI API"`. |
| **Apple on-device · iPhone** | Nobody (offline) | Supported iPhone with Apple Intelligence enabled; short conversations (~4K tokens). Compact bar shows `"All on this iPhone"`. |

Changing availability never switches an existing Timeline's Executor (`D09`). First-run banner: `"Codex CLI can't run on iPhone. Built-in Executors can chat and use folders you pick. They have no shell."` If neither Executor is configured or available, **New Timeline** offers **Choose a Computer…** (when connected) or **Save Draft** (`B17`).

### Pairing, dual-network hosts, and graceful lock/background

1. **Joining the Mac (`B19`, `O-new-2`, `A-new-4`, `D02`, `D07`, `D12`, `D17`, `D18`):** On Mac, **Network -> Pair iPhone…** checks the transport first:
   - If the Mac can reach a configured MQTT broker (either as an MQTT-only fleet or as a dual-network Node joining both Zenoh and local MQTT **as itself** without forwarding traffic between networks, `D07`), Yakamoz shows a QR code / 6-digit code with broker address, namespace, and one-time pairing challenge. A dual-network Mac Node advertises only its own identity, Workspaces, and held Timelines on each transport and checks rights and reach per network (`D07`).
   - If the Mac uses only Zenoh: `"iPhone can't join a Zenoh network. The machines that work with it must use the same MQTT broker."` with **Open Network Settings…** and **Stay Local**, never switching the fleet automatically (`O-new-2`, `D02`).
   - If no MQTT broker is configured: `"No MQTT broker is configured. Set up a broker reachable by both devices in Network Settings."` with **Open Network Settings…** (`D12`).
   - On iPhone, scanning or confirming the code opens **Share with Mac** (`A-new-4`, `D17`, `D18`) listing every `"Only on this iPhone"` Timeline (ticked ones change to `"My machines"`, unticked stay local; later iPhone Timelines stay local until shared via **Share…**), the Executor, and selectable required folders with `"Messages and earlier answers may already contain text from these files. Uncheck the folder to withhold new file access; remote work stays on hold until you share, replace, or detach it"`, plus `"Other machines on this namespace can read transmitted text"` (`C-45`), with **Stay Local** and **Share**. Accepting enrolls the iPhone key and attaches the running local Node to the fleet without restarting open Timelines (`C04`).
2. **While Mac uses the iPhone Executor (`O-new-1`):** The iPhone app disables idle sleep and shows `"MacBook is using OpenAI API on this iPhone. Keep Yakamoz open."`
3. **Lock or background goodbye (`O-new-1`, `D21`):** On `scenePhase == .background`, the iPhone Node stops admitting new Turns, requests an iOS background task if a Turn is running (`"Finishing Turn 5…"`), and publishes `node.leaving` listing the Turns that still run (`D21`). For those Timelines, Mac shows `"iPhone is closing. Finishing Turn 5…"` with **Send** off and no **Mend…**; if the answer arrives, Mac stores it and then shows **On hold**; if contact ends first, **On hold** shows `"Turn 5 was running there. Result not known."` (`D08a`, `D21`). Timelines with no running Turn show `"On hold · Yakamoz on iPhone was closed or locked"` at once.

## 5. Checked APIs

`G:Sources/GnosticClient/GnosticTimelineClient.swift:62-99` (`create`, `projectRoots`), `G:Sources/GnosticClient/GnosticConsumerSession.swift:355-425` (`turnClient`, `workspaceClient`, `timelineClient`), `G:Sources/GnosticCore/Runtime/NodeRuntime.swift:455-478` (`authorizesWorkspace`), `G:Sources/GnosticCore/Runtime/NodeRegistry.swift:162-177` (cold-start filter), `G:Sources/GnosticCore/Runtime/NodeRuntimeHost.swift:136` (broker startup wait), `G:Sources/GnosticCore/Runtime/AscendantTurnUpdateStore.swift:1036-1066` (large-update page and replay eviction), `G:Sources/GnosticCore/Runtime/AxolotyNetworkWorkspaceInvoker.swift:38` (5 s timeout), `G:Sources/GnosticCore/Compatibility/AxolotyCompatibility.swift:327-330` (namespace-wide Call decode), `G:Sources/GnosticCore/Compatibility/AxolotyPayloadCodec.swift:17-25` (2,048 B Call cap), `G:Sources/GnosticACPRuntime/ACPAscendantBackend.swift:1030-1046` (`Process()` + Perl), `G:Sources/GnosticACPRuntime/WorkspaceMCPGateway.swift:161-169` (`-32003` unavailable), `A:Packages/AxolotyMQTT/Sources/AxolotyMQTT/RuntimeMQTTClient.swift:136` (30 s keepalive), `A:Source/Runtime/AxolotyRuntimeScopeCalls.swift:178` (`collect`), `Y:Sources/Yakamoz/Views/NewTimelineSheet.swift:12-66`, `Y:Sources/Yakamoz/Views/NetworkAttentionView.swift:146-147` (`Allow`/`Deny`).
