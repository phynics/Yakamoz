# Passed amendments (3 of 3)

Final wording of each. Rejected and withdrawn items are in `ledger-final.md`.


## Gnostic

| Id | Amendment |
|---|---|
| C-02 | Keeper journals Errand, awards and selection; workers journal attempts and cancellation tombstones. |
| C-03 | An offer operation: each Node judges itself and states why it declines. |
| C-04 | Operators declare Node name, tier and each Runtime's model data destination; unknown fails a locality requirement. |
| C-05 | Operation ids on start and `timeline.create`. |
| C-06 | Turn submission returns a receipt at once; no Call held open for the life of a Turn. |
| C-07 | Allowances are split between children, never shared; each limit is labeled enforced or asked. |
| C-08 | An Errand may opt in (default off) to a bounded number of automatic wake Turns that deliver results. |
| C-09 | A finished Turn of an existing Timeline can fill a seat without starting work. |
| C-10 | Selection, context access, synthesis and external writes are four separate decisions. |
| C-12 | Git origin and commit are optional metadata on Git-backed Projects; code results there are Git references. |
| C-13 | Large files that are not in Git stay on the producing Node as `ArtifactRef`, with size, page and retention limits and a "gone" state. Ships later. |
| C-14 | A separate worktree for writing attempts and forks of Git-backed Projects only. Scratch and non-Git Projects work unchanged. |
| C-15 | A fork is its own primitive (link, optional grant). It shares idempotent creation with Errands and has no keeper or seat. |
| C-16 | Handover needs a committed receipt before the successor is activated. |
| C-17 | Approvals are signed by an enrolled client key that carries rights; agents can never approve. Brought forward ahead of "tokens later". (Also Yakamoz.) |
| C-19 | The MCP gateway serves requests concurrently, with deadlines. |
| C-20 | Permission requests carry a completeness mark and full text; chat offers Allow only when complete. |
| C-21 | An Errand Turn may wait longer than 120 s for approval, and sends the deadline. |
| C-22 | Ship `gnostic-chat` as a separate client, Telegram first; the owner Node rechecks the binding on each action. |
| C-24 | The journaling Node runs `notify`; a Node without phone access relays to one named watcher, which also reports lost Nodes. No automatic replacement. |
| C-26 | Several Zenoh connect endpoints only. Peer and router deployment is a separate later decision. |
| C-39 | Seats have identity apart from attempts; selection checks the expected Errand revision, destination head and Span. |
| C-40 | Durable operation lookup by owner and operation id across restarts, with digest conflicts and retired outcomes. |
| C-41 | Journaled reach per Timeline (`this Node`, `fleet`, `may leave`); unknown policy never exports; fresh chat binding after handover. |
| C-43 | `permission.decide` is a signed Call with a journaled receipt. |
| C-44 | Offers are one collected query diffed against the visible Nodes. |
| C-46 | Handover closes the source first and reopens it only on the successor's journaled withdrawal. |

## Yakamoz

| Id | Amendment |
|---|---|
| C-32 | Errand card and composer sheet; worker Timelines stay folded out of the sidebar. |
| C-33 | Network (⌘0) is grouped by tier with literal states; it is not replaced. |
| C-34 | A contribution list paired with on-demand causal lanes. |
| C-36 | `yakamoz://` links navigate on the Mac only and recheck access. |
| C-37 | Chat pairing, export preview, notify settings, handover state. |
| C-42 | One set of delivery states for Yakamoz and chat (draft 2 section 4). (Also Yakamoz.) |

## Proposal

| Id | Amendment |
|---|---|
| C-01 | The Errand is the organizing unit; a swarm is its seats. |
| C-11 | Causal arrows only between verified positions. |
| C-23 | By default a chat binding sends an opaque alias and state. Title, Node name and answers are each opt-in. `this Node` Timelines cannot be bound. |
| C-38 | Order only: Errands before Runtime switching and native fork. `Handoff` and `converge` stay. |
| C-45 | A placement rule is not a secrecy rule; the UI says so; a Node that must not see briefs uses another namespace, and diagnostics warn on a mix. |
| C-47r | The slices in `proposal.md` section 8. |
