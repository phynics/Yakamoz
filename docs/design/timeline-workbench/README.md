# Reading and linking Timelines

[Timeline composition §8](../timeline-composition.md#8-fork-copies-bring-back-and-handover) governs the product.
This work supports [#102](https://github.com/phynics/Yakamoz/issues/102) alongside the eight delivery steps.
Only L1 is a Mac implementation on Gnostic 0.5.0-rc.1. Later steps depend on reviewed, released capabilities.

## What to keep from V3

Keep the transcript as the main view. Let someone interrupt a long read, answer a request and return to the same Turn.
Keep Lineage collapsed until someone wants to trace a fork or a result. Network shows resource relationships.
Two Timelines using the same Workspace do not thereby share history.

The [original prototype](study/yakamoz-ui-prototype-v3.html) simulates the [December 27 study](study/spec/README.md).
Try **Demo → Show Audit Turn 5**, **Bring into…**, **Record merge**, then **Compare**.
The [interaction study](study/spec/interaction.md), [draft contract](study/spec/contract.md) and
[validation scenarios](study/spec/validation.md) retain the exploratory alternatives and earlier simulation results.
The Mac uses **Executor**, **Folder** and **Bring Back** where the study says Runtime, Project and merge.
The simulation's multi-source picker, default text, storage format, proposed protocol major and assumed availability
of links are outside the current agreement. Its browser results provide no Mac or live transport evidence.

## L1 · Read loaded history

[#134](https://github.com/phynics/Yakamoz/issues/134) keeps separate Back and Forward stacks per pane and window.
The sidebar selects the first pane. Open Beside selects the second. A link to an open Timeline focuses it.
Use ⌘[ and ⌘] in the active pane. Opening a new destination discards only that pane's forward path.
Resolve a saved destination and its loaded Turn before moving. If it is already in the other pane, offer to
focus that pane without consuming the visit. Leave both panes still on a conflict or a missing position.

Follow Latest until the reader scrolls away. Save a loaded Turn ID in memory. A growing answer or a send in
another window must leave that reader alone. Latest and a send from this reader resume following. A missed
decision and the end of an answer have separate visibility checks in the foreground window. Merely selecting a
Timeline cannot acknowledge either. Shared drafts and running work stay in the store. Closing a Timeline discards
its visits. Changing networks clears the reader. Scene restoration still carries only the existing layout and IDs.

Restoration here is to a loaded Turn. Precise parts within a long answer, keyboard focus within a part, remote
jumps and comparison are later work. The current adapter has no verified absolute ordinal. Never number rows
from the loaded slice.

## L2 · Resolve a position for reading

Evaluate a bounded read-only seek independently of new journal writes. Resolve creator-qualified identity,
the verified completed cut (epoch, sequence and prefix digest) and the exact event within a gap.
A missing, ambiguous, changed or inaccessible endpoint leaves the current view in place. Discard late responses
after cancellation, navigation or close. Compare resolves both endpoints before changing either pane. Save both
readers once, including the active pane, stacks, focus, offsets and follow state. Return to reading restores them.
Never snapshot drafts. An older peer keeps ordinary reading and paging.

## L3 · Fork and bring back one result

The owner chose **one authoritative record per link** for [#120](https://github.com/phynics/Yakamoz/issues/120)
and [#122](https://github.com/phynics/Yakamoz/issues/122). The new Timeline records its origin. The receiving
Timeline records a return. Reverse lookup queries authorized holders on demand using rebuildable indexes.
Show incomplete coverage when a holder is away or replies are partial. A gap proves neither absence nor deletion.
Keep the recorded end readable under its own policy. Never reveal local-only IDs, titles or counts through lookup.
Show Busy unless aggregate counts are authorized.

- Only a verified completed result can anchor a fork. Preview its holder, Executor, local Folder and excluded files.
  A Git fork that writes needs an isolated worktree. Workspaces remain separate. A link grants no access. Check a
  bounded grant against the consuming Span on every page. Never resume an old Session on a replacement round trip.
- Recheck authority, term, generation, head and Span when applying a new operation. After a lost reply, authorize
  the retry and match the original operation ID and digest against retained receipts **before** checking a new head.
  Refuse a changed digest. Transfer retains markers, receipts and retired IDs. Rebuild the index at the active holder.
- The handoff is editable and separate from the normal draft. The study's empty handoff with explicit quote insertion
  is a candidate. The choice of initial text remains open. No link sends, grants access, merges files or creates an Errand.
- Use bounded per-holder calls and a fresh correlation per exchange. Prove actual calls, returns and errors on MQTT
  JSON and Zenoh CBOR within the 1,800-byte embedded and 2,048-byte control limits. Check the 256-byte route separately.
  [Gnostic #945](https://github.com/phynics/Gnostic/issues/945) and [#949](https://github.com/phynics/Gnostic/issues/949)
  own contract review. No new Axoloty primitive or Gnostic release is assumed.

**Proof before expanding Lineage.** Keep a draft in Plan at Turn 12. Fork Audit from completed Plan Turn 4.
Audit starts empty. After Audit reaches Turn 9, return Audit Turn 5 twice after Plan Turn 12.
Re-preview the advanced head for the second operation and give it a fresh ID. Retry the first ID.
Require exactly two distinguishable markers, zero implicit sends or grants and the original draft. Compare each
marker and return to both saved positions. Disconnect the recording holder, verify limited reverse coverage,
then transfer and repeat recovery. Exercise stale previews, lost replies and revoked access separately.

## L4 and L5

[#121](https://github.com/phynics/Yakamoz/issues/121) requires a deliberately placed, authorized immutable copy
for an offline fork. A displayed transcript, transfer staging area or former holder cannot substitute.
[#123](https://github.com/phynics/Yakamoz/issues/123) needs a separate successor handover with explicit activation.
Multi-source convergence and delegated reading follow separate contract reviews.
