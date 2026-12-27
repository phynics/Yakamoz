# Ballot, round 2

The moderator merged the round 1 items. Source ids are in brackets; read the source for detail.
`2/3` items change only Yakamoz or nothing. `3/3` items change Gnostic or Axoloty, or are outside
amendments. Vote yes or no on each. For a no, write the wording you would accept.

"Holder" below is the Node that keeps a Timeline's journal (Neon: custodian, Astra: host).

## Experience and model (2/3)

| Id | Resolution |
|---|---|
| B01 | A Timeline is persistent work with one holder, one Executor and any number of Workspaces. It is the primary view, and a bar under its title names each part's machine; clicking a part changes it. [RO-1, RN-1, RN-3, RA-1] |
| B02 | The UI says "Executor" for a Runtime instance. [RO-2] |
| B03 | The UI keeps the Executor's own working Folder apart from attached Workspaces, because its shell works only in the Folder. [RO-1, RO-2] |
| B04 | Opening is following and Send is interacting. Neither moves anything. [RO-4, RA-3] |
| B05 | "Take Over…" moves only the holder, previews what moves and what stays, and has screens for each lost message. Without the Gnostic change it becomes a labeled "Continue in a new Timeline". [RO-5, RA-4] |
| B06 | "On hold" is computed from missing parts. It keeps the draft, turns Send off and offers Wait, Mend… and Fork…. [RO-6, RN-4, RA-5] |
| B07 | Mend handles each missing part, says what a new Executor will not know, and runs nothing until Send. [RO-7] |
| B08 | A late result is shown beside its Turn and never added to the conversation by itself. [RO-8] |
| B09 | "New Timeline" picks holder, Executor and Workspaces separately; on older Nodes holder and Executor are locked together. [RN-5, RA-7] |
| B10 | The holder defaults to the Executor's machine. [RO-9] |
| B11 | Network gets the switch Machines / Executors / Workspaces; the sidebar stays a list of Timelines. [RO-10] |
| B12 | Before a second Timeline writes a Workspace, the person chooses own copy (Git default), take turns or read only. Conflicts and the lock holder are named, and unsandboxed shell access is labeled. [RO-11, RN-6, RA-8] |
| B13 | A busy Executor refuses, naming the Timelines that use it. Nothing is queued. [RO-12] |
| B14 | Errands are an optional inline layer. A seat on hold is mended like any Timeline and does not hold its Errand. [RO-13, RA-9] |
| B15 | Fork and Converge work without any Errand or delegation. [RA-6] |
| B16 | Chat can mend and fork only with a preset and Confirm, and cannot take over. `notify` pushes at high when an active Turn goes on hold. [RO-14, RN-8] |
| B17 | On iPhone, a new Timeline is local with a built-in Executor. Where that is not available, the phone offers remote creation or an unsent draft. Locking the phone puts it in the S3 case. [RN-2, RA-2] |
| B18 | The "phone" flows are proven first with a laptop that leaves. [RO-3] |
| B19 | A phone and Mac join through "Nearby" discovery and a one-time code, not typed addresses. [RN-7] |
| B20 | Where a Node lacks a capability, Yakamoz hides or disables the action and states the fallback. [RA-10, RA-11] |
| B21 | Build order: composition bar and hold screen; change Executor and Mend; take over; remote Executor; shared writing; Errands; chat. Replaces C-47r. [RO-25, RA-12] |

## Gnostic changes (3/3)

| Id | Resolution |
|---|---|
| G01 | A Timeline keeps its identity and changes holder: copy, digest check, irrevocable release by the old holder, verified activation with a higher term. [RO-15, RN-10, RA-17] |
| G02 | A holder can use an Executor on another Node, with journaled attempts and ordered updates. [RO-16, RN-11, RA-16] |
| G03 | Replacing an Executor or Workspace is one atomic journal record, allowed after unsettled attempts are resolved. A new Executor gets a new Session and a tool to read the Timeline's history. [RO-17, RN-12, RA-19] |
| G04 | Every change of parts raises a generation number; holder and Workspace Nodes reject stale calls. [RO-18, RA-27] |
| G05 | Operation lookup, digest matching and retirement records survive a move. [RA-18] |
| G06 | A Node starts and serves its own machine without a broker or router. [RO-21, RN-9] |
| G07 | An in-process Executor adapter for platforms that cannot start programs, beside ACP over stdio. [XO-3, RN-9, RA-15] |
| G08 | A foreground iOS Node with a device-local journal that joins a fleet only when told to, inside a Yakamoz iPhone app. [RA-14, XO-2] |
| G09 | Bonjour discovery and paired device keys; a local Node joins without restarting its Timelines. [RN-13] |
| G10 | The Workspace's Node serializes writes, grants a lock per Turn and creates worktrees. [RO-20, RN-14, RA-21] |
| G11 | File Workspaces can write, return useful read sizes, and take a standing read permission given at attach. [RO-19] |
| G12 | The Node that performs an effect verifies the signed human decision and returns a receipt. [RN-14, RA-22] |
| G13 | Each Executor has an enforced limit on concurrent Turns. [RN-14] |
| G14 | A Node keeps a read-only copy of each Timeline opened from its machine, on by default, labeled "Copied through Turn N". [RO-22] |
| G15 | Instead of automatic copies, the person can put a fixed read-only snapshot on another Node, to fork while the holder is away. [RA-29] |
| G16 | An Errand is part of its Timeline's journal and moves with it. [RO-23, RN-8] |
| G17 | Instead of G16: a Timeline that takes part in an Errand cannot be taken over until the attempts settle. [RA-23] |
| G18 | A chat binding survives a takeover and never a fork. [RO-24, RN-8] |
| G19 | Instead of G18: a takeover requires fresh chat consent. [RA-24] |
| G20 | A gateway action is bound to the current holder generation and the enrolled account. [RA-25] |
| G21 | Push ownership and deduplication carry over a move. [RA-26] |
| G22 | History reads are authorized per consuming Span through a fixed position, apart from lineage links. [RA-28] |
| G23 | Forks use verified positions and Converge is explicit, independent of Errands. [RA-20] |

G14 and G15 are alternatives, as are G16 and G17, and G18 and G19: vote yes on at most one of each pair,
or on neither.

## Outside amendments (3/3)

| Id | Amendment |
|---|---|
| X01 | Zenoh on iOS and Linux arm64. (Axoloty) [XO-1, XN-1] |
| X02 | macOS Yakamoz can supervise a local `gnostic serve`. (Yakamoz) [XN-2] |
| X03 | Test Gnostic and Codex CLI in Android's Linux Terminal. [XO-4] |
