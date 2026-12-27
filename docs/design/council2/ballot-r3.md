# Ballot, round 3

## Round 2 result

35 of 47 passed, 12 failed.

- Experience (2/3): passed B01-B15, B17-B20. Failed B16 (push priority) and B21 (build order).
- Gnostic (3/3): passed G01, G02, G04-G08, G10-G13, G20-G23. Failed G03, G09, G14-G19.
- Outside (3/3): passed X02. Failed X01 and X03; they are closed.

The moderator checked two claims: the MQTT keepalive is 30 s
(RuntimeMQTTClient.swift:136), and restart restoration skips a journaled Timeline whose Executor is
not on that Node (NodeRegistry.swift:162-177).

## Open items

Where two options are listed, vote yes on at most one of the pair, or on neither.

| Id | Needs | Resolution |
|---|---|---|
| C01a | 3/3 | Replacing a part is one atomic journal record after each unsettled attempt is resolved, or closed by the person as "result not known" with a duplicate-effect warning and dropped write locks. The prompt is never put back by itself. [was G03; Opus, Neon] |
| C01b | 3/3 | Replacing a part is one atomic journal record, only after settlement and reconciliation of effects. Until then the person can fork from the last verified Turn into separate files. A new Executor gets a fresh Session and history only by a bounded grant. [was G03; Astra] |
| C02a | 2/3 | `notify` pushes at default priority after a hold has lasted 60 s. [was B16; Opus] |
| C02b | 2/3 | `notify` pushes at high after a hold has lasted 60 s, or at once if an approval is pending. [was B16; Neon] |
| C02+ | 2/3 | Chat can mend and fork only with a preset and Confirm, and cannot take over. [rest of B16] |
| C03a | 2/3 | Build order: composition bar and hold screen; change Executor and Mend; take over; iPhone app; remote Executor; shared writing; Errands; chat. Operation lookup (G05) ships with take over, and signed approvals gate shared writing. [was B21; Opus, Neon] |
| C03b | 2/3 | Build order: composition bar and hold screen, with an iPhone feasibility test alongside; remote Executor; Mend; take over; shared writing; Errands; chat. [was B21; Astra] |
| C04 | 3/3 | A running local Node joins and leaves a fleet without restarting its Timelines, and pairing enrolls the device's key. Discovery lives in the apps. [was G09; Opus] |
| C05a | 3/3 | A Node keeps a read-only copy of each Timeline opened from its machine, on by default, labeled "Copied through Turn N". [was G14] |
| C05b | 3/3 | No automatic copy. The person can put a fixed read-only snapshot on a named Node and fork from it while the holder is away. [was G15] |
| C06a | 3/3 | An Errand is part of its Timeline's journal and moves with it. [was G16] |
| C06b | 3/3 | A Timeline in an Errand cannot be taken over until the attempts settle. [was G17] |
| C07a | 3/3 | A chat binding survives a takeover and never a fork; fresh consent is required only when reach widens. [was G18, with Neon's wording] |
| C07b | 3/3 | A takeover pauses the chat binding until fresh consent. A fork is unbound. [was G19] |
| O-new-1 | 3/3 | The iPhone says goodbye when its app closes or locks, so the hold shows at once. |
| O-new-2 | 2/3 | Pairing first checks that both devices can use the same MQTT broker, and never switches the fleet by itself. |
| O-new-3 | 2/3 | iPhone Executors are named with cost and destination: OpenAI API once a key is saved, or Apple's on-device model. |
| O-new-4 | 3/3 | Journal copying uses 64 KiB byte pages and resumes. |
| N-new-1 | 3/3 | A Mac or Ground bridges MQTT to Zenoh for the iPhone. |
| N-new-2 | 3/3 | `timeline.move`, `executor.start` and file reads get stated wire and page budgets. |
| N-new-3 | 2/3 | One-click Take over from an enrolled Mac when the Timeline is idle and already on the fleet. |
| A-new-1 | 2/3 | With the holder gone, show "Holder unavailable - Last seen at Turn N", keep Wait, disable Mend, and offer a fork only from an authorized verified copy. |
| A-new-2 | 3/3 | A cold start restores every held journal and its attachment intent even when the Executor is remote or gone. |
| A-new-3 | 3/3 | A remote Executor's tool requests go through the holder; the Workspace Node checks the holder and scope and refuses direct calls. |
| A-new-4 | 2/3 | Before joining, "Share with Mac" lists what becomes visible and offers "Stay Local". |

Read the full wording of new items in the r2 reports.

## Spec parts

The spec is `spec/1-experience.md`, `spec/2-fleet.md` and `spec/3-protocol.md`.

| Part | Author | Contents |
|---|---|---|
| 1-experience | Opus | Words, the model, every screen and message, walkthroughs S1, S2, S3 and S5 |
| 2-fleet | Neon | S4, S6, S7: composing across machines, subagents and Errands, forks and handovers, Discord, Telegram, notify, and the iPhone app |
| 3-protocol | Astra | Gnostic and Axoloty changes, records and Calls with sizes, ordering, failure and recovery, safety, build order with acceptance checks |
