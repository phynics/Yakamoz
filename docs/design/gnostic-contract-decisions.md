# Timeline composition decisions

**Designs selected by the owner on 27 December 2026.** They cover steps 1 and 2 of
[Yakamoz #102](https://github.com/phynics/Yakamoz/issues/102) and
[Gnostic #939](https://github.com/phynics/Gnostic/issues/939).
The [approved design](timeline-composition.md) remains the reference.
Yakamoz's contract review retained all three selections. The revisions below
are proposals for Gnostic review. None is a release commitment.
The current Mac client can show a conservative fallback. It cannot yet
resolve model destinations or perform an atomic repair.

| Decision | A · selected | B | C |
| --- | --- | --- | --- |
| [940 · Explain a hold](#940-explain-a-hold) | Ask the holder about one Timeline | Ask each owner for its part | Follow the holder’s inventory |
| [941 · Run offline on iPhone](#941-run-offline-on-iphone) | Supply a typed Executor | Speak ACP v2 in memory | Let the app claim work |
| [942 · Confirm a repair](#942-confirm-a-repair) | Ask the holder for a preview | Send a complete replacement | Reserve a local slot |

Opening **Trip notes** asks the holder what is usable.
The phone can still run an on-device Turn in airplane
mode. If its conversation is lost, the person decides whether to start fresh.
Before a repair, the same holder that will commit the change explains exactly
what the replacement can read. No slot is held while the person decides.

## 940 Explain a hold

[Gnostic #940](https://github.com/phynics/Gnostic/issues/940) ·
[Bar and hold](timeline-composition.md#2-shared-screens) ·
[Machine declarations](timeline-composition.md#46-what-a-machine-declares)

Open **Trip notes** while Turn 15 is running. The laptop that provides
**travel-docs** drops off the network. After the holder confirms the loss,
show “On hold · travel-docs missing” above the draft. Turn 15 can still be
working. If the holder goes silent too, keep authorized history already in
memory and the drafts for both open Timelines. Disable Send for the affected
Timeline. Reconnect by reading status and history, without submitting the
draft or repeating Turn 15.

| Option | Caller and ownership | Tradeoff |
| --- | --- | --- |
| **A · One Timeline** | `timelines.inspect(ref)` asks the holder to combine ordered parts, service probes and allowed details. GnosticClient gathers pages for one revision. | The bar and admission use the same rules. A busy holder pays for each open Timeline. |
| **B · Each owner** | `session.resolveComposition(ref)` gets the holder’s order and readiness, fetches authorized declarations from each owner with bounded concurrency, then rechecks the revision. | Network can reuse details. A client may lack a route that works for the holder. That detail stays unknown. |
| **C · Inventory** | `timelines.inventory(at:after:)` follows an authorized index on the holder. GnosticClient refreshes on gaps, restart, changed rights or missing hints. | Best for many visible rows. Every holder now needs cursors, invalidation and redaction across its inventory. |

**Decision.** Start with A on the existing GnosticClient connection.
It lets the holder explain its own refusal without making every client join
several observations. Revisit C if opening many Timelines proves expensive.
Keep the projection in GnosticCore and typed responses in GnosticProtocol.
Yakamoz maps them at the existing live transport boundary.

### Display and privacy rules

- Show “All on Studio · Text goes to OpenAI” or “Model destination unknown”
  even in a narrow pane and in VoiceOver. Show billing separately. Unknown
  destinations fail every locality restriction. A named provider still needs
  the person’s applicable policy. No provider gets permission from this choice.
- Use operator-declared tiers **Mobile**, **Workstation**, **Server** with
  **Unspecified** for missing declarations. These group machines only.
  Derive neither trust nor uptime from a tier.
- Resolve the conflict in §14.8 in favor of the phone’s privacy promise.
  Keep local-only titles, paths, IDs and occupancy private. Show aggregate
  counts only where explicitly allowed, otherwise show “Busy”. Apply filtering
  at the source, including to totals and cursors. Every machine on a shared
  namespace can read Calls. Withhold details that cannot safely travel there.
  An addressed Call alone provides no confidentiality.
- The [legacy private flag][private] restricts no operation. Until verified
  access and confidentiality exist, limit network reads to data safe for the
  whole namespace. Filter local-only data before advertising or answering
  lists, status, history, diagnostics and errors, including on departure.
  Hiding a title on the Mac cannot undo disclosure on the wire.

### What one read means

Keep three independent facts. The client observes contact. The holder reports
readiness. A Turn has its own evidence. For example, a confirmed missing
Workspace, a requested Stop and an unknown result can coexist.

```swift
enum Contact { case checking, reached, unavailable }
enum Admission { case checking, ready, busy(VisibleCapacity), held(RequiredPart, [RequiredPart]) }
struct CompositionView {
    let revision: ReadRevision
    let holder: HolderRef
    let executor: ExecutorRef
    let folder: StartingFolder
    let workspaces: [ScopedWorkspace]
    let policy: VisibleCapabilities
    let admission: Admission
}
```

Each part carries its owner, availability and freshness. Preserve attachment
order, scope and access mode. Distinguish an absent Folder from an undisclosed
one. Include supported operations, versions, size limits, destination, billing,
tier and authorized capacity. A read revision keeps pages consistent. Only
the holder can admit a Turn after rechecking the services, Session and
unsettled work. A timeout after dispatch means “Checking…” until reconciled.
Keep “Stop sent, not confirmed” separate from a final result.

Inspect without changing the system. The [current resolver][resolver] can
[install tools][install] on several Timelines. Use observation-only probes
under one deadline, with room for Stop. Start no Sessions, install no tools
and dispatch no prompts. Preserve journal order. A [v1 attachment][attachment]
has no provider or access mode. A unique catalog match can suggest an owner
for display. Never rebind a Workspace on that evidence.

Require positive negotiation of the optional read on a compatible major.
Keep old status and list layouts intact. Bind each revision to the Timeline,
holder incarnation, visibility, declarations, availability and expiry.
Require cursors to advance without gaps. Discard the whole read on drift,
revocation, oversize or a missing page. Bound restarts.
The [wire limits][wire] allow 1,800 bytes per control value and 2,048 per
complete event. Just 32 pairs of UUID strings need 2,304 bytes before JSON
punctuation. Bound both encoded sizes and never enable work from a partial
page. This read must work before journal transfer exists.

On an old peer, use [direct status and history][client] where possible.
The [current catalog projection](../../Sources/YakamozNetwork/Presentation/NetworkTimelineComposition.swift)
keeps ambiguous owners unresolved. Silence gives no version information.
Disable unsupported actions with a reason. With neither transfer nor handover,
offer independent creation with no inherited history. A newer holder refuses
any legacy mutation that cannot carry its required checks.

## 941 Run offline on iPhone

[Gnostic #941](https://github.com/phynics/Gnostic/issues/941) ·
[Offline creation](timeline-composition.md#3-a-timeline-starts-on-the-iphone) ·
[Accepted platform split](../adr/0006-timeline-hosting-by-platform.md)

In airplane mode, create **Trip notes**, select a folder in Files and ask
for a packing list. Lock the phone while a tool is saving the result. After
relaunch, show the saved output and whether the change is confirmed. If the
file changed but its receipt is missing, keep conflicting writes blocked.
An unavailable local model leaves the draft in place. It cannot select a
cloud service.

| Option | Caller and ownership | Tradeoff |
| --- | --- | --- |
| **A · Typed Executor** | `ForegroundNode.open(store:executor:files:)` accepts an app-supplied Session factory. An optional Gnostic phone product handles Turn admission, recovery and tool decisions. | The smallest phone integration. It needs conformance tests against desktop lifecycle semantics. |
| **B · ACP in memory** | `PhoneNode.open(store:peer:files:)` connects a bundled ACP v2 peer through bounded [in-memory endpoints][acp]. Extract protocol handling from process supervision. | Reuses desktop fixtures. The phone implements negotiation, Session methods, insertion, updates, permission replies, cancellation, idle and a checked tool route. |
| **C · Foreground worker** | `node.withForegroundWorker(executor) { port in … }` lets the app claim single-use commands while attached. The Node records the claim before delivery. | Frees model resources separately from the journal. Requires a worker generation, independent Stop path, stale-claim rejection and recovery without redelivery. |

**Decision.** Use A for the first real device trial. Preserve the
numbered observations and explicit cancellation of B. The phone app supplies
the model and file adapters. Gnostic owns the journal, attempt identity and
permission checks. The interface gives the model no journal or signing-key
handle. All three run in one process. A module boundary alone cannot protect
secrets from hostile code.

```swift
let timeline = try await node.create(.privateLocal(title, executor, folder, workspaces), id: createID)
let attempt = try await timeline.submit(prompt, id: operationID)
try await timeline.decide(request, .allow)
try await attempt.stop()  // Records a request. Completion has separate evidence.
let evidence = try await node.status(timeline.key, operation: operationID)  // No Session needed.

enum OpenResult { case opened(Session), lost, unavailable, ambiguous }
protocol SessionFactory {
    func open(_ request: NewOrResume) async throws -> OpenResult
}
protocol Session {
    func prompt(_ attempt: AdmittedAttempt, sink: DurableSink) async throws
    func status(_ id: AttemptID) async throws -> Observation
    func stop(_ id: AttemptID) async throws
    func close() async
}
```

1. Open the app-container journal exclusively. Restore local state before
   optional network membership. Replace the [eager network setup][assembly],
   [transport-dependent start and cleanup][start] and [network-derived local
   caller][local] with an independent local lifetime and principal. Later,
   [#947](https://github.com/phynics/Gnostic/issues/947) can join and leave
   without shutting down the Node or publishing private Timelines.
2. Replace [backend-first creation][create] with a durable receipt keyed by
   local principal and create ID. Bind the title, local-only reach, Executor,
   model destination, Folder and picked scopes. Identical retries recover one
   Timeline. Changed arguments conflict. [Existing recovery][restore] can
   skip an absent Executor. Restore a readable, held Timeline even if the
   Executor is gone or access to a file has expired.
3. Persist admission and dispatch intent before calling the model. A Stop
   recorded before dispatch prevents it. Distinguish admission, insertion
   into the Session and completion. Record ordered observations through a
   known sequence before display. On storage failure mark gaps and block
   admission. Keep Stop responsive. A thrown error, lock or new epoch alone
   proves no outcome. Block overlapping and replacement attempts while unsure.
4. On lock, close admission. Best-effort finishing time can be zero. After
   restart, reconcile the Session, Turn, decision and file receipt separately.
   A confirmed interruption offers **Send Again…** with a duplicate-effect
   warning. It only fills an empty composer. Otherwise offer **Copy Message**.
   An unconfirmed outcome stays “Result not known”.

### Fresh starts and file access

**Ask before a fresh start after losing used context.** Resume only a proven
matching binding. Automatic replacement after confirmed loss saves a tap but
can conceal lost memory. A fresh start gets a new Span with no history until
explicitly granted. Ambiguity stays on hold. Explicit abandonment under
[#884](https://github.com/phynics/Gnostic/issues/884) requires acknowledgment
and the expected Session. It proves nothing about the old process or effects.

**Keep the starting Folder app-owned.** Model picked Files as individually
revocable Workspaces. A single picked Folder is simpler but loses independent
scope and revocation. Route [local tool calls][tools] through a checked
file service. Bind a single-use write decision to the attempt, resource,
version, tool, complete arguments and deadline. Recheck access, attachment,
version and revocation at use. Record intent before the effect and its
receipt afterwards. Block uncertain writes across aliases and new Sessions.
Keep providers read-only if they cannot enforce these checks. No shell.
Shared writes and remote decisions remain separate work.

Yakamoz ADR 0006 amends ADRs 0002 and 0004 for the iPhone. Gnostic still
needs an independently reviewed amendment to [ADR 0021][adr].
Keep vendor libraries and model loops in the phone app, PositronicKit out
of Gnostic, and the Mac on its existing client boundary. The [current
package][package] exports no embedded host product. Until the durable format
and rights are reviewed, limit trials to a disposable, versioned local store
with synthetic data and no sharing.

## 942 Confirm a repair

[Gnostic #942](https://github.com/phynics/Gnostic/issues/942) ·
[Mend](timeline-composition.md#72-mend) ·
[History grants](timeline-composition.md#81-fork)

With the holder reachable, preview a replacement for the missing Executor.
Show the new Executor, Folder, destination, earlier Turns it can read, any
missing files and the resulting hold. Explain that memory and files stay
behind. For each missing Workspace offer **Keep and wait**, **Replace with…**
or **Detach**. Default to **Wait for its result**. If the holder is away,
disable Mend.

| Option | Caller and ownership | Tradeoff |
| --- | --- | --- |
| **A · Holder preview** | `preview(expected, edits)` returns an authorized summary and digest. `change(operation, expected, edits, digest)` rechecks both. | One extra round trip. A change in policy or destination requires a fresh review. No capacity is promised. |
| **B · Complete replacement** | `change(operation, expected, target)` submits the client’s entire desired composition. The holder validates every removal. | Saves a call. Must refuse partial, redacted and oversized views to avoid silent detachments. |
| **C · Reserve a slot** | `prepare(operation, expected, edits)` creates an expiring caller-bound reservation. `change(operation, plan, digest)` revalidates it. | Helps at capacity. Needs quotas, expiry and orphan cleanup. Preparation grants no access and launches no process. |

**Decision.** Use A. Keep both operations on the existing Timeline client.
The preview is read-only, requires no durable plan and reserves nothing.
Confirm the exact reviewed edits. If they exceed the negotiated control
limit, refuse before admission. Never split a repair into several mutations.

```swift
struct TimelineKey { let creator: NodeID; let timeline: UUID }
struct Position {
    let key: TimelineKey
    let epoch: ReplayEpoch
    let sequence: SequenceNumber
    let prefix: PrefixDigest
}
struct Expected { let position: Position; let term: Term; let generation: Generation; let span: SpanID }
struct Closure { let attempt: AttemptID; let warning: Acknowledgment }
enum Settlement { case wait, closeUnknown([Closure]) }
enum HistoryAccess { case none, through(source: Position) }
```

GnosticProtocol owns these values. GnosticCore owns validation, rights and
the journal. The read revision from #940 cannot authorize this operation.
Before preview, an authorized holder read supplies `Expected`, verified
owner bindings and all unresolved attempts. Restrict private previews,
changes and closures to a verified owner-local route until equivalent
authentication and confidentiality exist. Running the Executor on the same
Mac does not establish the client's identity.
Keep the creator key distinct from a changing route. Term and generation
start at one. Executor and Workspace references include their provider.
The current [Timeline store](../../Sources/YakamozNetwork/Timelines/NetworkTimelineStore.swift)
uses UUIDs. Move drafts, permissions, notification routing and window
restoration to the creator-qualified key together before enabling Change.

1. Authenticate and authorize the caller. Check an existing operation by
   principal, key, method, ID and canonical argument digest before rejecting
   a stale head. A matching retry returns its recorded outcome, changed
   arguments conflict and a retired ID cannot run again. After a lost reply,
   use read-only holder lookup by the same ID. Absence alone cannot exclude
   a delayed request. Report non-admission only after proving the request
   absent and its expected head permanently superseded, or after separately
   retiring the unused ID durably under the admission lock.
2. Serialize the final check and append with **every** prompt and edit path.
   Recheck [routes chosen before admission][route]. Dispatch only from the
   committed binding after installation. Include backend attachment changes
   and refuse legacy or ACP paths that bypass the gate.
   Check the complete expected state, current policy, reviewed summary,
   local replacement and settlement. Final evidence that arrived during
   review invalidates a stale closure. Preserve every unresolved attempt
   across migrated epochs. Require explicit human acknowledgment for each
   after warning that the laptop shell may keep running. If the complete
   set cannot fit or any acknowledgment is missing, stay on hold.
3. One synced `timeline.change` record includes any closure, retired rights,
   the new composition, generation + 1 and operation outcome. Retain the
   holder and term. Derive the resulting position from the committed frame.
   No acknowledgment, backend mutation or new authority precedes durability.
   [Failed sync and rollback][rollback] can leave a complete record. Stop
   dispatch and report an unknown result until recovery resolves the same ID.
4. A replacement gets a fresh Span and Session, even when switching back
   to a former Executor. In the same append retire old rights and bind any
   requested history ceiling to the recipient key and newly allocated Span.
   Filter the authorized prefix before [folding Turns][fold], caching,
   computing page counts or issuing cursors. Recheck the grant at delivery
   even for cached responses, legacy reads, replay and duplicate results.
   A link grants nothing. Keep late evidence beside the original Turn.
   Leave conflicting files blocked until their owner confirms retirement and
   drains or reconciles admitted effects.
5. A replacement known lost before commit leaves the old composition.
   Failure after commit puts the new one on hold. Rebuild receipts and
   held Timelines even without an available Executor. Quarantine unverifiable
   state. Offer an editable hint only for granted history. Preserve the draft.
   No prompt is sent when a hold ends.

### Journal migration policy

Coordinate an explicit offline v2 upgrade with [#787](https://github.com/phynics/Gnostic/issues/787).
Under the exclusive state lock, inspect v1 without advancing its epoch.
Verify a separate v2 copy against the source prefix, history, admissions and
grants. Keep missing ownership or access information unresolved and held.
Preserve original records offline. Make cutover recoverable with one active
writer at most. An interrupted or ambiguous cutover must block activation.
Keep backups offline and require separate activation after restore.

Isolate the separate `--turn-log` before cutover. [Node startup][turnlog]
can open it before checking Timeline journals, and [recovery][tail] can
truncate a torn tail. Verify and reconcile its receipts against creator keys
or mark affected results unavailable. Never use a UUID-only cache to confer
rights or decide a migrated operation.

Test both legacy access paths. [Node assembly][startup] opens configured
Timelines before [scanning filenames][scan]. A renamed v2 journal alone can
leave the legacy path free for a second journal. Evaluate a checksummed,
v1-decodable epoch frame carrying an unsupported format version at each
retired direct path, including for keys created after migration, plus a
versioned file rejected by the old scan. Verify
the [version rejection][version] happens before any [epoch or tail write][open].
Require real old-binary evidence and a reviewed cutover procedure before use.

## Evidence required before enabling the designs

The review compared the Yakamoz pin `0.5.0-rc.1` (`de3b7f1`) with Gnostic
`e04b645`. The following checks describe future acceptance. Existing desktop
crash coverage exercises only the fallback.

| Order | Scenario | Required observation |
| --- | --- | --- |
| 1 · [#104](https://github.com/phynics/Yakamoz/issues/104), [#105](https://github.com/phynics/Yakamoz/issues/105) | Disconnect a laptop mid-Turn with two Timelines open. Reconnect on MQTT and Zenoh. Include a legacy peer. | History and drafts remain usable, the unaffected Timeline works, Stop stays unconfirmed until evidenced, exactly one prompt was admitted. |
| 1 · #940 | Observe from a third client on both transports. Revoke access mid-page, change attachment 32, repeat a cursor and exceed each limit by one byte. | Refresh or refuse. No mixed view, leaked metadata or unsafe Send. Totals reveal no unauthorized occupancy. |
| 1 · #940 | Inspect two Timelines sharing an unresolved Workspace. Restart and substitute a different provider with the same UUID. | No tool installation, Session start, prompt, reordering or silent substitution. Stop remains responsive. |
| 1 · #941 | Lose a create reply, remove the Executor, revoke file access and cold-start offline. Retry with identical and changed arguments. | One readable private Timeline on hold. Changed arguments conflict. No dispatch or advertisement. |
| 1 · [#106](https://github.com/phynics/Yakamoz/issues/106) in parallel | On a disposable real iPhone in airplane mode, run a deterministic Executor. Read a picked file and deny a sibling. Lock during output, at approval and after an allowed mutation before its receipt. Cold-start. | Record hardware, OS, revision, prompt and effect counts. One dispatch at most, no duplicate write, unresolved effects blocked. Repeat separately with the on-device model. Storage failure before dispatch gives zero prompts. |
| 2 · [#108](https://github.com/phynics/Yakamoz/issues/108) | Open two matching UUIDs from distinct creators. Restore a UUID-only window. Start an old binary against both migration paths. | Drafts, Stop and approvals stay separate. Ambiguous restoration selects neither. Legacy access cannot mutate the migrated data. |
| 2 · [#109](https://github.com/phynics/Yakamoz/issues/109) | Race two edits and a prompt at one head. Change only destination after preview. Crash before and after sync. Lose the reply. | At most one admission at the original head. Destination drift forces new review. Recovery gives the old or new composition in full. A torn tail gives no receipt. |
| 2 · #942 | Pause a routed prompt, replace A with B, then return to A with a reused Session ID. Warm an unrestricted cache, cut a grant mid-Turn and revoke it during a read. | No dispatch to the old binding. A starts fresh. Neither the hidden suffix nor the revoked page is delivered. Late evidence stays with its attempt. Conflicting writes wait for reconciliation. |
| 2 · #942 | Migrate two unresolved attempts and a torn replay log. Test an old binary against a new key. Fail sync and rollback together. Deliver an original request after retirement. | The old binary changes no state. Preserve both attempts. Resolve the same ID once or remain held. A retired request has no effect. |

**Sequence.** Start #940 and #941 independently. #942 needs #940 and
coordination with [#778](https://github.com/phynics/Gnostic/issues/778) and
#787. Keep authenticated enrollment, transferable authority and durable
cross-machine lookup with [#943](https://github.com/phynics/Gnostic/issues/943),
[#946](https://github.com/phynics/Gnostic/issues/946) and
[#944](https://github.com/phynics/Gnostic/issues/944) respectively.
The selected designs require independent Gnostic contract review and owner
approval. They add no 0.6.0 release requirement. Yakamoz needs a supported
release and a separate pin update before enabling the new calls.

[wire]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticProtocol/GnosticWirePayload.swift#L16-L64
[client]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticClient/GnosticTimelineClient.swift#L128-L255
[acp]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticACPWire/ACPTransport.swift#L5-L11
[assembly]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Runtime/NodeAssembly.swift#L79-L123
[start]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Runtime/NodeRuntimeHost.swift#L129-L222
[local]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Runtime/NodeRuntime.swift#L455-L465
[adr]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Documentation/Architecture/ADRs/0021-gnostic-v0-5-architecture-reconciliation.md
[package]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Package.swift#L24-L39
[startup]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Runtime/NodeAssembly.swift#L156-L173
[scan]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Persistence/TimelineJournal.swift#L788-L825
[version]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Persistence/TimelineJournal.swift#L557-L564
[open]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Persistence/TimelineJournal.swift#L314-L343
[private]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Documentation/Compatibility/0.5.0.md#L1196-L1201
[resolver]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Runtime/WorkspaceService.swift#L321-L343
[install]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Runtime/WorkspaceService.swift#L440-L455
[attachment]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Persistence/TimelineJournal.swift#L58-L70
[create]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Runtime/TimelineService.swift#L52-L85
[restore]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Runtime/NodeRegistry.swift#L165-L179
[tools]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Runtime/BackendWorkspaceService.swift#L168-L208
[route]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Runtime/ChatTurnService.swift#L51-L82
[rollback]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Persistence/AppendOnlyEventLog.swift#L122-L133
[fold]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Persistence/TimelineHistoryReader.swift#L137-L182
[turnlog]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Runtime/NodeRuntime.swift#L101-L115
[tail]: https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCore/Persistence/DurableReplayJournal.swift#L61-L74
