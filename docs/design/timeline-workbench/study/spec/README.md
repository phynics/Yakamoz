# Split work and bring a result back

> **Archived V3 study.** Use the [Lineage plan](../../README.md) for current decisions, terms and scope. The study describes simulated behavior and proposed contracts.

**V3 proposal · 27 December 2026.** Each Timeline is a peer with one owning Node and an ordered journal. You can branch from a specific result, bring a later finding back and jump between the two. Each Timeline can keep working independently. Recording a return requires its destination to be idle.

Keep the transcript front and center. **Lineage** shows where work came from. **Network** shows the Runtime doing the work, the Node it runs on and the Workspaces whose tools it can use. [Yakamoz](../../../../../README.md) remains a network client. The proposals below require changes to Gnostic.

## One round trip

The Reconnect plan is at Turn 12 with an unsent draft. Choose **Go to Turn…** and enter **4**. There, Claude advised checking the original request before retrying after a disconnect.

1. On Turn 4, choose **Fork from here**. Pick Codex on a second Node. Leave **Scratch** selected. **Fork & Open Beside** opens Audit at its origin with zero Turns. The original draft stays in Plan.
2. **Write handoff** in Audit. Enter “We plan to look up the original request before retrying. Does that work if the Node accepted it but its reply was lost?” Review and send. The prompt is the first Turn. A link alone gives Codex no history or files.
3. Audit reaches Turn 9. Its best answer was Turn 5. Choose **Bring into…** on that answer, then **Reconnect plan**. Review the two ends and **Record merge**. Plan records a marker after Turn 12. Audit Turn 9 and Plan's draft are untouched.
4. Choose **Compare** on the receipt shown beside Audit Turn 5. Read Audit Turn 5 next to that exact marker. Step back to the fork to see the original question. **Return to reading** restores both panes in one action.
5. Choose **Write handoff to Reconnect plan**. Choose **View answer and choose text**, then select “Keep the original request ID across retries” in Audit’s fifth answer. **Insert selection** adds it to the editable message. Add “Update the plan and test this by dropping a reply.” Send the reviewed text as Turn 13. The ordinary draft remains available. A failed send leaves the merge intact.

A second pass can return another Audit result. Two separate merges can arrive between the same pair of Plan Turns. Each has a distinct destination event.

## When neither Timeline should lead

In a later increment, Audit Turn 5 explains how to avoid repeating a request. Latency trace Turn 2 shows what happens while one Node is slow. Its third Turn is waiting for approval. Choose **Add another result** during the review and select both earlier findings. Use **New Timeline…** to start Recovery checks on a third Node.

Recovery checks has one marker before Turn 1 with two incoming links. Neither source becomes its parent. Compare the two inputs in turn, keeping the destination in place. Use one editable handoff to quote the parts that matter and ask “How can we show early results without sending a request twice?” The pending approval and both original Timelines remain independent.

## What each action does

| Action | Durable result | What the next Runtime receives |
| --- | --- | --- |
| Go to Turn, Open Beside, Compare | None | Nothing |
| Fork | New Timeline on its chosen Node, first Span and origin link | A fresh Session on first use. No inherited history or Workspace tools |
| Merge | One event on the destination, with one link per selected source | No prompt. Existing context stays subject to the Session's actual state |
| Reference | A saved pointer to an exact result, outside causal ordering | Nothing |
| Grant access | Permission for one consuming Span, subject to the source policy | Ability to request specified history on demand |
| Send a handoff | An ordinary Turn with the text you reviewed | The visible prompt |
| Switch Runtime or Project | A new Span on the same Timeline and Node | Explicitly stated Session continuity and permissions |

**The unit of history is an event.** A fork leaves Plan at Turn 4. Its return arrives after Turn 12. At the Timeline level the links go both ways. At the event level each verified cause precedes its effect. A merge records the connection. It does not reconcile files or combine model memory.

A **Span** records which Runtime, Project and Session served a range of work. The **Project** is a working directory on the Runtime’s Node. A **Workspace** exposes tools and may live elsewhere. Sharing a Workspace or a directory gives two Timelines no claim on each other’s history.

## Product decisions

- Keep the ordinary Timeline list and Attention visible when space permits. Expand Lineage when you need it. A permanent relationship rail would compete with unrelated work and approvals.
- Use **Compare** for one specific connection. The operator can inspect another connection without losing their place or editing the window's normal navigation history.
- Make the first release useful with **link only** and an explicit, separately editable handoff. Show exactly which Turn was chosen, where a message will go, and whether any additional access is granted.
- Keep the agreed trusted-fleet model. Standard Timelines default to `networkReadOnly` when delegation ships. This permits a grant to be offered. It creates no grant itself. Private Timelines deny delegation.
- Preserve user control. No automatic summaries, hidden prompt text from history, remote write access through links, workspace cloning, model memory transfer, nested agent hierarchy or local chat archive.

## Order of delivery

| Increment | User outcome | Prerequisite |
| --- | --- | --- |
| 1. Online round trip | Jump to any Turn, verify placement, fork, bring back one result, compare and send an authored handoff | Storage compatibility, stable positions, replayable commands, guarded Turn admission and exact reads |
| 2. Context on demand | Grant pinned history, approve a first read, revoke, and see effective access | Durable policy and a bounded read-only MCP gateway |
| 3. More peers | Save a reference, select several results, create a fresh destination, optionally follow future completed Turns | Atomic bounded multi-source command and separate per-source review |
| 4. Runtime continuity | Switch on the owning Node and find current and earlier Runtime usage across Nodes | Per-Session recovery and explicit gap reporting |
| 5. Native fork | Continue a compatible Session when the selected cut can be honored | Verified ACP schema, advertised support and uncertain-outcome recovery |

The sequence puts cross-Runtime handoff and delegated reading ahead of native Session forking. Increment 1 already permits a different Runtime or Node on a fork. Changing ownership in place is outside this design.

## Read next

- [Interactions and window behavior](interaction.md) covers the reader, Lineage, Network, access and interruption.
- [Proposed Gnostic contract and rationale](contract.md) defines ownership, event identity, failure recovery, compatibility and the client boundary.
- [Delivery and acceptance](validation.md) gives failure examples, fixture requirements and release evidence.

This is a recommendation for review. It assigns no release numbers or issue numbers, changes no dependency pin and supersedes no accepted ADR.
