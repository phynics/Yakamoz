# How to verify linked Timelines

> **Archived V3 study.** Use the [Lineage plan](../../README.md) for current decisions, terms and scope. The study describes simulated behavior and proposed contracts.

[Proposal overview](README.md) · [Interaction rules](interaction.md) · [Proposed contract](contract.md)

These are acceptance criteria for future implementation. A browser simulation can expose a confusing interaction. It cannot establish journal durability, actual Session continuity, wire compatibility or native accessibility.

## What the design study exercised

The standalone simulation passed 66 scripted interactions in each of Chromium and WebKit. In each engine 22 states at 15 viewport sizes passed checks for overflow, labeling and focus. The scenarios include a two-source merge while a third Turn awaits approval, four inputs at one marker, a changed destination, lost receipts and a handoff that uses only one of the findings. Firefox failed to launch locally. No human or native accessibility trial has run.

A bounded model explored event order, late delivery, competing admissions, input verification and read authorization. [The contract](contract.md) reports the results of two isolated Swift probes for payload limits and the proposed storage guard. Live transport, migration, Session behavior and production recovery remain unverified.

## Start with the smallest failing example

On Node A, create Plan through Turn 4. On Node B, create Audit from that cut and run one Turn. Return Audit Turn 1 twice to Plan. Give the second intentional merge a fresh operation ID. Retry the first one with its original ID.

Require one Audit, two Plan markers in the same gap and two independent source-to-marker comparisons. No topology action dispatches a prompt. With B absent, Plan still has its two recorded markers. With A absent, B still has its origin. No client owns a copy of either journal.

Record context, acceptance and verification in the owning repository before implementation. Work from the public interface down, one scoped issue at a time. Keep both repositories independently buildable.

Start with a disposable, fresh two-Node fixture and the round trip above. Demonstrate the interaction and exact dispatch counts before changing any deployed storage. Migration is a release gate even if this experiment passes.

1. **Gnostic storage and admission.** Prove upgrade and refusal of incompatible storage on copies. Prove durable receipt lookup and a guarded Turn dispatch against a competing placement change.
2. **Gnostic client and Node.** Prove the online single-source round trip, exact seek, reverse lookup and coverage with two owners. Publish the reviewed wire and package contract together.
3. **Yakamoz transport.** Move the exact dependency in its own change. Qualify both transports. Map events and ownership at the existing boundary. Prove acquisition and cancellation with held replies.
4. **Yakamoz reader and commands.** Prove the complete interaction in two panes and two windows, including approval interruption. Verify with the actual pinned Nodes.
5. **Later increments.** Gate delegated reading, additional relationships, Runtime switching and native forking separately. Run their checks before advertising their capabilities.

## Exercise the user journey

Give a participant a Plan draft, a separate pending approval and this instruction.

> You are at the latest Turn in Plan. Find the decision at Turn 4. Ask Codex on the other Node to check it. Bring Audit’s fifth result back even though its ninth result is newer. Show where work split and what came back. Get Plan’s Runtime to act on the finding without losing your draft. Return to where you were.

Use Plan at Turn 12. Repeat at Turn 47 with a long answer and unlinked Turn 4 outside the loaded pages. Check **Go to Turn…**, Back and a rejected jump. Use two different installations called Codex. Have the participant inspect a remote Workspace’s other Timelines in Network, distinguish attached from usable, return to Turn 4 and choose the intended Node. Audit begins with no attached Workspaces.

Give Turn 5 a finding absent from Turn 9. Require the first handoff to state the retry rule and the second to carry the selected finding. Count zero prompts for fork, merge and navigation, then exactly one verbatim prompt per confirmed Send. Repeat after editing a selected excerpt, with a multibyte message over the negotiated limit and with the source unavailable. No silent quote, truncation or replacement. Preserve the ordinary Plan draft.

Ask the participant to predict what each Runtime will see and which directory it will use **before** confirmation. Count a wrong Turn, wrong destination, unnoticed shared directory, unintended disclosure, overwritten draft, lost approval or unrecoverable reading position as a failed trial. Record where a label or interaction needed explanation. Repeat keyboard-only and with VoiceOver. Include a fresh user and an operator managing concurrent work. Do not infer usability from simulated clicks.

## Block the first increment on these failures

| Exercise | Observable result |
| --- | --- |
| Fork with Plan still running beyond the cut. Change Runtime while Project roots load. | The chosen cut stays fixed. Ignore stale roots. Audit uses Scratch unless an existing permitted directory was chosen. Its origin precedes Turn 1. Zero inherited attachments or prompts. No directory created on rejection. |
| Confirm a merge while Audit gains Turn 10. Then advance Plan in another client during the next review. | The first merge still names Audit Turn 5. The stale destination requires review. No silent change of cut or insertion between old Turns. |
| Submit identical creates concurrently. Lose the reply, restart the destination, disconnect the source and change provider route. | One child, one origin. Same request recovers the receipt before remote checks. A changed body conflicts. Another owner cannot take over. |
| Time out during verification. Send the same key twice. Disconnect the source before a later attempt. | A late refusal cannot resolve the earlier unknown outcome. Coalesce concurrent attempts. Check the authoritative receipt before any fresh verification. |
| Stop during a partial frame, after newline before sync confirmation and after sync before response. | Report uncertainty until authoritative recovery. Recover zero or one complete operation. Require the origin and first Span together. No partial initialization or duplicate prompt. |
| Duplicate the window reply and hold the first submission in transit. Obtain an empty receipt lookup. Resolve with the original handle. Deliver the submission just before the owner deadline, just after, then across restart. Repeat for a Turn. | All routes keep the same window. Absence stays unresolved until that window closes and accepted commits drain. A late arrival cannot commit after confirmed noncommit. Committed retries survive expiry. |
| Restore a Timeline mid-Turn with a newer finished checkpoint, then reverse the skew. | The actual journal end controls history and eligibility. A conflicting or orphaned cache cannot dispatch, create a cut or manufacture success. |
| Mix major-3, major-4, no-journal and quarantined Nodes. Verify the route from a listed Timeline with no advertisement. | Explain each disabled operation. No silent downgrade, fabricated cut or assumption that all Nodes support links. |
| Start opposite merges on A and B together. Hold a remote reply. | Both can verify committed source cuts without waiting on each other's writer. Unrelated Timelines remain usable. A timeout never schedules an automatic future merge. |
| Refuse a handoff while busy, change Runtime and retry. Repeat with a lost reply after admission. | An unadmitted stale request keeps its text for review. An admitted retry finds its original placement and outcome even after replay eviction and Runtime loss. The replacement Runtime gets zero unreviewed prompts. The merge is untouched. |
| Seek with page limits 1, 3 and 16 through two large Unicode answers on the same Node, alternating page reads, then a zero-Turn fork and adjacent markers. Restore the source from mid-Turn. | No repeated or missing part. Measure peak memory and repeated full-Turn reads when the two windows compete for the same cache. A restart preserves a valid older cut. A divergent end blocks the exact jump. A failed comparison moves neither pane. |
| Compare, change window width, send from another window and interrupt with Attention. Close Audit during a held read. | The pinned reader stays put. A later unseen failure stays unseen. Return restores surviving positions, not old drafts. A closed or conflicting identity cannot reappear from a saved stack or late response. |
| Put more than 63 objects on one Node. Hide a still-listed source. Lose another Node halfway through paged discovery. | The source remains reachable. Reverse links show partial coverage even if the source has no local links. A stale continuation restarts only that Node. Other results remain usable. |
| Show two instances called Codex and a Workspace owned remotely. Disconnect the approving Node. | No name-based joins. Attachment and tool availability remain distinct. Disable offline decisions. Revalidate before answering. A confirmed Allow alone does not finish a Turn. |
| Encode maximum IDs, escaped titles, a maximum allowed path, 32 Workspaces, a single input and 100+ links. | Each page and outer envelope fits both carriers. An oversized command fails before mutation. No zero-progress pages, truncated inputs or partial merges. |
| Upgrade the golden v1 journal with ordinary and compacted major-3 Turn logs. Interrupt staging, verification and publication. | Originals survive unmodified. One validated writer set wins. Verify raw frames, digest, unknown fields, positions, recovery and privacy. Decode migrated update replay using a real major-4 client. Launch rc.1 and the development baseline on the clone. Both must refuse before mutating data. Compare exact files. Test both state-home and explicit Turn-log layouts. |

## Prove the later capabilities

- **2. Read grants.** Grant, narrow and revoke on an existing link. Its marker and Turn count stay unchanged. Preview pinned and live scopes before confirmation. Change the receiving Runtime and Project. Require Link only after each change. Drop a first-grant reply and then a replacement-grant reply in separate runs. Revoke current access in that Span, then recover the receipt. It cannot restore the grant. Hold first-read approval and then a remote response. Revoke during each wait. Verify no subsequent consumer delivery. Keep a Workspace tool responsive. Repeat with changed privacy, a private source, unclassified legacy state, quarantine, changed Session, denied decision and an out-of-range cursor. Restore before the cut and after the grant but before revocation, at each owner. Require reauthorization after either restart. A human’s authorized jump still works.
- **3. Relationships.** Combine Audit Turn 5 and Latency trace Turn 2 into Recovery checks while Trace Turn 3 awaits approval. Require one marker before Turn 1, two links, one open Span and no prompts. Compare both inputs and return. Insert one excerpt from each and verify a single handoff. Repeat twice at the same existing destination end. Require two new markers and four new links. Hold a receipt, disconnect one source and retry with both the same order and the reversed order. Only the original intent can recover the receipt. Both links survive. The available endpoint still compares. Merge results from four Nodes with mixed scopes once per-source access ships. Repeat with an oversized command. Check each carrier and cursor. Fail one verification and require zero links. Retry with verified inputs and require one event. Confirm that a second link-only merge never implies an existing live grant ended. A peer reference cycle must not influence layout. An unresolved reference never becomes an earlier causal edge.
- **4. Runtime changes.** Exercise six Spans including an empty one. Try A → B → A with a confirmed resume, a missing Runtime, changed launch configuration, different Scratch directories and an unanswered resume. Show which ranges A served. No new prompt on an ambiguous used Session. A restored Timeline retains its owning Node.
- **5. Native fork.** Test missing capability, inability to select an earlier cut, success and an unknown outcome. Never substitute a current-head fork for an older cut. Require a reconciliation strategy before enabling the command.

## Gather evidence

In Gnostic, extend `TimelineJournalTests`, `TimelineHistoryTests`, `TurnAdmissionJournalTests`, `TurnBusyAdmissionTests` and `TwoNodeMQTTIntegrationTests`. Register new integration suites with both carriers. Record exact prompt counts and text per instance in the deterministic ACP fixture. Select MCP servers by identity and test both orderings. Use the pinned container workflow. Review API changes before regenerating the baseline with `heavy make api-update`. Run `heavy make verify`, `heavy make two-node-smoke N=1`, `heavy make zenoh-smoke`, `heavy make runner-smoke`, `heavy make acp-smoke` and `heavy make container-smoke` for the coordinated release.

In Yakamoz, extend [pane tests](../../../../../Tests/YakamozNetworkTests/NetworkPaneTests.swift), [Timeline tests](../../../../../Tests/YakamozNetworkTests/Timelines/NetworkTimelineModelTests.swift), [mapping tests](../../../../../Tests/YakamozNetworkTests/LiveGnosticClientTransportMappingTests.swift) and [discovery tests](../../../../../Tests/YakamozNetworkTests/NetworkTurnDiscoveryTests.swift). Bind scripted observers to full addresses. Use held replies and an injected clock.

Expand the [live harness](../../../../../Scripts/node-harness.sh) using the [multiclient fixture](../../../../../Tests/YakamozNetworkTests/Live/TurnDiscoveryLiveTests.swift). Start two distinct Nodes in one private namespace with separate state and fixture files. Run two clients. Avoid assumptions about global object counts.

The baseline [Zenoh script](../../../../../Scripts/prepare-zenoh.sh) fetches 1.10.0. Gnostic development qualifies 1.10.2. Match the checksummed SDK and router to the eventual release. Run `make check`, `heavy make verify`, `heavy make snapshots`, `heavy make e2e` and on Apple Silicon `heavy make e2e TRANSPORT=zenoh`. Check the resolved pin and nonzero, unskipped executions. Inspect PNGs and accessibility text for 360 pt panes, long titles, 15 Timelines on one Node, repeated merges, disconnected peers and an unrelated approval. In `heavy make run`, check light and dark appearances, Increase Contrast, Reduce Motion, keyboard traversal and VoiceOver.
