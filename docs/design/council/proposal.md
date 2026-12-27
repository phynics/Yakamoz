# Condensation: agents on a fog fleet

Council proposal (Claude Opus, Gemini Neon, GPT Astra), after three rounds. Design only: nothing here is
built. `ledger-final.md` lists every amendment and its vote. Gnostic facts were read at `8ec79e76`,
Axoloty at `5af91d0b`; Yakamoz pins an older Gnostic release. Draft 2 scores: 8, 8.5, 8.5.

## 1. Paradigm

Organize the work, not the agents. An **Errand** is a brief, the positions it may read, named **seats**,
an allowance and a done rule, opened from a Timeline. A **swarm** is the seats of one Errand and ends
with it. No scheduler, leader, agent tree or consensus. The fog rule: decisions sit where the facts are,
and the system says plainly what it cannot see.

## 2. Records and authority

| Record | Writer | Holds |
|---|---|---|
| Errand | keeper (Node of the opening Timeline) | brief, seats, allowance, done rule, revision, awards, selection |
| Seat | keeper | identity apart from its attempts; can be empty, filled by an existing finished Turn, or retried |
| Attempt | worker Node | operation id, request digest, Timeline, Turn, outcome, cancellation tombstone |
| TimelineLink, ReadGrant, Span | the Timeline's Node | as in the starting thread |

- Agent = a Timeline whose Runtime works. Subagent = a Timeline started for a seat. Swarm = the seats.
- The keeper is a single point of failure. While it is away, admitted Turns finish; nobody awards,
  selects or closes. There is no failover. Lost hints prove nothing, so the keeper reconciles open
  attempts periodically and after a restart, by operation id. Create and start each carry one.
- Allowances are split between children, never shared, and labeled enforced or asked.
- Placement: the operator declares Node name, tier and each Runtime's model data destination. A Node
  judges itself and says why it declines. One collected query, diffed against the visible Nodes,
  separates declined from silent. A lossy, truncated or disconnected collection is shown as
  "Incomplete offer list". An unknown data destination fails a locality rule.
- Selection, context access, synthesis and external writes are four separate decisions.
- Causal arrows are drawn only between verified positions.

## 3. Secrecy and authority

- **Every Node on a namespace receives and decodes every Call**, addressed or not, and
  `timeline.history` checks no requester (confirmed in code). A placement rule is not a secrecy rule,
  and the UI says so. A machine that must not see a brief joins another namespace; diagnostics warn on
  a mixed one. A read grant limits what a Runtime is offered, not what a Node can fetch.
- Each Timeline has a journaled reach: `this Node` (no text served over the network), `fleet` or
  `may leave` (may be bound to chat). `fleet` is the default for new Timelines. Existing Timelines,
  including each Runtime's `isPrivate` default one, serve the fleet as today and cannot be exported
  until you choose a reach. A `this Node` Timeline cannot be bound to chat. For
  `this Node`, Yakamoz shows only the title, even on that Mac, because it is always a network client.
- Agents never approve. Approvals are signed by an enrolled human client key with rights. The key lives where no Runtime can
  read it (Keychain on the Mac, a separate system user on the gateway). `permission.decide` is a Call
  with a journaled receipt: accepted, already decided, or expired. It replaces both unsigned paths.
- A remote Workspace owner still trusts a boolean from the caller. Until it verifies the signed
  decision, Errand Turns get no remote Workspace tool that needs approval.
- Chat offers Allow only when the request is complete **and** may be disclosed there; otherwise review
  in Yakamoz. The MCP gateway serves requests concurrently, with deadlines.

## 4. States, on every surface

Delivery, work, reachability and selection are separate facts.

| State | Means | You can |
|---|---|---|
| Not sent | refused locally, before dispatch | retry |
| Checking | dispatched, reply lost; the keeper looks the operation up by id. A changed payload under the same id is rejected as a conflict; retired work is never restarted | wait |
| Not known | the lookup cannot say | ask again, warned that the first may have run |
| Refused | the Node said no (busy, ineligible) | change, retry |
| Admitted | journaled by the worker | open, stop |
| Waits for you | an approval is open | review |
| Answer sent | approval sent, no receipt yet | wait; look up the same decision |
| Stop sent, not confirmed | cancel requested | wait |
| Done / Failed | terminal | use, open, ask again |
| Silent (reachability) | the Node is not visible; its work may continue | wait, ask another Node |

A lost Node is "not visible", never "stopped". Work that writes is not rerun automatically.

## 5. Walkthroughs

**Subagent** (*Plan* on mini asks tower "Which commit broke the reconnect test?")
1. You (or, later, the Runtime by a proposal you confirm) open a one-seat Errand. mini journals it and
   the intent, and answers at once.
2. mini asks tower to create a Timeline with an operation id. tower journals both together.
3. tower admits the first Turn with a fixed client Turn id.
4. A Channel hint wakes mini; mini reads the outcome and journals the Result with its position.
5. **Use in Plan** first commits the selection against the expected Errand revision, destination head
   and Span (a change forces a fresh preview), then quotes it into the composer. You edit and send.
   Automatic wake Turns are opt-in and counted.
Fails: tower away → "may still be working"; lost reply → Checking; decline → reason on the card.

**Fork** (on Turn 14 of *Frame plan*, try a delimiter instead)
1. **Fork from Here…**, pick Node and Runtime, write the first prompt.
2. `timeline.fork(operation id, position T14, read grant or none)` creates a linked Timeline. No keeper,
   no seat. For a Git-backed Project, a writing fork gets its own worktree.
3. Later: **converge** links it back; an ordinary handoff Turn carries the conclusion.
Fails: a granted fork can read Turns 1 to 14 but does not remember them; a link-only fork reads nothing. Source away → reads fail.

**Handover** (laptop to mini)
1. Same Node: switch Span. Other Node: **Continue on mini**, review the note.
2. With the source idle, the laptop journals *handing over* and refuses new Turns.
3. mini creates an inactive successor and returns a receipt.
4. The laptop journals *handed over*, then sends *activate*.
5. Reopening needs mini's journaled *withdrawn*. mini serializes it against admitting its first Turn and
   refuses it from the moment of admission. Withdrawal is
   final: a late *activate* is rejected. If mini is away the laptop stays closed; you can fork instead.
The laptop says "Keep this Mac awake" until mini confirms, and resends *activate* after waking; mini
shows "Waiting for the laptop" and offers a fork. Open Errands do not move: their keeper stays the
laptop, and the handover sheet lists them.
Fails: at most one Timeline is ever active, sometimes none. The note must stand alone.

## 6. Chat gateways and notify

`gnostic-chat` is a separate client process on an always-on machine, outbound connections only,
Telegram first, then Discord. It stores bindings and receipts, not history.

| Step | Telegram / Discord | Behind it |
|---|---|---|
| Pair | one-time code from Yakamoz | numeric user id; key with read, reply, start, approve (approve off) |
| Bind | one topic / thread per Timeline | the owner Node rechecks the binding on every action |
| Read | one status card, updated | an alias and state by default; title, Node and answers each opt-in |
| Reply | message = one Turn | client Turn id from chat and message id |
| Start | `/new`, `/errand` | preapproved placement and allowance, then confirm |
| Approve | Deny, Review → Allow | only for complete requests; receipt shown |
| Away | states of section 4 | no queue; messages older than 10 minutes ask before running |

**notify**: the Node that journals an event runs `notify`, text on stdin, no prompt or command.
A Node without phone access relays to one named watcher, which also reports lost Nodes. No automatic
watcher replacement. The sender is chosen before `notify` runs and deduplicates by event id; an
uncertain local send never falls back to the watcher. Titles follow the chat alias rule. `-c` carries a
chat topic link or a `yakamoz://` link, for navigation only. Worker seats get no separate lost-Node
alert. One push can repeat or be lost in a crash; Attention stays the truth.

| Event | Priority |
|---|---|
| approval still open after 15 s; a seat needs your decision | high |
| Errand done or failed; long direct Turn ended; Node lost with work | default |
| no taker after 10 minutes | low |

A successor needs a fresh binding, and a delayed approval is never replayed.

## 7. Yakamoz

Base: prototype variant A (Focus + Lineage). No new top-level destination.

- **Errand card** in the opening Timeline: one row per seat with state, empty seats included.
  Worker Timelines stay folded; approvals always show.
- **Composer sheet** "Ask another Node…", with offers and decline reasons.
- **Lineage lanes** on demand; the card opened wide is the swarm view.
- **Network** (⌘0): grouped by tier, with literal states Looking up, Silent, Offline. Fog is
  drawn as a pattern plus the word, never faded text.
- Chat pairing, export preview, notify settings, handover state. `yakamoz://` links open on the Mac,
  navigation only, access rechecked.

```text
│ You: Get three opinions on the frame format.                 │
│ ┌ Errand · Review frame format ─────────── 1 of 3 · 6m ┐     │
│ │ ✓ Codex    mini    Done: use a length prefix       ▸ │     │
│ │ ✋ Claude   tower   Waits for you           [Review]  │     │
│ │ ? opencode laptop  Silent since 14:02, may be working │     │
│ │                              [Compare] [Stop Errand…] │    │
│ └───────────────────────────────────────────────────────┘    │
```

## 8. Delivery

| Slice | Contents |
|---|---|
| 1 | One seat on a peer you name, opened by you. Idempotent create and start, and durable operation lookup. The peer checks its own eligibility. No grants, tiers, offers or wake Turns; no delegated approval authority. Proven by dropping replies and killing the keeper and worker, on MQTT and Zenoh. |
| 1b | notify, permission completeness mark |
| 2 | Several seats, offers, fork, handover, async submit, concurrent gateway, reach. Signed approvals land before any writing seat or worktree. |
| 3 | Chat, wake Turns, longer approval waits |
| later | Runtime switching, native fork, `ArtifactRef`, several Zenoh endpoints |

Errands are built before Runtime switching and native fork. `Handoff` and `converge` stay.

Wire limit: only `turn` and `turn.replay` may exceed the small Call budget (about 2 KB). A long brief
travels as the Turn prompt, or the Errand operations must join that list.

No Axoloty change is required.

## 9. Open questions for the owner

1. May an agent open Errands, or only you at first?
2. Which providers may receive code, prompts and measurements? Does any work stay on your own models?
3. Which machines are always on, and which runs the chat gateway and watcher?
4. May answers leave for Telegram or Discord? May Allow work from chat?
5. Do you accept signed approvals now, ahead of "tokens later"?
