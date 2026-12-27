# How the workbench behaves

> **Archived V3 study.** Use the [Lineage plan](../../README.md) for current decisions, terms and scope. The study describes simulated behavior and proposed contracts.

[Proposal overview](README.md) · [Node contract](contract.md) · [Acceptance scenarios](validation.md)

This extends the [current Mac design](../../../ui-direction.md) for a person reading, comparing and directing work across Nodes. The transcript is the default. Lineage explains the history of a decision. Network explains placement and shared resources. Both lead back to the same reader.

## A connection has two ends

At the exact Turn a fork leaves, show a quiet line **Audit branched here · Compare**. At Audit’s creation, show **From Reconnect plan · Turn 4**. A merge back has a similar pair, **Brought into Reconnect plan** and **From Audit · Turn 5**. One end is the destination's recorded event. The other is a projection of that same link shown at the source. No duplicate event is written on the source.

- **Open** follows a link to the cited Turn or event. The title is the Timeline's live title when available. The source Runtime at that Turn can differ from its current Runtime.
- **Open Beside** targets pane two. If the target is already visible, focus that pane and move it to the cited position. If pane two is occupied, label any replacement explicitly and retain its Back entry. Offer **Compare** to guarantee both ends are visible.
- **Compare** temporarily aligns the exact source and destination. If both panes have earlier content, show enough to read the preceding answer at the destination. Cap the offset near one third of the pane so the selected result stays in view. The fork destination is always the creation marker, including after the first Turn. A merge ends at its marker, including before Turn 1. Two merges after Turn 12 are labeled “after Turn 12 · first” and “after Turn 12 · second” in destination journal order.
- **Reference** later saves a noncausal pointer. It appears in Links and at the destination marker. Following it is ordinary navigation. References can form cycles. No automatic traversal or access follows from a reference.

A brief summary is enough in the transcript. The **Links** menu lists incoming results, known forks and returns, peer references, access for this Timeline and **Show Lineage**. Keep it available in the Timeline menu even on a new unlinked Timeline. Never label a Timeline “Root”. Before discovery completes, say “Checking connections…” or “3 known links · 1 Node unavailable”. A zero from a partial search means “No links found yet”.

## Fork, bring back and send

**Go to Turn…** (⌘J) opens from the position above the composer or the Timeline menu. Enter an ordinal in the active Timeline, even outside the loaded pages. Preview the matching prompt and outcome. Open the exact Turn on Return, with Back available. A missing or changed Turn leaves the reader and its history untouched. A running or interrupted result can be inspected. Only an eligible completion can become a new link.

**Fork from Turn 4…** is available beside the result, in its context menu and from the keyboard. Only an eligible committed result enables it. If the newest Turn is still running, earlier eligible results remain usable. Show the status and a reason for disabled cuts.

1. Keep the chosen Turn visible with its prompt, answer and Runtime. Verify the original admission and end record against the committed preview. A different result carrying the same number cannot replace it. Choose a title, destination Node and Runtime, and Project. Reuse New Timeline's Runtime-specific folder lookup. Changing the Runtime clears the folder selection and ignores late results. Default to a clean Scratch Project. Initially accept only existing allowed local directories. For a local folder say “Other Sessions using this directory can change the same files.” Scratch provides a fresh starting directory and no filesystem sandbox.
2. Show “No files or Workspaces are copied. Audit starts with no messages.” Reaching a remote Workspace later requires a separate attachment. In the read-enabled increment add a per-source scope picker. Display the receiving Runtime and the effect of the choice. Check the encoded command before confirmation. If it is too large, show what would fit and keep the current fields. Offer a shorter title, Scratch or a smaller explicit selection. No automatic truncation, Project change or partial merge.
3. **Fork & Open Beside** preserves Plan's draft and position. The new Timeline opens on the origin marker. Offer **Write handoff** and an empty composer. Keep the origin visible even when the Timeline has zero Turns. A successful fork stays created even if opening its reader fails. **Open Audit** retries the read.

**Bring into…** starts from any eligible result. Offer the other visible Timeline first, then directly linked Timelines, peers sharing a Workspace and other matches. **Merge into here…** in Links starts from the destination. Both use the same review. Bind the source to its chosen Turn. Offer a change of cut with a short preview, current head and status. “Latest completed” resolves to a number before confirmation. A later Turn never substitutes itself. If the operator chooses an earlier result in **Bring into…**, reveal its receipt at that Turn and put the previous view on Back.

Show “Audit · Turn 5 → Reconnect plan · after Turn 12”, the current receiving Runtime and “Records this connection. No message will be sent.” **Record merge** appends to the current end. Reading Plan Turn 4 does not insert a marker into the past. The user can cancel right up to submission. During a busy destination offer to return to the review when it becomes idle. There is no automatic queue. If the reviewed destination changes, retain the choices, show the new end and require a fresh confirmation.

**Keep the receipt in reach.** If Plan is pinned at Turn 4, its new marker after Turn 12 is offscreen. At the initiating result and in Links, show “Recorded in Plan after Turn 12 · No message sent” with **Compare**, **Show marker** and **Write handoff to Plan**. For an uncertain fork or merge, show **Check again** in those places across windows. Prevent another submission of the unresolved intent. When a late reply arrives, keep the current reader or comparison in place. Offer **Show marker** or **Open fork**. Refresh effective permissions independently.

**Write handoff** opens a separate, initially empty text field attached to the destination. Name the destination, current Runtime and effective access. Offer the operator a preview of the verified source answer. **Insert selection** copies only the explicitly selected text into the editable message. **Insert answer** copies the whole answer when no range is selected. Omit these actions for a private, unavailable or changed source. Never append history silently. Enforce [the ordinary UTF-8 budget](../../../../../Sources/YakamozNetwork/Presentation/NetworkComposer.swift) without truncation. On Send, submit precisely the visible text as an ordinary Turn.

Preserve the existing composer draft, including edits from another window. Closing an unsent handoff offers to keep it in memory or discard it. Resume from the link marker. Keep at most one staged handoff per destination, asking before replacing an existing one. “Sent as Turn 13” requires a confirmed admission. The association with a link is held in the window session. After relaunch show only what the journal proves.

A refusal before admission keeps the text editable. Review and send again only on a deliberate action. A lost reply may mean the Turn is already running. Hold its reviewed text read-only and offer **Check original Turn**. Ask the destination owner, even when the source is offline. Disable another send to that Timeline until resolved. Confirmation offers **Show Turn** and leaves the reader in place. An unavailable replay cannot trigger another send.

## Combine several results later

Open **Add another result** from a merge review. The current source, cut and destination stay selected. Choose up to four distinct source Timelines. Each row names the Node and Runtime at the selected Turn, shows its prompt and answer and offers a different eligible Turn or Remove. A newer Turn waiting for approval stays in Attention. Name its number so the operator can tell which Turn is waiting. No input is the primary branch.

Exclude the destination from the inputs. **New Timeline…** allows a fresh destination on another Node. Name its Runtime, Project and any pane it will replace before confirmation. A new Timeline opens on a single marker before Turn 1, with no inherited attachments or messages. For an existing destination keep the panes in place and offer **Show marker**. Show any earlier access for each input. Start with link only. If a single-source review already includes new access, require an explicit return to Link only before changing modes. Offer separately reviewed grants on the resulting links.

Confirm the number of inputs and destination together. A failed verification names the source, keeps the selection and writes nothing. A lost reply leaves the entire group unresolved under one operation ID. Recovery reveals all its inputs together.

At the marker, each input has **Show result** and **Compare**. In Compare, **Result 1 of 2** steps through this marker's inputs in selection order. Keep the destination pane on the same side and at the same event. A missing peer disables its own comparison. A different available peer remains readable. One **Return to reading** restores the panes as they were before the first comparison.

**Write handoff** belongs to the marker. **Choose a result to quote** changes the preview without replacing the editable text. Inserting text from two answers and pressing Send once creates one Turn. The ordinary draft remains separate. A private or unreachable input still identifies the recorded link and offers no automatic insertion.

Keep the marker identity and all source permissions visible while switching excerpts. State which saved handoff would be replaced, including its marker ordinal, contributing Turns and a preview of the text. Report a confirmed send once at the marker. At each source offer **Merge handoff · View Turn** to inspect the actual prompt. The presence of a source link cannot tell a reader whether its text was shared.

## Reading and returning

| Situation | Rule |
| --- | --- |
| Historical position | Pin a separate read window. Show “Viewing Turn 4 of 12 · Latest” and “Sends next to Reconnect plan · Codex”. New output, other windows and a change in height do not pull it to the end. After the operator sends here, reveal that Turn in this pane. |
| Jump in a pane | Save the previous selection, event or Turn part, visible offset, follow state and focus. Resolve the new anchor before changing the view. Back and Forward use ⌘[ and ⌘]. A jump to an already visible peer uses only the receiving pane’s history. |
| Duplicate on Back | Keep both panes in place and offer **Show in other pane** with the exact anchor. Do not consume the blocked entry or silently exchange pane contents. |
| Compare | Save both panes once, including their stacks, hidden second pane, active pane, map position and focus. Resolve both endpoints before displaying either. Keep a stable pair order. Previous and Next step among links for this pair, naming the selected connection. **Return to reading** or Escape restores the frame. This snapshot contains positions, never copies of drafts or Turn state. |
| Interrupted comparison | Attention or Network can interrupt it. Return resumes the comparison. An unrelated navigation explicitly exits it before applying the new destination. Closing a Timeline, owner conflict or network change purges invalid entries, including saved comparison state. |
| Anchor unavailable | Stay put. Distinguish loading, offline, missing, incompatible, ambiguous, changed history and an unavailable part. Offer Retry or explicit Open latest when possible. A late result after Cancel, Close or another jump cannot navigate. |
| Normal window behavior | Sidebar changes pane one. Open Beside changes pane two. Inspector and commands follow the active pane. Windows share a Timeline’s draft, pending request and Turn. Restore only the existing object IDs and window settings across launches. |

Report a completion or missed approval as seen only once its relevant result is visible in the front, active window. Visiting the same Timeline at a different position cannot clear unseen work. A changed Runtime or Session binding leaves a draft intact for review before sending. Check the binding again at the Node.

## Lineage and Network

The study considered three defaults. The transcript gives two readers and an unrelated approval room to stay visible. A permanent relationship rail displaces the global list. A permanent canvas reduces the space for comparing answers. Keep the transcript as the default, with an expandable map and direct access to shared resources.

- **Lineage** opens above the reader, centered on the chosen Timeline and its directly connected peers. One continuous horizontal lane per Timeline. Use a fork curve, a diamond for each merge and a labeled boundary for a new Span. A single merge from multiple sources has one diamond. Selecting a milestone opens its exact position. Selecting a connection offers Compare. Keep the map centered on the original neighborhood until the user explicitly recenters or expands it.
- Order by journal sequence within each lane and by verified source-before-destination constraints across lanes. Assign each visible event one column after its latest predecessor, keeping ties on independent lanes. Add missing earlier/later indicators for omitted intervals. Horizontal distance has no time meaning. Keep rows stable and new lanes below existing ones during refresh. **Expand** adds the next connected peers and **Direct only** restores the original neighborhood. Center the selected event after relayout. Invalid, incomplete or contradictory edges stay in the list with an explanation outside the ordering calculation.
- **Network** (⌘0) groups by Node. Select a specific Runtime instance to see current Timelines and, later, prior Spans separately. Two installations called Codex are distinct. A Workspace shows its owner, access, effective status, tools and known attached Timelines across Nodes. Mark partial coverage and distinguish attachment intent from usable tools. A listed-only Timeline may be reachable yet unable to use a remote Workspace. Only the Timeline's Workspaces menu attaches or detaches. Sharing a resource never draws a causal arrow.
- **Quick Open** (⌘K) with an empty query keeps approvals, running work and recent selections first. Typed searches promote matching direct peers, then shared Workspaces by name. Return opens and Option-Return opens beside. The merge picker uses only eligible sources or destinations and explains disabled rows. The Inspector remains observational.

## Access and interruptions

Separate what **you can open**, whether **this exact position still matches**, what **the consuming Runtime may request**, and whether **its Session can use the tool now**. For example, “Audit offline · access revoked” is meaningful. When Audit reconnects, a human jump may work while the grant remains revoked. A missing advertisement alone proves nothing about availability.

In Links, manage access on the consuming Timeline. An existing link can gain, narrow or lose access for the current Span without creating another merge. Changes require a new review of the source, scope, destination and current Session. Show **Link only**, **Through Turn 5** and later **Follow completed Turns**. Default to Link only. Reset the selection when the source, cut, destination, receiving Runtime or Project changes. Keep the receiving instance and selected limit next to the confirmation button while the operator scrolls. Preview which completed prompts and answers fall inside the proposed limit before granting access. A cancelled Turn stays visible to its human reader and is absent from that preview. Explain that allowed text may contain sensitive details. Say “Already follows Audit” if that Span has wider permission. Choosing Link only grants no additional access.

A separate **Revoke access** stops future gateway reads and leaves the connection in place. When the reply to a grant or a merge containing one is lost, show **Read access unconfirmed**. Offer to revoke current access for that source in this Span even if there was no earlier visible grant. This includes any replacement that may already have committed. Explain that delivered text can remain in the Session. Say “Can request” until there is evidence of delivery. Never claim the model understood the text.

Switching Runtime or Project is an explicit choice in the current Runtime menu. Show the Node, concrete Project, current Workspace intents, expected Session behavior and which access ends. Offer a separate opt-in to earlier Turns. A different Node leads to Fork. Display actual activation, gaps or ambiguity after the operation.

Provide Attention inside any blocking review, including via ⌘1.

On return, focus the review summary. Show the previous and current end, naming the exact source, Turn and marker if another merge arrived in the same gap. Include any changes to placement, attachments or effective access. Default new grants to **Ask on first read**. For that approval name the consuming Runtime, source, limit and whether the scope includes future completed Turns. Explain that Allow covers later reads in this binding and Deny ends that grant. Opening Attention preserves the review’s fields and revalidates them on return. **Allow** and **Deny** need a deliberate focused action, with neither preselected. Keep “Answer sent” until confirmed. A decision, cancellation request or revocation never ends a Turn by itself.

If the approving Node is offline, disable decisions until revalidated. If only the resource owner is unreachable, explain why the read cannot succeed. Preserve Deny when the approving Node can confirm it.

## Sizing and accessibility

Select by owner and instance IDs. Lengthen colliding Node prefixes. Distinguish same-named Runtimes on a Node or identical Timeline titles with short IDs. Keep identifying suffixes visible and spoken even if titles truncate.

At 360 pt per pane, keep title and navigation on the first line, current Runtime, short Node ID and Links on the second. Collapse Workspaces to a named symbol and put Span history under Runtime. Give the full title and IDs on demand. Hide Inspector, then collapse the sidebar to preserve two 360 pt panes and a divider. Below that width use a single visible side with an explicit switch and keep the comparison frame intact.

Offer an equivalent **List** for every map action. In the map, ↑/↓ changes lane, ←/→ moves between milestones, Return opens and Option-Return opens beside. Keep these keys local to the map. Announce both endpoints, action, position, access and availability. Restore keyboard focus after a popover or comparison. Use shapes, symbols and text with color. Test dark appearance, Increase Contrast, Reduce Motion, long titles and VoiceOver.
