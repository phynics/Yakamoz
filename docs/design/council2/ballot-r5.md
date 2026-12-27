# Ballot, round 5 (final vote)

Merged from r4-opus.md, r4-neon.md and r4-astra.md. Read the named proposals for the exact text.
Where ids share a number (a, b, c), vote yes on at most one, or on none.

| Id | Needs | Change | Source text |
|---|---|---|---|
| D01 | 2/3 | Part 3 build order follows C03a, with acceptance checks from any of the three proposals. A takeover before remote Executors exist shows the moved Timeline on hold. | O-c1, N-c2, A-c12 |
| D02 | 2/3 | Remove the failed MQTT-to-Zenoh bridge from Part 2. | N-c1, O-c6, A-c10 |
| D03a | 3/3 | Write locks on close: admitted changes keep their lock until the outcome is recorded; an unknown outcome stays locked until a person checks the files and unlocks them. | O-c2 |
| D03b | 3/3 | Write locks on close: an admitted change blocks conflicting writes until it finishes or the Workspace owner reconciles it; an unreachable owner must confirm before reuse. No manual unlock. | A-c1 |
| D03c | 3/3 | Write locks on close: future rights end at once; admitted changes stay serialized until drained or reconciled. | N-c3 |
| D04 | 2/3 | Closing an unknown Turn is not preselected and warns that changes can still happen and repeats can change things twice. | A-c3 |
| D05 | 2/3 | A missing attached Workspace puts the Timeline on hold, until it returns or the person replaces or detaches it. | O-c3, N-c5, A-c6 |
| D06a | 3/3 | The person who started a move may fork from a complete, verified staged copy. | O-c4 |
| D06b | 2/3 | A staged copy, retained journal or transcript never permits a fork; only an explicitly placed copy does. | A-c4 |
| D07 | 3/3 | One Node may join an MQTT and a Zenoh network under one identity and forwards nothing between them. | O-c5, N-c10 |
| D08a | 2/3 | One label table for Parts 1 and 2, with "Change Executor…". | O-c12 |
| D08b | 2/3 | Neon's label replacements, with "Use Another Executor…" and reach labels. | N-c4 |
| D09 | 2/3 | With a saved key, OpenAI API is preselected on iPhone, with destination and cost shown before first use; the bar names it; nothing switches silently. | A-c11, N-c6 |
| D10 | 3/3 | `workspace.write` gets a stated size budget. | N-c7 |
| D11 | 3/3 | `timeline.move` refuses a Timeline whose reach is this Node. | N-c8 |
| D12 | 2/3 | Pairing shows its own message when no MQTT broker is configured. | N-c9 |
| D13 | 3/3 | The iPhone Workspace accepts the new holder after a takeover; staged, released and snapshot copies never count as a local holder. | A-c2 |
| D14 | 2/3 | A seat whose holder is gone cannot be mended elsewhere; offer Wait or a fork from an authorized copy. | A-c5 |
| D15 | 2/3 | One delivery vocabulary: Not sent, Checking, Accepted, Working, Refused. | A-c7 |
| D16a | 3/3 | A large update is sent as byte ranges; above the holder's maximum it becomes a marker. | O-c10 |
| D16b | 3/3 | A large update may take its own page up to the event limit, and byte pages beyond that. | A-c8 |
| D17 | 2/3 | The Share sheet lets a required folder be selected and says that history may already hold its text. | A-c9 |
| D18 | 2/3 | Timelines made on iPhone start as "Only on this iPhone" and are listed in the Share sheet. | O-c7 |
| D19 | 2/3 | Take Over sheet for the period before remote Executors: pick a local Executor and Folder. | O-c8 |
| D20 | 3/3 | Remote tool calls return a receipt at once and have a stated deadline; nothing repeats automatically. | O-c9 |
| D21 | 3/3 | The iPhone's goodbye lists running Turns, so the Mac does not show a hold too early. | O-c11 |

Authors also remove `[open ...]` tags and text for failed items. That needs no vote.
If a whole group (a, b, c) fails, the spec keeps its current text for that point.
