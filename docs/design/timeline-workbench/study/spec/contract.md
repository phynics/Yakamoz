# Proposed contract for linked Timelines

> **Archived V3 study.** Use the [Lineage plan](../../README.md) for current decisions, terms and scope. The study describes simulated behavior and proposed contracts.

[Product decision](README.md) · [Interaction rules](interaction.md) · [Validation plan](validation.md)

**Draft for joint review.** Yakamoz [ccf3e7d](https://github.com/phynics/Yakamoz/tree/ccf3e7d9e202079c5eedc4e7f06113e2bafa44a4) pins Gnostic 0.5.0-rc.1. The [Gnostic development baseline](https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Documentation/Compatibility/0.6.0.md) still speaks protocol major 3. This proposal requires an explicit follow-up to [ADR 0021](https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Documentation/Architecture/ADRs/0021-gnostic-v0-5-architecture-reconciliation.md) before implementation. It proposes major 4 and Journal v2 without assigning either to a package release.

## What the client asks for

The owner chooses a historical result, reviews the destination, then confirms one action. These Swift sketches illustrate the public behavior. The pinned client has no such signatures.

```swift
let plan4 = try await timelines.cut(plan, at: .displayed(planRow4.anchor))
let request = Fork(id: forkID, child: audit, runtime: codexOnB,
                   project: .scratch, title: "Audit", source: .linkOnly(plan4))
switch try await timelines.fork(request) {
case .committed(let origin): openBeside(audit, at: origin.event)
case .refused(let reason): showRefusal(reason)
case .unknown(let handle): offerReceiptCheck(handle)
}

// Later, after the operator ran Turns in Audit. The head may already be 9.
let result = try await timelines.cut(audit, at: .displayed(auditRow5.anchor))
let planView = try await timelines.destination(plan)
let change = Merge(id: mergeID, into: .existing(planView),
                   first: .linkOnly(result), others: [])
switch try await timelines.merge(change) {
case .committed(let marker): showReceipt(marker)
case .refused(let reason): offerReview(change, reason)
case .unknown(let handle): offerReceiptCheck(handle)
}

// When the operator selects Compare on a confirmed receipt.
let pair = try await timelines.compare(receipt.primaryLink)
let links = try await timelines.connections(plan, after: nil)

// Only on a separate Send. The expected target comes from what was reviewed.
let turn = try await turns.run(message: reviewedText, timelineID: plan.id,
                               clientTurnID: sendID, expecting: reviewedTarget)
```

Create the child UUID and operation ID **once**, before submission. A second intentional merge has a fresh ID. The client handles routing, source checks and cleanup. An error thrown before submission has no write effect. Loss of a reply after possible submission returns `.unknown`, including when the caller cancels its wait.

The caller retains the returned recovery handle. **Check again** uses `resolve(handle)`, which never submits work. A retry can send only the original request within its window. A read by ID alone can find a committed result. It cannot establish that a delayed submission will never arrive.

## Values and invariants

| Value | Definition and authority |
| --- | --- |
| Timeline address | Stable owner Node ID and Timeline UUID. Route through a compatible, uniquely identified provider. Scope client state to the network. A provider ID or display name alone is never an identity. |
| Event position | Address, the record’s replay epoch and journal sequence. Use the actual append result. The epoch-start record itself occupies a sequence. |
| Completed cut | Source address, admission epoch and sequence, Turn ordinal and completion sequence. Validate a matching admission, same-epoch terminal record, client Turn identity, ordinal and eligible outcome at the source. A cursor into a text part is unsuitable as a cut. |
| Reviewed destination | Address, open Span ID and an opaque revision covering its latest admitted Turn, placement, Session binding, attachments, policy, grant changes and link events. Change it on any relevant intervening commit. Ignore live streaming chunks and routing changes. |
| Link | Destination event and Span, source cut, kind and operation ID. A link ID can be derived from the destination event and input index. Multiple sources share an event. Persist no source title, prompt, path or credentials. |
| Grant | One independently revocable permission for a source and consuming Span. Its scope, approval and policy generation can expire independently of a link. |
| Span | A consecutive interval on one Timeline. One Runtime instance on the owning Node, Project, attachment state and at most one Session record. It can have zero Turns and be awaiting its first Session. At most one Span is open. |
| Handoff | User-reviewed text sent through ordinary Turn admission. No hidden history, dependencies or separate execution path. |

Use distinct IDs in Swift. Only the owner produces a validated `CompletedCut`. Decode wire input as a request to verify. A result action passes the row's admission and end evidence via `.displayed(anchor)`. Use the history index’s end for that admission. A late completion kept for retry after an epoch change cannot make an interrupted Turn eligible.

Refetch and preview the committed journal result. A changed Turn with a reused number fails. Reserve `.turn(number)` and `.latestCompleted` for an explicit picker at preview time.

Initially require a recorded terminal outcome of `.completed`. A terminal frame can also record cancellation, failure, an unspecified end, unavailability or uncertain insertion. Those remain inspectable with the actual outcome. Never fall forward to another Turn or treat a missing completion as success. Display the selected number even when a newer Turn was skipped.

```swift
enum Input {
    case linkOnly(CompletedCut)
    case request(CompletedCut, Scope, Approval, PolicyGeneration) // later
}
enum MergeDestination {
    case existing(ReviewedDestination)
    case new(NewPlacement) // later
}
enum SeekTarget {
    case ordinal(TimelineAddress, TurnOrdinal) // Go to Turn, including interrupted results
    case turn(CompletedCut)
    case event(EventPosition)
    case part(ReadingAnchor)
}
enum WriteOutcome<Receipt> {
    case committed(Receipt)
    case refused(Reason)
    case unknown(RecoveryHandle)
}
```

A fork requires one input and a fresh destination. Merge requires one or more distinct source addresses excluding the destination. Initially support one source into an existing destination. Later permit up to four inputs within one message. A peer reference names one exact cut and conveys no permission. Earlier Spans of the same Timeline have their own pinned self-history option, outside the link graph.

**Grouped input identity.** A multi-source merge has one operation ID, one destination event, one receipt and an ordered list of input links. In request order, input index zero identifies the initial comparison. It conveys no extra rights or precedence. Changing the order changes the frozen intent. Count destination events to number repeated merges in a gap. Count links to list sources. A verified source can be visible in several such events without becoming their owner.

A new merge destination has a single initialization frame containing the first Span and merge inputs. Treat that frame as the sole marker before Turn 1. A later reader can compare any available link when another source has disappeared. Resolve and track retries for the whole event. Never commit a successful subset or resolve its receipt one link at a time.

## Why a round trip works

A verified fork or merge joins an already committed source completion to a **new** destination event. On a single lane the journal orders events. Across lanes the source must have committed before verification and the destination append. These dependencies impose a partial order even for simultaneous opposite merges. No global clock, parent pointer or whole-network cycle check is needed.

A peer reference imposes no ordering. The first release refuses offline creation. Preserve pre-existing links when disconnected. If offline references are later admitted, keep them explicitly unverified, noncausal and grant-free. Consider Plan claiming a future Audit result. Audit subsequently forks from a later Plan Turn. Backdating a connection when that result arrives could make the result its own ancestor. Resolution must append a new event after owner verification. A restored source that no longer matches leaves a historical link with an unavailable endpoint.

## Eligibility and compatibility

Require a compatible owner and a readable journal for a historical source. Require durable writable storage at the destination. A recorded cut remains eligible while newer work runs. A quarantined or ambiguous owner cannot verify a new cut. A valid prefix can still be shown to an authorized reader with its warning.

**Why propose a new major?** A capability flag can gate a new read or a fork command. It cannot make existing major-3 Turn writers supply a reviewed target or honor the original admission window. A caller that reaches an older mutation path could bypass both guarantees. Requiring them on every admission changes the compatibility contract. A proof that all earlier paths are separately fenced would warrant revisiting the major before implementation.

Use the existing protocol-major compatibility check first, then ask the owner which operations it supports. A major-3 peer stays listed as incompatible after the major-4 cutover. No automatic downgrade can silently skip a destination check. A Node without journals can still report the existing history-unavailable reason. Disable links, grants and exact historical comparison there. Retain ADR 0021’s rule that the owner needs a writable journal to admit work. A readable archived Timeline can be inspected or cited. Never write a new result to an archived destination. Require a coordinated upgrade of the Nodes and clients that need to work together.

## Commit and recover

**One writer per destination.** The source owner verifies the cut without writing a backlink. The destination owner records the operation in its journal. No distributed transaction is required.

**A deadline the owner can enforce.** A request can arrive after a lookup reports absence. Before the first submission the client obtains a short admission window from the destination owner. It covers one key and frozen intent, and contains a unique serving generation and a deadline on that owner's monotonic clock. The client carries the same window through routing and retries. The generation changes on restart or writer takeover. A window limits when the owner may start a new commit. A recorded result remains discoverable indefinitely. The owner checks the window under its local reservation, after receipt lookup. No clock comparison between Nodes is involved.

**One submission window per intent.** Requesting a window never writes an event or admits a Turn. Before any send the client selects one response and discards late duplicates. Keep the address, operation or client Turn ID, intent digest and that exact window together in the recovery handle. All client routes share it. The owner binds a window to the frozen intent and admits no fresh attempt under a different window during reconciliation. After a proven noncommit a new decision uses a new ID. If the owner cannot verify an old window or its history, return uncertainty.

1. Route to the reviewed owner. Coalesce matching in-flight requests under a per-key reservation, including creation. Hold no Timeline writer while verifying sources. Reject a conflicting body. Look up `(destination address, operation ID)` and compare a versioned canonical digest of the original request, including its kind, exact inputs in order, requested access, placement and reviewed target. Exclude ephemeral provider routes and the admission window. A match returns the original receipt, even if the source is offline or the destination has since changed. Different content conflicts. An occupied child ID from a different create conflicts.
2. Check encoded budgets, resolve the compatible Runtime and verify each frozen cut with its exact source owner. Permit a later source Turn to run. For grants, verify the current source policy and generation as well. Use bounded deadlines without holding another Timeline's writer. Never wait under a gate for a network call, approval or ACP startup.
3. Serialize **local** decisions with admission on the destination. Recheck the receipt first, then destination identity, revision, open Span, owner lease, lifecycle, writable journal, Runtime and Project eligibility. Validate existing allowed local directories without creating missing ones. Reject a new merge, reference or switch while a foreground Turn runs. Allow privacy restrictions and revocation during execution. A Swift actor alone does not serialize a decision across a suspension. Use one explicit reservation through durable commit and release it on all exits.
4. Sync one composite frame with the digest and everything needed to reconstruct the receipt. Initialization contains identity, title, placement, privacy, first Span and all inputs. A merge contains its links and grant changes together. A switch closes and opens Spans together. Rebuildable indexes reference journal offsets. Publish only after sync. A receipt identifies the committed event. It cannot replace the current permission, placement or activity projection. On fork and merge, `primaryLink` names its first input in request order. Report live gateway or Session readiness separately. Never roll back a committed event because discovery, opening a pane or Session activation failed.
5. **Refused** means no commit is possible for this attempt.

   Absence alone is an observation. To resolve an earlier unknown as uncommitted, the owner must have closed its admission window, drained all accepted attempts under the key and verified the recovered history. No retry may renew an unresolved window. Keep it unknown across later refusals until the owner returns a receipt or rules out all older attempts under that key.

   A lost response, cancellation after submission or write/sync failure can leave the outcome **unknown**. A newline-terminated frame may survive a sync failure. Suspend affected writes, recover under the journal rules and check the original receipt. Within an open window resend only the frozen request under its original key. After proven noncommit require a new review before any fresh submission.

   A torn tail can be discarded after prefix validation. A corrupt committed prefix quarantines the Timeline. Absence on a restored backup proves nothing. Do not promise deduplication across lost client intent or rolled-back storage.

Yakamoz keeps active requests in memory shared across windows. Closing a form cancels observation only after submission. Offer **Check again** for unknown outcomes. Keep this distinct from **Review changes** on a definite refusal. After quitting, recover through the catalog and journal rather than automatically resubmitting an abandoned action.

### Admission of a Turn

Apply the destination and admission-window checks to **every** new major-4 Turn, including routed calls and retries. Preserve the same window on direct and routed paths. First look up the original Timeline, client Turn ID and existing prompt digest. Replay a matching admission with its original placement. Reject conflicting reuse. For an unadmitted Turn, validate the reviewed owner, Span and revision under the same reservation that selects the Runtime and admits the Turn. Bind dispatch and cancellation to the selected instance and generation. Block a competing switch until the Turn ends. If a required activation changes the binding unexpectedly, do not send to its replacement. Surface the actual recorded outcome and require review.

Keep the original prompt digest and ACP version rules. Preserve the expected destination through request normalization and routing. Store it as an admission precondition, separate from the content digest. A lost handoff is reconciled by its original Turn identity using the owner’s admission lookup. An evicted replay or unavailable Runtime is insufficient evidence for another dispatch. A definitive refusal before admission can be reviewed again. Neither path reissues the merge. A new prompt is never dispatched from an ambiguous used Session. The guarantee is one logical admission for an intact key and history. The owner cannot prove whether an external tool already ran when the Runtime stopped answering.

The Timeline journal is authoritative for admission and the exact end. A bounded Turn-log entry is a replay cache. Bind it to the owner, admission position, client Turn ID and digest. Corroborate its terminal outcome before using it. If a newer checkpoint reports success against a restored mid-Turn journal, withhold that replay and report the interruption or uncertainty. In the reverse case recover the evidenced journal outcome even if text replay is unavailable. An orphaned cache entry can signal uncertain execution. It never authorizes dispatch.

## Find and read without disturbing live work

| Proposed operation | Behavior |
| --- | --- |
| `connections(address, after:)` | Combine destination-owned inputs with reverse matches from each reachable Node’s index of links by source address. Return individual links, coverage and per-Node continuations. |
| `seek(SeekTarget)` | Locate the exact Turn start, requested part or marker inclusively by index. Return the match and independent earlier and later cursors. Distinguish an expired page from an invalid anchor. |
| `compare(LinkID)` | Resolve the destination record and the exact source it names. Return both bounded windows or a named endpoint failure. Never silently accept the newest page. |
| `spans(for:after:)` | Page the owner's index by Timeline or by Node-scoped Runtime instance. Include empty Spans, previous bindings and gaps. No transcript scan. |
| `admission(on:clientTurnID:digest:)` | Look up the original admission on the owner, even if live replay data expired or the Runtime disappeared. Return its placement, Span, reading anchor and known outcome, or running, uncertain, conflict or absence on verified history. This operation never dispatches. |
| `destination(address)` | Return a current placement and revision for review. Fetch larger details on demand. |
| `receipt(on:operation:)` | Look up a committed result independently of Runtime readiness or source reachability. A miss proves no more than the lack of a visible receipt. |
| `resolve(handle)` | Check the original operation or Turn against its owner, identity, digest and admission window. Report committed, conflicting, still pending, uncertain or confirmed noncommit. No dispatch or renewed window. |
| `setAccess(link:expecting:scope:approval:)` | Later, verify an existing link’s original cut and current source policy, then change permission for the reviewed consuming Span with a new operation ID. Revocation requires only the consuming owner. No new relationship marker. |

**Backlinks.** Plan's unchanged journal can have fifty forks elsewhere. Query all known compatible owners on opening Links, explicit refresh and after local commits. Each Node can serve a source-filtered index rebuilt from its own destination journals. A cursor binds query, owner, snapshot and position. Snapshot invalidation restarts only that Node and deduplicates by link ID.

Restrict concurrency and page size. Preserve last-known matches as stale, distinguish a timeout from eviction and mark partial responses. Never gate discovery on a local `hasLineage` field. An advertisement can be absent while a listed Timeline remains reachable. Resolve listed-only owners via their provider’s Runtime and confirm identity. Ambiguous ownership blocks action. Rebind a changed provider only to the same verified owner.

**Reading.** Keep the existing Turn-only history projection and its discovery probe. Add an indexed, versioned reading surface for a mix of Turn parts and event markers. Markers belong before, between or after Turns, with separate IDs and no fake client Turn ID. Emit only committed creation, merge, reference and Span boundaries inline. Grant changes update access displays without interrupting Turn text.

Validate cursor version, owner, query, epoch at the original event, admission, part and end mark where applicable. Freeze each bounded read window. Older/newer pages exclude their boundary and retain journal order. Never join disjoint pages by concatenating partial text. On expiration, relocate the exact anchor, or fail explicitly if its evidence changed.

**Limits.** Keep `TimelineStatus`, snapshot and list free of new relationship fields.

An isolated Swift probe used the matching status, list and [payload encoding](https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticProtocol/GnosticWirePayload.swift#L80-L89) sources from both baselines. With 32 distinct Workspace UUIDs, a Runtime UUID, two false flags, no Project and a 256-byte JSON title, status is 1,707 bytes. A one-item list with `nextOffset: 1` is 1,756 bytes. Adding `hasLineage: true` and a 12-character `lineageEpochTag` fits the status but takes the list to **1,807 bytes**. The encoder rejected the list at its 1,800-byte embedded-value ceiling for ASCII, escaped quotes and emoji. This exercises application values only.

**Proposed command sizes.** A second Swift experiment uses illustrative compact keys, full UUIDs, 64-bit positions, a serving generation and deadline, a 256-byte title on creation and a 1,000-byte JSON path for long local Projects. The values below size a design option. There is no released encoder for these commands.

| Operation | Embedded JSON bytes | Fits 1,800 |
| --- | ---: | --- |
| Fork into Scratch, one link | 821 | Yes |
| Fork into a long local path, one link | 1,829 | No |
| Same local fork with pinned access | 1,953 | No |
| Merge into an existing Timeline, one link | 573 | Yes |
| Merge four links into an existing Timeline with pinned access on each | 1,705 | Yes |
| Merge four links into a new Scratch Timeline, link only | 1,458 | Yes |
| Same four links into a long local path | 2,466 | No |

Check the whole encoded request, each reply including cursors and the outer envelope on both carriers. Preflight in the client, enforce again at the Node. Four inputs are an upper bound. An oversized merge must fail before writing. Never split it into several commits. Turn text keeps its separate existing budget.

Keep ordinary pages at 16 items or fewer. Guarantee progress or a named error. The mixed reader can use smaller text parts under its own cursor version.

## Delegated reading

**Policy.** The intended boundary for the agreed v0.6/0.7 trust model is a cooperating single-owner Axoloty namespace. A Node ID identifies the expected owner within that deployment. It does not authenticate a remote caller. The policy governs delegated Runtime reads through Gnostic. It gives no isolation from ordinary trusted clients, the Runtime's own tools or the host account. Signed capabilities and untrusted deployments are separate future work.

Store privacy, sharing policy and policy generation at initialization and on changes. Standard defaults to `networkReadOnly`. `sameNodeOnly` requires a local source with no remote call. Private overrides any other choice and denies all delegated content and metadata, including titles. Either journal being quarantined, unreadable or unclassified blocks delegation. A human authorized to see a private source can explicitly save a link only after disclosure that the source ID and position will be recorded on the destination. Grant-free relationships are absent from Runtime tools. Changing policy invalidates grants at the previous generation. Reopening sharing requires fresh authorization.

**Recovery boundary.** A backup taken after granting and before revocation can restore every matching ID. A generation in that backup cannot prove continuity by itself. For the initial delegated-read implementation bind both owners’ consent to their current serving generations. If either owner restarts, loses authority or restores state, suspend delegation until explicitly reauthorized. Ordinary process restarts are intentionally conservative. Never report a revoked or suspended grant as usable because a Timeline came back online. A source-only network outage within the same generations can recover on revalidation.

**Lifetime.** One active permission per source address and consuming Span, at most 32 including pending approvals and any prior-Span grant. Historical links do not count. A pinned read permits eligible completed Turns through an immutable cut. Follow mode permits later eligible completions, with one frozen upper bound per traversal. It never moves the link. An earlier self-Span grant stops at the previous boundary. Link only preserves existing permissions. Show the actual scope already in effect. Any replacement revokes the previous grant and requires explicit review, including narrowing from live to pinned. No carryover to a new Span.

**Revocation during recovery.** Revoke current access for one source and one consuming Span, including a replacement the operator explicitly agrees to revoke. Serialize the decision with grant changes. Advance the destination revision even if no grant is currently visible. An earlier grant command that has not committed must fail its destination check. A late receipt for an earlier commit cannot undo the revocation. A new grant requires fresh review.

**Delivery.** On every request, including a listing, the source checks its current policy, generation and that the original cut still matches the restored history. Bind cursors to that evidence, grant version and the traversal's frozen upper cut. A changed history suspends delivery. The consuming Node checks the grant ID, scope, consuming Span, Session generation, current Turn and approval. Recheck after any wait. For “Ask on first read”, bind the pending decision to the exact request and Turn. A confirmed Allow authorizes only that grant version in this binding. Deny ends the grant. Timeout, lost confirmation or a cancelled Turn releases no data. Revalidate before accepting another request. A change of scope or binding requires new consent.

### Read-only MCP gateway

The consuming Node offers a separate loopback MCP server, `gnostic-timeline-context`, alongside [the existing Workspace server](https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticACPRuntime/WorkspaceMCPGateway.swift#L354-L360). Give the two servers distinct identities and independent capacity. Only the Node contacts the source owner. The Runtime selects a grant ID from its own authorized list. It cannot supply an arbitrary Node address, use another grant, follow nested links or request writes.

| Tool | Bounded result |
| --- | --- |
| `timeline_list_grants` | Current visible grants, source labels, scope, approval and effective availability |
| `timeline_spans` | Permitted Span summaries within one grant, omitting Project paths and Session IDs |
| `timeline_history` | Eligible prompt text, assistant text and outcome labeled with source and Turn |

Apply the grant before computing pages, counts and cursors. Exclude separate tool state, reasoning, raw updates, filesystem fields, links and permissions. Ordinary prompts and answers can themselves mention sensitive data or paths. Show that fact before granting access. Treat returned text as untrusted quoted material.

Check the source again at page release and the consumer after fetch immediately before local delivery. Drop any reply invalidated at the consumer. This does not retract a page already released across the network or erase text from a model's existing context.

Use bounded concurrency, per-request deadlines and cancellation. A remote fetch or first-read approval must leave Workspace tools responsive. Bind each server to its own identity and Session. Report readiness separately as ready, pending next Turn, resumed, unavailable or ambiguous. Changing tools can cause ACP resume. Before first use, a grant is pending until the reviewed Runtime and Span have a confirmed Session. A replaced Session never silently inherits permission.

Preserve the complete MCP server list on `session/new` and `session/resume`. A grant can be recorded while the server is still unavailable to the Runtime. [Existing refresh behavior](https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Documentation/Compatibility/0.5.0.md#L44-L69) varies by Runtime. Do not infer a successful reconnect from an updated configuration. Revocation takes effect on the gateway immediately even if a Runtime still lists a stale tool.

## Switching and recovery

A switch changes the placement on the owning Node. Require an idle Timeline, allowed Runtime and valid Project. Manifest restrictions remain authoritative. Treat explicit manifest placement as fixed unless the operator enables changes. Recover mutable placement from the journal. Missing instances or incompatible configuration leave the Timeline visible and blocked. Rebuild registry and backend projections against that same choice.

A new Span records desired placement before lazy activation. Project changes require a fresh Session. The same Timeline retains its Workspace attachment intents and reevaluates effective availability. A fork starts without them. Switching from A to B and back to A can resume only the same concrete Session, Runtime instance, launch configuration and exact working directory after positive confirmation. Scratch alone does not identify a directory. Show that A served Turns 1–4 and 9, with an intervening gap. Never infer that A saw Turns 5–8 from a high-water mark or from permission to read them.

Record pending activation, live, resumable, lost or ambiguous state. A definitively lost used Session requires an explicit fresh start with a new Span. A failed or uncertain resume of a used Session blocks prompts until reconciled. An unused Session may be replaced with no claimed context. Record the changed binding, expire old grants and recheck before dispatch.

**Native fork is a separate future capability.** The [pinned ACP v2 declarations](https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticACPWire/ACPv2Protocol.swift#L8-L39) at `39ae6a2` do not declare `session/fork`. Require a reviewed schema update, advertised support, compatible Runtime and Project placement, a verifiable match to the selected cut and recovery from an unknown result. Never silently fork the current head instead.

## Migration and module boundaries

Keep historical storage decoding independent of live major validation. Under exclusive state ownership, identify formats before payload decoding. Read original journals, Turn logs and compacted checkpoints without opening them as writable stores. Decode historical nested updates under their recorded major. Preserve original prompt digests, ACP tags, raw frames, epochs, sequences, order, outcomes and attachment intent. Reconstruct only evidenced legacy boundaries. A gap in legacy evidence stays unknown. Confirm private/default identities from authoritative inputs before assigning standard policy. Never infer permission from a restored `false` alone.

Project supported historical updates into major 4 for live replies, including nested ordinary and compacted updates. Preserve the archived originals. If projection is impossible, return replay unavailable and keep the authoritative admission. Never send incompatible major-3 values over a major-4 response or dispatch the prompt again.

Stage a separate state home, validate the journals and Turn log as one set, sync and publish one durable selection. The parent of an explicit `--turn-log` file is also a state home. Preserve that layout and record recovery steps across volumes. Keep traffic blocked during interrupted migration until one validated set wins. Retire the old launch configuration and isolate originals from active scanners. Support rollback before traffic resumes. After new writes require forward recovery or explicit reconciliation.

**Fence the old writer before recovery.** Recognizing a v2 journal filename is too late. An older server can already have compacted the Turn log or created a manifest Timeline. One candidate for a new, separately staged CLI home is a directory at `.gnostic-node.lock` containing a versioned lock file. Both baseline CLIs require opening that path as a writable regular file [before assembling the Node](https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCLI/Commands/ServeCommand.swift#L98-L114). An isolated macOS probe used the original [path resolver](https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCLI/TurnLog/TurnLogLocation.swift#L19-L28) and [lock initializer](https://github.com/phynics/Gnostic/blob/e04b645f317ccfa9cea34fec5b31d9ce8401b11f/Sources/GnosticCLI/TurnLog/StateFolderLock.swift#L21-L38) from both baselines. Each acquired an ordinary home and refused the staged directory with `EISDIR`. This held with `GNOSTIC_STATE_HOME` and an explicit `--turn-log` overriding it. The staged file trees and bytes stayed unchanged.

The probe did not run the full CLIs. Prove refusal with both binaries before publishing that layout. Embedded writers need their own exclusive ownership and preflight. If those guarantees cannot be established, refuse in-place adoption.

| Boundary | What it owns |
| --- | --- |
| GnosticProtocol and GnosticClient | Bounded values, versioned calls, guarded routing, frozen inputs, idempotent receipts, exact seek and partial-query orchestration |
| GnosticCore | One admission decision across TurnService, NodeRegistry and Turn coordination. Journal writer and migration, point lookup, projections, source eligibility and policy |
| GnosticACPRuntime | Instance and Session lifecycle, guarded dispatch, gateway revision and actual delivery |
| [LiveGnosticClientTransport](../../../../../Sources/YakamozNetwork/Transport/LiveGnosticClientTransport.swift) | The one Gnostic import under Sources. Preserve ordinal, part, event identity, owner and failure distinctions in app-owned types |
| YakamozNetwork | Extend [NetworkPanes](../../../../../Sources/YakamozNetwork/Presentation/NetworkPanes.swift) with per-pane reading and a comparison snapshot. Keep active Turns, drafts and permissions shared in [NetworkTimelineStore](../../../../../Sources/YakamozNetwork/Timelines/NetworkTimelineStore.swift). Purge on ownership conflict or network change. Derive lane positions, effective access and coverage as values |
| Yakamoz | Render the projections, route commands and preserve focus, accessibility and reading position. No network content persisted |

## Synthesis decision

Use destination-owned events with read-only source verification. Borrow frozen source cuts, preallocated child identity and explicit policy versions from the alternative in which each source writes an offer before attachment. Durable source offers could improve reverse lookup and shrink large requests, but leave stranded offers after cancellation and require reconciliation on every contributing Node. Source-filtered reads cost one query per known owner. Accept that cost while on-demand lookup remains practical. Reconsider a durable source index only after measuring partial discovery and lookup latency on large fleets.

A global parent tree fails on the first return to Plan. Inferring context from a link conflates origin, permission, actual delivery and model memory. A client-owned graph would lose history on quit and undermine the Node's authority. The proposed interface keeps those decisions and recovery rules behind one operation per intent. The operator retains control over placement, cut, access and the prompt.
