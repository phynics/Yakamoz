# Yakamoz UI direction

Status: active design direction. The roadmap and the issues are in
[#72](https://github.com/phynics/Yakamoz/issues/72). (Replaces [interaction-paradigm.md](interaction-paradigm.md),
which was superseded by [ADR 0005](../adr/0005-remove-local-chat.md)).

Yakamoz is a native macOS 26 (Tahoe) Gnostic client ([ADR 0004](../adr/0004-yakamoz-is-a-gnostic-client.md)).
It discovers Nodes, Runtimes, Timelines, and Network workspaces on an Axoloty network, runs
asynchronous Turns across those Nodes, and stores no network content locally.

## 1. Why the current UI needs a new direction

An audit of the current SwiftUI views (`Sources/Yakamoz`), the pinned `GnosticClient` contract,
and the `make snapshots` captures exposes six gaps:

1. **Local-chat residue in layout and copy.** The sidebar labels Timelines as "Network"
   (`NetworkSidebarSection.swift`), and the chat titlebar prefixes `"Network · "` before the
   Runtime name (`NetworkChatView.swift`). Both are leftovers from when local chat lived beside
   the network client.
2. **Nodes and Zenoh are invisible.** Gnostic's protocol already defines `GnosticTransport.zenoh`
   (router-assisted Zenoh on port `7447`, Axoloty 1 CBOR, no credentials) alongside MQTT, plus
   `NodeDiagnostics` (per-Node live Turn counts and observer drain), `RuntimeInstanceDiagnostics`,
   and Runtime ACP `initialize` capabilities and launch fingerprints. Today Yakamoz hardcodes
   MQTT, frames onboarding around "the broker", drops Runtime capabilities and fingerprints in
   `LiveGnosticClientTransport.swift`, and never surfaces Nodes as first-class objects.
3. **No multi-Timeline awareness.** Turns belong to their Node and keep running when you switch
   views. When two or three Runtimes work across Nodes at once, sidebar rows give no sign that a
   Turn is running, completed, failed, or blocked on a permission approval.
4. **Flat visual hierarchy in the primary surfaces.**
   - `NetworkTranscriptView` runs edge-to-edge with no reading-width cap; plans, thoughts, tool
     calls, answers, and notices stack with uniform spacing and weak separation.
   - `ComposerView` uses a flat `.textBackgroundColor` field that disappears into the light window
     background with no border or contrast.
   - `NetworkInspectorView` caps Diagnostics at `maxHeight: 230` (leaving dead whitespace), mixes
     network-wide wire events into a Timeline-scoped pane with no scope filter or pause control,
     and loses the events when the user opens another Timeline.
   - `NetworkRuntimeDetailView` and `NetworkWorkspaceDetailView` are read-only dead ends: you
     cannot start a Timeline from a Runtime page.
5. **Thin Mac command model.** `AppCommands.swift` exposes only `⌘N` (New Timeline) and `⌘I`
   (Toggle Inspector). Standard Mac workflows (refresh, stop Turn, quick switch, filter, rename,
   close, side-by-side comparison) are missing or trapped behind mouse-only buttons.
6. **A request for permission can vanish.** A Node waits 120 seconds for the answer. After that the
   request disappears from Yakamoz without a trace, and nothing told the user in another Timeline or
   another app about it (section 4.2).

## 2. Mac identity and principles

### Mac identity statement

- **Category:** Single-user macOS workbench and mission-control client for distributed Gnostic
  networks (Operate mode: precision, scanability, and quiet restraint over visual noise).
- **Primary workflow:** Monitor and drive several long-running remote Timelines across one or
  more Nodes, intervene quickly when a Runtime asks for permission or hits a network fault, and
  open deeper Node or wire diagnostics only when needed.
- **Native substrate:** macOS 26 SwiftUI (`NavigationSplitView`, native `.inspector`, native
  window tabs, native menus, grouped `Form` settings) with AppKit bridges only where SwiftUI
  falls short (composer key handling, multi-format pasteboard, window tabbing).
- **Intentional departures:** Timelines are remote Node-owned identities, not local files. There
  is no Save, Open Panel, or Delete Timeline command because Gnostic owns no remote delete
  operation. Closing a Timeline only drops its retained offline snapshot in Yakamoz.

### Core design principles

The six principles from `interaction-paradigm.md` stay in force, extended with three rules for
multi-Timeline Zenoh operation:

1. **Every setting has one home, next to its owner.** Transport and identity live in Settings
   (`⌘,`). Attachment lives in the composition bar. Nothing configurable lives in the
   Inspector.
2. **The Inspector is glass.** It observes Node, Runtime, Timeline, Workspace, and wire state. It
   never mutates configuration or hijacks focus when a Turn starts.
3. **Show state, not just actions.** Controls display live state ("2 Workspaces", "Zenoh · 3 Nodes",
   running indicator, pending approval count) so status is legible without clicking.
4. **Use the platform.** Native split views, native window tabs, native inspector, native menus,
   standard macOS shortcuts, and system semantic colors that respect light, dark, and high
   contrast modes.
5. **Use Gnostic's vocabulary.** Use [CONTEXT.md](../../CONTEXT.md) for the mapping from machine,
   Executor and Folder to diagnostic and code terms.
6. **Calm by default, loud only when blocked.** A running Turn is a quiet indicator; a pending
   permission request or a Lost/Refused Turn earns visual priority. A request waits only 120
   seconds, so it must also reach the user in another Timeline or another app (section 4.2).
7. **Progressive disclosure in three layers.**
   - *Layer 1 (Focus):* Transcript and composer, free of telemetry chrome.
   - *Layer 2 (Awareness):* Quiet sidebar activity badges, clean titlebar provenance, and an
     Attention page for approvals and faults of all Nodes.
   - *Layer 3 (Glass):* Network page (Machines, Executors and Workspaces) and
     the Inspector (`⌘I`) with scoped events.
8. **Transport-neutral shell, Zenoh-first UX.** Design connection setup, status, and diagnostics
   for router-assisted Zenoh first (`tcp/<host>:<port>`, namespace, no credentials), while
   keeping MQTT as a first-class compatibility carrier with credentials shown only for MQTT.
9. **Multi-Timeline without window clutter.** Support watching and comparing Timelines through
   native macOS window tabs, multiple windows, and an optional two-pane side-by-side split inside
   the main window.
10. **Never help the user approve blindly.** A request can hide what it asks for ([Gnostic#924](https://github.com/phynics/Gnostic/issues/924)),
    so the UI says that, gives context, and has no "Allow all", no shortcut for Allow, and no Allow
    in a notification.

## 3. Window anatomy and navigation model

[Timeline composition](timeline-composition.md) §§1–2 and 7 govern the chat controls
in this layout. The diagram below shows the original window. The composition bar
replaces its Workspace toolbar item. [ADR 0006](../adr/0006-timeline-hosting-by-platform.md)
describes the platform boundary. **Settings → Network** controls the client.
**Settings → This Mac** can supervise a separate installation of Gnostic for the
lifetime of the app. The two switches are independent.

```text
┌ Sidebar (240-320 pt) ─────┬ Timeline ───────────────────────── [✋ 1] [Workspaces ▾] [ⓘ] ┬ Inspector (⌘I) ───────┐
│ ● Connected               │ ┌─ One notice, only when needed ─────────────────────────┐ │ [Status | Events]     │
│                           │                                                            │                       │
│ Attention               1 │    ┌─ Centered transcript (max 740 pt) ───────────────┐    │ Session    resumable  │
│ Network           3 Nodes │    │             You: Install libfoo and rebuild.     │    │ Journal    writable   │
│                           │    │  Plan (1 of 3)                                   │    │ Node       9f27c1e0   │
│ Timelines         [+] [⟳] │    │   ✓ Find the package                             │    │ Runtime    Codex      │
│ ✋ Fix the build           │    │   ◌ Install it                                   │    │ Workspaces app        │
│    Fixture Agent          │    │   ○ Build                                        │    │                       │
│ ◌ Refactor transport 1m14 │    │  ▸ Thinking                                      │    │ ── or Events ──       │
│    Codex · 9f27c1e0       │    │  I found the package `foo`.                      │    │ [This Timeline ▾] [⏸] │
│ ● Write the notes         │    │  Approved: Search packages                       │    │ Filter… [Kinds ▾] 🗑  │
│    Claude · 41b0aa73      │    │  ┌─ ✋ The Runtime waits for you ──────────────┐  │    │ channel  turn.update  │
│   Audit permissions       │    │  │ Run: brew install foo                      │  │    │ call     timeline.run │
│    Claude · 41b0aa73      │    │  │                          [Deny]  [Allow]   │  │    │                       │
│                           │    │  └────────────────────────────────────────────┘  │    │ Payload (JSON)        │
│ [Filter Timelines…    ⌘F] │    └──────────────────────────────────────────────────┘    │                       │
│                           │ ┌─ Composer ────────────────────────────────────────[■]─┐  │                       │
└───────────────────────────┴────────────────────────────────────────────────────────────┴───────────────────────┘
```

**Open Beside** in the context menu of a Timeline opens a second pane ([#86](https://github.com/phynics/Yakamoz/issues/86)). A click in the
sidebar always changes the first pane, and Open Beside always changes the second. Each pane has its
title, composition bar, transcript and composer. The toolbar and the Inspector exist once
in the window and act on the pane that the user used last. The same Timeline is never in both panes.
A pane is at least 360 pt wide. More than two Timelines use macOS tabs or windows.

## 4. Detailed surface specifications

### 4.1 Sidebar

The sidebar holds the connection, two pages and the Timelines. Runtimes and Workspaces are on the
Network page ([#83](https://github.com/phynics/Yakamoz/issues/83)), because the user works with Timelines and looks at the others rarely.

1. **Connection.** A symbol and a word: `Connected`, `Reconnecting…`, `Off`. The tooltip has the
   endpoint and the namespace. While the connection is off or failed, the row offers Settings and
   Retry.
2. **Attention.** Shows a count only when something waits for the user.
3. **Network.** Shows the number of Nodes, and a warning symbol when a Runtime or a Workspace failed,
   is quarantined or is limited.
4. **Timelines**, in alphabetical order. There is no order by activity, because
   `TimelineSnapshot.updatedAt` does not change when a Turn runs. The View menu can group them by
   Node. A Node has no name in the protocol, so a group shows the start of the Node ID and the names
   of its Runtimes. [Gnostic#925](https://github.com/phynics/Gnostic/issues/925) asks for a name.
5. **Filter** (`⌘F`), by title, Runtime name and Node ID. It also finds Runtimes and Workspaces and
   opens them on the Network page.

A Timeline row has one symbol, two lines of text, and at most one thing at its end. Line 1 is the
title. Line 2 names the holder. Show “On hold” instead of elapsed time when a required
part is unavailable. Keep a pending approval visible when the holder can still answer.
The first state that applies wins. A completion counts as seen when the end of the answer
appears in the front window while Yakamoz is active. Each missed decision has its own
visibility check. Opening an earlier Turn leaves newer results unread.

| | State | When | Symbol | At the end of the row |
|---|---|---|---|---|
| 1 | Incompatible | Another protocol major | `xmark.octagon.fill`, red | |
| 2 | Offline | The Node or the connection is gone | `wifi.slash`, gray, with a dimmed title | |
| 3 | Waits for approval | The Turn runs and has a pending request | `hand.raised.fill`, orange. After an answer `hand.raised`, gray | |
| 4 | Needs attention | The newest Turn is refused, lost or failed, or one of its requests ended without a decision | `exclamationmark.triangle.fill`, red, or orange for the request | Elapsed time, if the Turn still runs |
| 5 | Running | The newest Turn runs | Small progress indicator. With Reduce Motion `ellipsis.circle` | Elapsed time |
| 6 | Limited | The Timeline is live, but its Runtime is missing or failed | `exclamationmark.circle.fill`, orange | |
| 7 | Finished | The Turn ended while the user did not see it | Small filled circle in the accent color, with a semibold title | |
| 8 | Quiet | Everything else | None | Archive box or lock |

Offline comes before the states of a Turn: a clock that runs for a Node that is gone is false, and an
answer to a request would not arrive. "Finished" is in memory only (ADR 0004).

The context menu of a Timeline has Open in New Window, Open Beside, Rename…, Copy Timeline ID and
Close. Close changes only this app and deletes nothing on the Node.

### 4.2 Approvals and the Attention page

A Node waits **120 seconds** for the answer to a request. Then the request gets the status
`unavailable`, and the Runtime is told `cancelled`. The protocol sends no deadline, and the time can
change ([Gnostic#679](https://github.com/phynics/Gnostic/issues/679)). A page that the user must open is not enough for that, so a request appears in
five places:

| Where the user is | What Yakamoz shows |
|---|---|
| In that Timeline | The card in the transcript |
| In another Timeline | The row in the sidebar, and a button with a raised hand and a count in the toolbar, also when the sidebar is closed |
| On Attention | One card for each request |
| In another app | A badge on the Dock icon, and a notification if the user turned it on |
| Back too late | "Needs attention" in the sidebar and on Attention until the decision is in view in the front window, and a line in the transcript |

**Attention page** ([#77](https://github.com/phynics/Yakamoz/issues/77)). It has up to three groups and hides an empty one: *Needs approval*,
*Needs attention* (refused, lost and failed Turns, and requests that ended without a decision) and
*Running*.

- A card shows the Timeline, the Runtime, the prompt in one line, the last 2 or 3 lines of the
  answer, the complete title of the request, and Open, Deny and Allow.
- It says "Asked 40 s ago", in steps of 10 seconds, but only when this client saw the request arrive.
  There is no countdown.
- After an answer the card stays in place and shows "Answer sent" until the Node confirms, so that no
  other card moves under the pointer. The first answer wins, and a late one gives no error.
- The user can go back to the Timeline that was open before, at the same place in the transcript.

**What a request does not show** ([Gnostic#924](https://github.com/phynics/Gnostic/issues/924)). Gnostic cuts the title after 256 bytes without a mark,
drops the command of an ACP `command` request, and sends no arguments of a Workspace tool. Until that
is solved, each card says: "Details can be missing here. Open the Timeline to see more."

**Notification** ([#92](https://github.com/phynics/Yakamoz/issues/92)). It is off at first. The user turns it on in Settings or on the Attention
page, and only then macOS asks for permission. It names the Timeline and the Runtime but not the
request, which can hold a secret. It has no Allow. A click opens the Timeline. It goes away when the
request is no longer pending. Nothing bounces, plays a sound or takes the focus.

**After a decision** ([#90](https://github.com/phynics/Yakamoz/issues/90)), one quiet line stays in the transcript: "Approved: …", "Denied: …",
"Ended without a decision: …" or "Connection lost before a decision: …". It never says who decided,
because the protocol does not tell. Allow and Deny appear only while the Turn runs.

**Turns that nobody opened** ([#78](https://github.com/phynics/Yakamoz/issues/78)). Yakamoz first knows only the Timelines that were opened since
it started, and the empty page says so. The plan is to ask each Node how many Turns run, read the
newest history entry of its Timelines when that is not 0, and use the update channel as a hint after
that. The channel decides nothing: it can drop events, and its payload is not a supported API.
[Gnostic#926](https://github.com/phynics/Gnostic/issues/926) asks for the state of a Turn in the Timeline
list, which would replace most of this.

### 4.3 Network page

The page ([#82](https://github.com/phynics/Yakamoz/issues/82), [#83](https://github.com/phynics/Yakamoz/issues/83)) shows the connection with Refresh, Reconnect and Settings, and one block
for each Node. It loads when it opens and on Refresh, and does not poll.

- [#119](https://github.com/phynics/Yakamoz/issues/119) adds **Machines**,
  **Executors** and **Workspaces**. A machine shows its ID with Copy, its
  connection status, and visible resources. Use “Busy” until Gnostic
  explicitly authorizes counts. Keep undeclared tiers unspecified.
- A resource link from the composition bar or Quick Open selects the
  matching view and opens that exact provider's disclosure. Keep listed
  Timelines when their advertisement disappears. Exclude private titles from
  these lists. Ambiguous Workspace references cannot establish an attachment.
- Treat attachment and Executor relationships as configuration. Capacity,
  current readers and writers, locks, and model destination still need
  declarations from Gnostic. Explain shared namespace visibility.
- A Runtime has **New Timeline…** and opens to its version, health, launch fingerprint and raw
  capabilities.
- A Workspace opens to its access, status, URI, tools and the Timelines that have it. It cannot be
  attached here. That has one home, the composition bar of the Timeline, which also shows the tools.
- A failed or quarantined Runtime, and cleanup failures above zero, are visible without a click.
- A Node that does not answer says so, and the others still load.
- Objects with another protocol major are listed with the reason.

### 4.4 Timeline transcript and composer (Focus surface)

This is where the user spends most of their time. Every visual choice aims for reading comfort
and unmistakable state:

1. **Titlebar and toolbar:**
   - Title: `<Timeline title>`.
   - Place the holder, Executor, Folder and attached Workspaces below the title.
     Each part has its own menu. Collapse the parts to the machine count in a
     narrow pane. Keep an external or unknown model destination visible and
     readable by VoiceOver, even when all parts are on one machine.
   - Toolbar items (left to right in trailing group):
     - **Requests** (raised hand and count, only while a request is pending).
     - **Inspector toggle** (`⌘I`).
2. **Single calm notice strip (top of detail):**
   - Collapse availability, quarantine, and transient action errors into a single prioritized
     banner (never stack three full-width orange bars above the transcript).
   - Error banners carry a dismiss button or actionable recovery button (`Try Again`, `Reconnect`,
     `Settings…`).
3. **Transcript reading column:**
   - Center the transcript column with a readable max width (`740 pt`) and balanced padding
     (`20 pt` horizontal, `24 pt` vertical) while keeping the scroll bar flush at the window's
     trailing edge.
   - Follow new replies until the reader scrolls away. **Latest** resumes following.
     Keep each pane's Back and Forward history in memory, including the loaded Turn at the
     top of the viewport. See the [Lineage plan](timeline-workbench/README.md).
4. **Distinct visual grammar per Turn block:**
   - **Turn header / User prompt:** Right-aligned bubble with subtle tinted surface and clear max
     width (`72%` of the column, never full-width). Include a subtle hover/context action to copy
     the prompt.
   - **Plan card (`NetworkPlanView`):** Soft secondary surface (`RoundedRectangle(cornerRadius: 10)`
     with hairline stroke) showing header `"Plan"` + right-aligned progress count (`1 of 3`), clear
     step icons (`checkmark.circle.fill` accent/green, animated progress/dotted accent for
     `in_progress`, muted circle for `pending`), and truncation note when `isTruncated`.
   - **Thinking (`DisclosureGroup`):** Muted collapsible row with subtle leading vertical rule when
     expanded so reasoning text never visually merges with the final answer.
   - **Tool calls (`NetworkToolView`):** Compact pill/row container with live small `ProgressView`
     when `pending`/`inProgress`, green/muted checkmark when `completed`, red xmark when `failed`.
     Expanding reveals monospaced output in a bordered code-tinted surface with a **Copy** button.
   - **Answer prose (`AnswerTextView`):** Clean Markdown typography, code blocks with subtle
     surface contrast and copy affordance, preserving the strict link-only image security rule.
   - **Permission card (`NetworkPermissionView`):** Amber-tinted bordered card with
     `hand.raised.fill`. The complete title wraps, and **Deny** and **Allow** are below it, so that a
     narrow pane does not squeeze it. The two buttons differ also in a window that is not in front.
     Section 4.2 describes the legacy decision flow. For signed approvals (#124),
     hide **Allow** on incomplete requests, require an enrolled person and show the
     effect receipt separately from the decision. Keep approval out of shortcuts and alerts.
   - **Running footer:** Compact inline spinner + activity (`Working…`, `Stopping…`) + monospaced
     elapsed timer.
   - **Outcome & fault notices:** Clear icon + concise message + inline action button (`Try Again`,
     `Check Again`, `Load the Rest`). Distinct visual severity between neutral outcomes
     (`Cancelled`, `End not loaded`) and errors (`Refused`, `Lost Turn`, `Failed`).
5. **Composer (`ComposerView`):**
   - Place the text input inside a clear elevated surface: rounded container (`cornerRadius: 12`),
     subtle background contrast against the transcript (`controlBackgroundColor` / subtle fill),
     1pt hairline border that highlights with accent color while focused.
   - Trailing action button:
     - Idle with text: prominent accent circular send button (`arrow.up.circle.fill`, `↩`).
     - Running Turn: crisp stop button (`stop.circle.fill`, `⌘.`), while keeping the text field
       editable so the user can draft the next message as today.
     - Stopping: muted spinner/disabled stop button with `"Stopping…"` tooltip.
   - Quiet footer micro-hint inside or just below the container only when relevant:
     - Shows byte count (`58 KB / 64 KB`, turning red past limit) only once the draft exceeds
       80% of `maximumPromptBytes`.
     - During a hold keep drafting and scrolling available. Explain why Send is off.
       Recheck the current Turn and required parts on return. Never send the draft automatically.
 
### 4.5 Runtimes and Workspaces

They have no page of their own and no place in the sidebar. Section 4.3 has their details.

### 4.6 Inspector (`⌘I`)

The Inspector only shows data and holds no settings ([#84](https://github.com/phynics/Yakamoz/issues/84)).

- **Status**, only for a Timeline: Session continuity (`live`, `resumable`, `lost`, `ambiguous`) with a
  note when the context was lost, the journal state, the Node, the Runtime, and the attached
  Workspaces with their status.
- **Events**, for a Timeline and for the pages Attention and Network:
  - **Scope:** This Timeline (the default when one is open), This Node, or everything. The channel
    events of a Turn name their Timeline only in the payload, so the scope must look there too.
  - **Pause** holds the list. New events are still recorded up to the capacity.
  - Search, kinds, Clear, and Copy JSON for a selected event.
  - The recording belongs to the window. Another tab or another Timeline does not delete it.

### 4.7 Connection settings and onboarding (Zenoh-first, MQTT-compatible)

All fields can be edited while the connection is off, and nothing connects before the user turns it on
([#91](https://github.com/phynics/Yakamoz/issues/91)). The transport becomes a clear choice:

- **Carrier selector:** `Zenoh Router` | `MQTT Broker`.
  - Switching carrier automatically swaps default port (`7447` for Zenoh, `1883` for MQTT) when
    the current port matches the old carrier's default. `GnosticTransport` has the same rule, but
    only as `package`, so Yakamoz needs its own.
  - **Zenoh Router fields:** Router Host, Port (`7447`), Namespace (`gnostic`), Client Identity,
    and a live read-only **Endpoint preview** (`tcp/127.0.0.1:7447`). The Credentials section is
    hidden because Zenoh uses no MQTT username/password.
  - **MQTT Broker fields:** Broker Host, Port (`1883`), Namespace, Client Identity, and the
    Credentials section (Username, Password, plaintext notice, Apply Password).
- **Not before it works:** The settings show no transport until
  [#56](https://github.com/phynics/Yakamoz/issues/56) proves that the app can contain `zenoh-c`.
  Until then Yakamoz speaks only MQTT, and a disabled option would help nobody.

### 4.8 Timelines that are not advertised

After Gnostic 0.5.0-rc.1 a Node advertises only its newest Timelines: at most 32 objects of all kinds
on Zenoh, and 63 on MQTT. The others still work. "Offline" must therefore mean that the Node is gone
or does not have the Timeline, and not that the advertisement is missing. The sidebar lists every
Timeline of a Node with `GnosticTimelineClient.list(providerID:)`
([#88](https://github.com/phynics/Yakamoz/issues/88)). The answers of that call have no `nodeID`, so
Yakamoz takes it from a Runtime with the same provider ID. Otherwise one Node would appear as two.

## 5. Mac affordance map

| Surface | Keyboard | Copy | Context menu | What is kept | VoiceOver |
|---|---|---|---|---|---|
| Sidebar | `↑` `↓`, `↩` moves to the composer, `⌘F` filters. The composer does not take the focus from the arrow keys | Timeline ID | Open in New Window, Open Beside, Rename…, Copy Timeline ID, Close | Width, Group by Node | Title, holder and state in one label. The buttons in the header can be reached |
| Attention | Focus moves through the cards. Allow and Deny need the focus on the button and have no shortcut | Title of the request | Open | Nothing | A group for each kind, and the Timeline and Runtime for each request |
| Network page | Focus moves through the blocks | Node ID, URI, fingerprint | Copy | Nothing | A heading for each Node |
| Transcript | Page Up, Page Down, `⌘.` stops the Turn | Text selection, and a Copy button on code and tool output | Copy prompt, Copy answer | Place in the transcript while the app runs | "You" before a prompt, and the state of each step of a plan |
| Composer | `↩` sends, `⇧↩` new line, `⌘L` focus | Standard | Standard | Draft in memory | "Message composer", and the reason when it is locked |
| Second pane | `⌃⌘2` | As in the transcript | As in the transcript | Its Timeline | A landmark with the title |
| Inspector | `⌘I`, `⌥⌘1`, `⌥⌘2` | Event as JSON | Copy JSON | Open or closed, tab | A label for the tabs |
| New Timeline sheet | `↩` creates, `⎋` cancels | Standard | Standard | Nothing | Labels, and errors are announced |
| Settings | `⌘,` | Standard | Standard | `NetworkSettings` | Labels, and errors next to their field |

There is no drag and drop.

## 6. Commands

Each command acts on the front window only and is off when it cannot work.

| Menu | Command | Shortcut |
|---|---|---|
| File | New Timeline… | `⌘N` |
| File | New Window | `⇧⌘N` |
| View | Back and Forward in the active pane | `⌘[`, `⌘]` |
| View | Attention | `⌘1` |
| View | Network | `⌘0` |
| View | Toggle Inspector | `⌘I` |
| View | Status, Events | `⌥⌘1`, `⌥⌘2` |
| View | Second Pane | `⌃⌘2` |
| View | Group by Node | |
| View | Filter | `⌘F` |
| View | Quick Open | `⌘K` |
| Timeline | Show Latest | None |
| Timeline | Focus Composer | `⌘L` |
| Timeline | Stop Turn | `⌘.` |
| Timeline | Rename… | `⇧⌘R` |
| Timeline | Workspaces | |
| Timeline | Close Timeline | None. `⌥⌘W` is Close All on macOS |
| Network | Refresh | `⌘R` |
| Network | Reconnect | `⌥⌘R` |

## 7. Windows, restart and accessibility

### Windows and tabs

- macOS provides the tabs: Merge All Windows, and the system setting for tabs. Yakamoz has no command
  of its own for them.
- The windows share `NetworkTimelineStore`, so a Timeline in two windows has one Turn, one draft and
  one state of its requests.
- After a restart a window gets its selection, its second pane and its Inspector back
  ([#93](https://github.com/phynics/Yakamoz/issues/93)). The wait for a Timeline ends when the user selects something else, or when the first
  discovery is complete and did not find it.

### Accessibility and appearance

- **Trustworthy sidebar pictures.** `.build/snapshots/window-dark.png` shows dark sidebar text on a
  dark background, while the scene `sidebar` is right. The capture is the likely cause
  ([#74](https://github.com/phynics/Yakamoz/issues/74)). The sidebar must be legible in Light, Dark,
  and Increased Contrast modes.
- **Never encode state by color alone.** Pair every color tint (amber approval, red error, green
  connected, accented running) with a distinct SF Symbol or shape.
- **VoiceOver structure:** Give each Turn a clear heading/container, announce permission requests
  with their Timeline and Runtime on the Attention page, and check each new or changed scene in the
  `.txt` files of `make snapshots`. When a file looks wrong, check with VoiceOver, because the tool
  that writes the files can be wrong.
- **Reduced motion:** Respect `@Environment(\.accessibilityReduceMotion)` for running-Turn
  indicators and split/inspector transitions.

## 8. Plan

The roadmap is [#72](https://github.com/phynics/Yakamoz/issues/72). It has the order, the
dependencies, and one issue for each step, with acceptance criteria. When an issue and this document
differ, the issue is newer.

## 9. Manual checks

Before the UI is called complete, check in `make run` and in `.build/snapshots`:

- Each command is on and off at the right time, and acts on the front window only.
- Every shortcut of section 6 works without the mouse, and `↑` `↓` move through the sidebar.
- A request reaches the user in another Timeline, with the sidebar closed, and in another app, with
  notifications allowed and refused.
- A request that nobody answers for two minutes leaves a mark in the sidebar, on Attention and in the
  transcript.
- An answer on Attention changes the open Timeline in the second pane and in a second window, and the
  other way round.
- The same Timeline in two windows has one draft and one Turn.
- Rows, symbols, the composer and the permission card are legible in light mode, dark mode and with
  Increased Contrast.
- VoiceOver reads the sidebar, Attention, the transcript, the composer and the Inspector in a sensible
  order. The text files of the snapshots help, but they can differ from what VoiceOver reads.
- Windows come back after a restart.

## 10. Decisions from the design review

On 2026-12-25 a second model reviewed this design against the code, and the Gnostic team answered
questions about the protocol. The reasons are kept here, so that nobody has to find them again.

| Decision | Rejected | Reason |
|---|---|---|
| A request also reaches the user outside the Attention page | Only a page | 120 seconds are too short for a page that must be opened |
| A notification that the user turns on | A bouncing Dock icon, or asking macOS when the first request arrives | A bounce is easy to miss, and a system question would use up the time of the request |
| "Asked 40 s ago" | A countdown | The protocol has no deadline, and a client that connects late does not know the start |
| Runtimes and Workspaces only on the Network page | Sidebar sections, detail pages and Inspector modes for the same data | The same fields would be in three places |
| A Workspace is attached only from its Timeline | A second button on the Network page | Each setting has one home |
| Offline comes before Running and Waits for approval | The other order | The clock would be false, and the answer would not arrive |
| The payload of the update channel as a hint, and history decides | A question to the Node for each event | Each streaming Turn would cause a call every few seconds |
| Two panes, without drag and drop, swap or a saved width | A complete split view | Windows and tabs exist already |
