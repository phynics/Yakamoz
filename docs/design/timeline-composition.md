# Timeline composition

How a Timeline, its Executor and its files can be on different machines, and how work continues when a machine moves or disappears.

**Approved design.** “Today” refers to the original baseline at Gnostic
`8ec79e76` and Axoloty `5af91d0b`. The design describes target behavior.
Track delivery and verification in [#102](https://github.com/phynics/Yakamoz/issues/102).

On 27 December 2026 the owner selected [three designs for steps 1 and 2](gnostic-contract-decisions.md).
The corresponding entries in §14 record the choices. The interfaces still need
Gnostic review, approval and a supported release.

**Conventions:** text in quotes or boxes is exact screen text. Bold words are buttons or menu items. Machine names are examples. All sizes are bytes.

| You work on | Read |
|---|---|
| Yakamoz | Sections 1 to 10, then 12.1 |
| Gnostic | Sections 1, 4 and 6 to 11, then 12.2 |
| Axoloty | Section 12.3 |
| Planning | Sections 13 to 15 |

## 1. The model

### 1.1 Parts of a Timeline

1. A Timeline has one holder, one Executor and any number of Workspaces.
2. Each part has a machine. The bar under the title always names it.
3. Opening a Timeline is looking. **Send** is working. Neither moves anything.
4. If a part goes missing, the Timeline goes on hold and waits. Its history stays readable, and nothing restarts by itself.
5. At most one machine accepts Turns for a Timeline. For a while it can be none. There is no election and no failover.

| Word on screen | Meaning |
|---|---|
| **Timeline** | One piece of work and its history. It keeps its identity when its parts change |
| **Held by** | The one machine that keeps the Timeline's history and accepts new Turns. The *holder* |
| **Executor** | What does the work: Codex on MacBook, or OpenAI API on iPhone. In code, a Runtime instance |
| **Folder** | Where the Executor starts, on the Executor's machine |
| **Workspace** | Files or tools attached to a Timeline, on any machine |
| **On hold** | A part that the Timeline needs is missing |
| **Mend** | Replace or remove the missing parts. Same Timeline |
| **Fork** | Start a new Timeline from a Turn of this one |
| **Take over** | Change which machine holds the Timeline |

An Executor with a shell uses its Folder directly, and can also reach any other file that its user account can reach. It uses a Workspace only through checked tools. Describe only those writes as protected.

The screen never says Node, Span, Session, term or journal, except in the Inspector. Every surface uses one label for each control and message:

| Use | Do not use |
|---|---|
| **Allow**, **Deny** | Allow once |
| **Put a Copy on…** | Save Snapshot for Offline Fork… |
| **Fork from Copy…** | Fork from Snapshot… |
| **Bring Back to "…"…** | Converge into… |
| **Change Executor…** | Choose Another Executor…, Use Another Executor… |
| "Already answered on iPhone" | Already decided |
| "Result not known" | Outcome unknown, Not known |
| "Late result from iPhone, not used" | Late, not selected |
| "Holder unavailable. Last seen at Turn 12." | iPhone holds this Timeline and isn't answering |

### 1.2 Records

| Record | Contents and rules |
|---|---|
| TimelineKey | Creating Node's identity and Timeline UUID. Survives every move. Two providers can advertise the same UUID, so Executor and Workspace references also carry their provider |
| Holder | Node, term, reference to the previous holder's release. Starts at term 1. Only this writer orders changes |
| Composition | Generation, Executor reference, optional starting Folder, Span, ordered Workspace references with scope and mode. Starts at generation 1 |
| Position | Key, replay epoch, journal sequence, prefix digest. A completed Turn identifies its last position. A timestamp or an advertisement never proves succession |
| Span | One stretch of use of one Executor Session. A change of holder alone keeps the Span |
| Operation | Issuing principal, stable target key, operation UUID, method, digest of the canonical arguments with the expected state, outcome, receipt reference |
| Attempt | TimelineKey, term, generation, Span, Turn, attempt ID, Executor, request digest, Session status, last durable update, outcome |

- The generation rises by one with each change of composition, including a move. An old generation is never used again.
- For a create, the operation's target is the chosen Node. Its creation receipt keeps pointing at the stable key after a move.
- The Executor's Node owns the evidence of execution, the holder the order of the conversation, and the Workspace's Node the effect receipts and lock state.

### 1.3 Journal

- Extend today's versioned, checksummed journal. Give new records explicit versions. An older writer must refuse a journal that it does not support.
- Upgrade v1 to v2 explicitly while offline. Check a separate copy, retain the original offline and prevent downgrade through either startup or a direct journal open.
- Write each admission and its operation outcome in one durable append before confirming or dispatching. Rebuild indices from records.
- A torn tail never counts as a receipt. Quarantine authority that can't be verified and successors that compete. Restoring an old backup never permits writing.
- A cold start restores every active held Timeline and its attachment intents, also when its Executor is remote or gone. Recovered staging and release records stay inactive.
- The design assumes cooperating Nodes and durable storage.

## 2. Shared screens

### 2.1 The bar

```text
Trip notes
Held by iPhone · OpenAI API on iPhone · Folder: iPhone · + travel-docs (MacBook)
Text goes to OpenAI
```

- Ask the holder for one consistent view on open. Keep part availability separate from Turn outcomes. A click shows the full form.
- If all parts are on Studio, show “All on Studio”. Append “Text goes to OpenAI” for an external model at OpenAI, or “Model destination unknown” if undeclared. Keep external and unknown destinations visible in compact layouts and VoiceOver.
- With OpenAI API on iPhone, show “Held on iPhone · OpenAI API · Text goes to OpenAI”. Reserve “All on this iPhone” for Apple on-device with all parts on that phone.
- A Workspace shows its access: "instrument (bench, read only)".
- A missing part shows a hatched background and the word: "OpenAI API on iPhone, missing". Meaning never depends on color, pattern or faded text alone.
- In a narrow pane the bar can collapse to “3 machines ▾” with the same destination disclosure.
- VoiceOver reads each part, including “Executor, OpenAI API, on iPhone, available, text goes to OpenAI, button”.

Each part is a menu that changes only that part:

| Part | Menu |
|---|---|
| Held by | **Take Over…**, **Put a Copy on…**, Show in Network |
| Executor | **Change Executor…**, Show in Network |
| Folder | Copy Path, Show in Finder (only on its own machine) |
| Workspace | **Access…**, **Detach…**, Show in Network |
| + | **Attach Workspace…** |

Keep unsupported actions disabled and explain why. Offer **Continue in a New Timeline…**
with a reviewed note only when both machines support handover (§8.4). If neither transfer nor
handover is available, explain that new work starts independently with no history.

### 2.2 Sidebar and Network

The sidebar lists Timelines. A row has the title, then the holder's name. A Timeline on hold shows "Ⅱ On hold" in place of its last activity.

**Network** (⌘0) has a switch, **Machines · Executors · Workspaces**, and groups entries by declared tier. A machine's state is one of the words "Looking up", "Silent" or "Offline". A lost machine is not visible. The screen never says that it stopped.

The source filters all three views before transmission (§§4.4–4.5). Exclude
local-only Timelines from listings, references, activity and totals.

- **Machines** shows authorized holdings and offers.
- **Executors** shows where text goes and the visible Timelines using it. Show “Busy” unless an authorized count such as “2 of 3 busy” is available.
- **Workspaces** shows permitted readers, writers and lock holders. An undisclosed lock owner can still block a write.

### 2.3 Delivery states

Yakamoz and chat use the same states:

| Text | Meaning | You can |
|---|---|---|
| "Not sent" + reason | It never left this app. The draft is still there | Send |
| "Checking…" | It left, and no answer came. The original operation is looked up | Wait |
| "Accepted · waiting for Executor" | The holder has stored it. The Executor has not answered yet | Stop |
| "Working" | The Executor has admitted it | Stop |
| "Refused" + reason | The holder or the Executor said no. Nothing was queued. The draft is still there | **Try Again**, or change something |
| "Waits for you" | An approval is open | Review |
| "Stop sent, not confirmed" | Stop was asked for | Wait |
| "Done", "Stopped", "Failed" + reason | Final | |
| "Result not known" | Nobody can say how it ended | **Check Again** |

- **Send** and **Try Again** are never offered while a message is "Checking…".
- A holder that can't be reached can't confirm that a message did not arrive. A message that left is then "Checking…", never "Not sent".
- Yakamoz never sends a message by itself, and never replaces a draft.
- If two clients send at once, one Turn starts. The other sees: "Refused · this Timeline is working on Turn 3. Nothing was queued. Your message is still here."

### 2.4 Approvals

```text
OpenAI API on iPhone wants to change a file
packing.md in travel-docs (MacBook)
+ 1 rain jacket
+ 2 power adapters
                                        [Deny]  [Allow]
```

- A request carries its full text and a mark that says whether it is complete. If a part is missing, the card says "This request is not complete" and has no **Allow**.
- After a click: "Answer sent". Then one of: "Allowed. The file was changed", "Denied", "Already answered on iPhone", "Expired. Nothing was changed".
- If the machine with the file vanishes after **Allow**: "Allowed. It's not known whether the file was changed." **Check Again**.
- Approvals appear on every screen that follows the Timeline. The first answer counts.
- **Allow** has no keyboard shortcut, and there is no "Allow All" (today's rule).

Section 11.4 has the rules for signatures and deadlines.

## 3. A Timeline starts on the iPhone

An iPhone app can't start other programs, so Codex CLI can't run there.
Under [ADR 0006](../adr/0006-timeline-hosting-by-platform.md), an iPhone-only
target supplies its own Executor through a typed interface to a foreground
Gnostic Node. The Node starts without a broker. It keeps its journals in the
app container, uses the same checks for local work, and joins a fleet only
when told to.

### 3.1 First start

```text
Yakamoz on iPhone
Your Timelines stay on this iPhone until you share them.

Who does the work?
  OpenAI API          Your messages, and files it reads,
                      go to OpenAI. Needs your own API key.
                      Billed by OpenAI at API rates, not
                      from a ChatGPT plan.
  Apple on-device     Nothing leaves this iPhone.
                      Short conversations only.

Codex CLI can't run on iPhone. These Executors can chat and use
files you add. They have no shell.
```

- **OpenAI API** opens a field for the person's own key. The key stays in this iPhone's Keychain and leaves it only to call OpenAI.
- With a saved key, **OpenAI API** is preselected for new Timelines. Before its first use the screen says: "Sends messages and file contents to OpenAI · API charges apply".
- **Apple on-device** is disabled where iOS says it is not available, with iOS's reason. Its context window is 4,096 tokens on current iOS 26 devices and 8,192 on newer hardware.
- An existing Timeline never changes its Executor by itself, also when a key is saved or an Executor stops being available.
- With neither: "No Executor on this iPhone. You can write a draft, or start on another machine." **Save Draft**, **Pair with a Mac…**, or **Choose a Computer…** when connected.
- The starting Folder belongs to the app. Each folder picked in Files is a revocable Workspace. Check access on each tool call. There is no shell, no access to the whole device and no Apple Notes API.

### 3.2 The first Turn

1. Tap **New Timeline**. The sheet has a title, the Executor, and "Files: Trip notes (a new folder in this app)". **Add Folder from Files…** adds a folder you pick. Tap **Create**.
2. The bar reads “Held on iPhone · OpenAI API · Text goes to OpenAI”. The API needs internet access. Neither option requires a broker. Apple on-device works offline when available.
3. Type "Make a packing list from my notes" and tap **Send**. The iPhone stores the Timeline and the message first, then calls the Executor inside the app.
4. If the Executor wants to save a file, an approval card appears.
5. The answer appears. Each tool use and piece of the answer is stored as it arrives. While it works, a line says "Keep Yakamoz open until this is done."

| What happened | The screen says | Buttons |
|---|---|---|
| No internet, OpenAI API | "Can't reach OpenAI. Your message is still here." | **Change Executor…** |
| Key refused | "OpenAI refused the key. Your message is still here." | **Open Settings** |
| On-device conversation too long | "This conversation is too long for Apple on-device." | **Change Executor…**, **Fork…** |
| App closed or locked and the outcome is uncertain | “Result not known” | **Check Again** |
| Interruption confirmed after reopening | “Interrupted when Yakamoz closed. What arrived is above.” | **Send Again…** |

**Send Again…** puts the message in an empty composer, with the line "The first try may already have changed files." It does not send. If the composer already has text, the message is offered as **Copy Message** instead.

## 4. Machines, joining and reach

### 4.1 A Node on the Mac

To hold Timelines, a Mac needs its own Gnostic Node. In Settings ▸ This Mac:

```text
☑ Keep Timelines on this Mac
   Runs Gnostic in the background. If you turn this off, Timelines
   held here can't be used from other machines.
```

The macOS app starts and supervises a separate local `gnostic serve` process. Yakamoz stays a client and stores no Timeline itself. Closing a view never cancels a Turn.

### 4.2 Pair an iPhone

1. On the Mac: Network ▸ **Pair iPhone…**. Yakamoz first checks that both devices can use the same MQTT broker and namespace. A sheet then shows a six-digit code and a QR code, with the broker address, the namespace and a one-time challenge.
2. On the iPhone: Settings ▸ **Nearby**. "MacBook" appears. Tap it and enter the code, or scan. Discovery belongs to the apps, not to Gnostic.
3. The iPhone asks what to share:

```text
Share with MacBook
  Timelines    ☑ Trip notes
               ☑ Reading list
  Executors    ☑ OpenAI API
  Files        ☑ Trip notes folder · required by Trip notes ·
                 read only

Messages and earlier answers may already contain text from these
files. Sharing the Timeline shares that history. Uncheck the
folder to withhold new file access. Trip notes will be on hold
for remote work until you share, replace or detach it.

Every machine on this network can read what is sent here.
                                 [Stay Local]  [Share]
```

In this example the person has selected the folder. **Share** enrolls the iPhone's key with explicit rights and changes the ticked Timelines to "My machines". The running Node joins or leaves the fleet without reopening its Timelines. **Stay Local** shares nothing.

| What happened | The screen says |
|---|---|
| iPhone may not look at the local network | iPhone: "Yakamoz can't look for nearby machines. Allow Local Network for Yakamoz in Settings." **Open Settings** |
| The Mac uses only Zenoh | Mac: "iPhone can't join a Zenoh network. The machines that work with it must use the same MQTT broker." **Open Network Settings…**, **Stay Local** |
| No MQTT broker is configured | Mac: "No MQTT broker is configured. Set up a broker reachable by both devices in Network Settings." **Open Network Settings…** |
| No broker answers | Both: "Can't reach the MQTT broker at studio.local. Your Timelines on iPhone still work." |
| Wrong code | iPhone: "That code didn't match. Ask the Mac for a new one." |

Yakamoz never switches a fleet to another transport by itself.

### 4.3 One Node on two networks

A Mac or other always-on Node may join one MQTT and one Zenoh network at the same time, under one identity. It advertises only its own objects on each, and forwards no Calls, Channels or advertisements between them. It checks rights and reach per network. Sharing on one network gives no rights on the other.

As the holder, such a Node can call an iPhone Executor over MQTT and a Workspace over Zenoh, each as itself. A client must join both networks to show both.

### 4.4 Reach

Each Timeline has a journaled reach. Its source enforces it.

| Reach | On screen | Allows |
|---|---|---|
| `this Node` | "Only on this machine", "Only on this iPhone" | No text served over the network. No Executor or Workspace on another machine, no move, no chat |
| `fleet` | "My machines" | Use from the person's machines. Chat gets signals only |
| `may leave` | "May leave to chat" | Also answers in chat, if the person opts in |

- A Timeline made on an iPhone starts as "Only on this iPhone". The Share sheet lists every one of them, and each can be unticked. Timelines made later stay on the iPhone until the person chooses **Share…** in the Timeline's menu.
- On a Mac, a new Timeline starts as "My machines".
- Timelines from before this design serve the fleet as today, and can't be exported until the person chooses a reach. An unknown reach forbids export.
- Widening the reach always needs the person's consent.
- Keep a `this Node` Timeline entirely off the Gnostic network, including its title and identifier. A Mac network client cannot list it. Sharing requires an explicit choice at the source. Model destination is a separate decision (§4.6).

### 4.5 What the network can see

Every Node on a namespace receives and decodes every Call, addressed to it or not. Pairing, placement and reach do not change that. The screens say so where text is sent. A machine that must not see the text needs another namespace, and diagnostics warn about a mixed one.

Rights are authenticated apart from the routing identity, which is not a credential.

### 4.6 What a machine declares

- The operator declares the Node's name, its tier, and for each Executor where the model's text goes. An Executor also states its billing basis and availability.
- Group machines by the declared tier **Mobile**, **Workstation** or **Server**. Use **Unspecified** if absent. A tier grants no rights and promises no uptime.
- If the destination is not known, the screen says "It is not known where this Executor sends text." An unknown destination fails any rule about where text may go.
- Each Node advertises the operations and sizes that it supports. Clients resolve these after discovery and disable what is missing.

## 5. Work across machines

### 5.1 Create a Timeline

On a laptop that only runs Yakamoz, press ⌘N. The **New Timeline** sheet replaces today's single Runtime picker:

- **Title:** Investigate framing latency
- **Executor:** Claude · tower (model: Anthropic)
- **Folder:** `/srv/gnostic`, from tower's project roots
- **Workspaces:** **+ Add** ▸ repo-gnostic · mini (read only), instrument · bench (read only)
- **Held by:** the Executor's machine by default. Here the person chooses mini, which is always on
- **Reach:** My machines

On a Node without remote execution, **Held by** is locked to the Executor's machine: "Older machine: history stays on Executor's machine."

What the machines do after **Create**:

1. The laptop calls `timeline.create` on mini with an operation ID, the title, the parts and the reach. mini validates the reach, the model destination, the Executor, the Folder and the Workspace scopes.
2. mini commits `timelineCreated` with the composition, then calls `executor.bind(key, term, generation, Span, Folder, toolRevision)` on tower.
3. tower checks that the Folder is inside its allowed roots, opens a new Session and returns its ID.
4. mini records `sessionBound` and each `workspaceAttached`, and then enables **Send**.

mini keeps the journal, tower keeps the live Session, bench keeps its tools, and the laptop stores nothing.

### 5.2 Follow and send

Click a Timeline in the sidebar to see its history and new text as it arrives. **Send** works from any paired machine and moves nothing. If the holder is an iPhone, the Turn runs there, both screens show it, and the iPhone says: "MacBook is using this iPhone. Keep Yakamoz open." The iPhone app turns off idle sleep while another machine uses its Executor.

### 5.3 Attach and detach a Workspace

Press **+** ▸ **Attach Workspace…** and choose *travel-docs*.

```text
Attach travel-docs (MacBook)
Reading     ◉ Allow without asking   ○ Ask each time
Writing     ◉ No   ○ Ask before each change

Files it reads are sent to OpenAI, because the Executor is
OpenAI API on iPhone.
                                        [Cancel]  [Attach]
```

The last sentence names the Executor's own destination. If another Timeline already writes there, the choice in section 5.5 appears first.

**Detach…** asks: "Trip notes can no longer use travel-docs. No files are deleted. What was already read stays in the history."

If this Mac also has an Executor, **Change Executor…** lists it first: "Codex on MacBook". For work on Mac files this is usually better.

### 5.4 Several Timelines, one Executor

Each Timeline has its own conversation with the Executor. Nothing is mixed. They share its account and its machine. The operator sets how many Turns may run at once, and the Executor's Node enforces that number over all Timelines.

There is no queue. Show “Refused · Codex on Studio is busy. Nothing was queued.
Your message is still here.” Offer **Try Again** and **Change Executor…**.
Only include counts when authorized, and names when authorized separately.
Hide local-only Timelines from network results.

### 5.5 Several Timelines, one Workspace

Any number may read. The examples below assume permission to see the
other Timeline. Check that permission separately for the person and each
Executor before transmitting a title, Turn number or activity. Otherwise
show “Busy” and report only the effect on the requested write.

When a second Timeline wants to write, offer these choices.

```text
"Frame plan" also writes to gnostic (Studio)
◉ Work in its own copy
    Branch yakamoz/trip-notes, from main at 4f2a.
    3 uncommitted changes are not included.
○ Take turns
    One Timeline writes at a time.
○ Read only

Codex on Studio can also change this folder with its own shell.
Yakamoz can't prevent that.
                                        [Cancel]  [Continue]
```

- *Own copy* is a separate Git worktree. It is the default for Git folders and is not offered for others. There, *Take turns* is the default.
- The last paragraph appears only if an Executor with a shell shares the files' machine.
- With a Node that can't order writes, only *Read only* is offered, with the reason.

**Own copy.** The bar shows "gnostic (Studio), branch yakamoz/trip-notes". Joining branches is ordinary Git work. **Detach…** then asks: "Keep the copy" or "Delete the copy. It has 2 uncommitted changes."

**Take turns.** The first change in a Turn takes the write lock. It ends when the Turn ends. Section 11.5 has the rules for a closed Turn.

| What happened | The person sees | The other Executor gets |
|---|---|---|
| Locked by another | "Waits for Frame plan, Turn 8, to finish writing" | "gnostic is being changed by Frame plan, Turn 8. Nothing was changed." |
| The file changed since it was read | "notes.md changed after it was read. The change was not made." | The same text, and must read again |
| The lock's Timeline went silent | "Locked by Frame plan, Turn 8. No contact since 14:02." | As in the first row |

### 5.6 Failures

| What happened | The screen says |
|---|---|
| The reply to Create was lost | "Checking…". The same operation is looked up on mini. A second Timeline is never created. This replaces today's warning about duplicates |
| tower declines after Create | "Created on mini. Claude on tower declined: folder not allowed." **Change Executor…**. One visible Timeline stays, on hold |
| tower is at its limit | The refusal in section 5.4 |
| bench is offline | "On hold · no contact with bench since 14:02. Missing: instrument." (section 7) |
| mini, the holder, disappears | "Holder unavailable. Last seen at Turn 8." (section 7.4) |

## 6. Take over

Take over moves only the Timeline. The Executor, the Folder and the Workspaces stay where they are.

### 6.1 Screen

Click **Held by iPhone** ▸ **Take Over…**

```text
Take over "Trip notes"?
Move to      MacBook ▾
Moves        The Timeline and its 14 Turns
Stays        OpenAI API and its Folder, on iPhone

If iPhone leaves later, this Timeline goes on hold until you
replace what is missing.
                                     [Cancel]  [Take Over]
```

- "Moves" also lists open Errands.
- If the Mac is enrolled with transfer rights and the Timeline is idle and shared, no second tap on the iPhone is needed.
- A Timeline that is "Only on this iPhone" can't be taken over until it is shared. The iPhone refuses the move before anything is copied.
- If a Turn is running, the button is replaced by **Take Over After This Turn** and **Stop Turn and Take Over**. If the Stop is not confirmed, the move does not start.

The screen shows "Copying 2.1 of 5.0 MB", then "Waiting for iPhone to confirm", then "Held by MacBook".

**Before remote execution exists** (build step 5), the sheet replaces the "Stays" row:

```text
Executor     Codex on MacBook ▾
Folder       A new empty folder ▾
OpenAI API on iPhone can't be used from MacBook yet.
```

The Timeline moves first and is on hold. The Mac then changes the Executor and the Folder in one recorded step. If that step fails, the Timeline stays on hold at the Mac, with **Mend…**. The Executor list has a second choice, "Keep OpenAI API on iPhone (on hold for now)", which moves the Timeline with its parts unchanged.

### 6.2 Protocol

1. **Prepare.** The source orders `timeline.move` against admission.
   - It refuses reach `this Node` with `reachForbidsMove`. The person must first change the reach to `fleet` or `may leave`.
   - It checks the expected position and destination, and refuses while a foreground Turn, an approval or an effect is unresolved.
   - It freezes journal changes, awards and push claims at `movePrepared(id, target, nextTerm, nextGeneration)`. Later transfer decisions are recorded apart from the frozen bytes.
2. **Copy.** The destination pulls a manifest and journal pages: composition, reach, links, grants, operation and retirement records, notification claims and eligible Errand state.
   - The signed manifest binds the transfer ID, source, target, final position, next term and generation, and the byte count and digest of every section.
   - The destination verifies the source's authority, the format, contiguous frames, byte counts and digests. It persists `staged(id, position, digest)` before it sends `move.ready`.
   - Private keys, Workspace contents and live Session memory are never copied.
3. **Release.** The source checks the authenticated receipt and records exactly one of `moveAborted` or `released(id, key, source, target, term+1, generation+1, position, digest)`.
   - A release retires this writer for good, before `move.activate` is sent. The receipt and the release are bound to the digest of the whole manifest. The signed release can be fetched by ID.
   - Only an abort unfreezes the source and invalidates the staging.
4. **Activate.** The destination verifies the release against its staging and the previous holder. It appends the release proof and `activated` durably, and only then advertises and acknowledges.
   - Repeated activation returns the same receipt.
   - It rebinds the existing Session and the Workspace owners with proof of succession. It refuses stale term and generation, and stays on hold until the required bindings confirm.
   - The transfer history of the next move includes this release and activation.

The source keeps a read-only copy, serves a redirect and keeps the recovery evidence. Moving back is another move.

**Ownership after a move.** Nodes index active ownership by TimelineKey. A staged, released or placed copy never counts as the local holder. On rebind, each Workspace owner verifies the succession, persists the holder, term, generation and attachment scope, and then admits only that holder.

### 6.3 Failures

| When contact is lost | iPhone says | Mac says |
|---|---|---|
| Before the release | "Still held by this iPhone. MacBook isn't answering." **Cancel Move** | "Move not confirmed. iPhone isn't answering." **Check Status** |
| After the release, before activation | "Given to MacBook. Not confirmed yet." **Check Status**. No Cancel | The same text as above. The Mac can't tell these two moments apart |
| After activation | "Given to MacBook. Not confirmed yet." It clears at the next contact | "Held by MacBook". It works |

After **Cancel Move**, the iPhone continues, and the Mac discards its copy at the next contact.

| Failure | Source | Destination |
|---|---|---|
| Copy interrupted, corrupt or out of space | Stays frozen until resume or durable abort | Resumes verified bytes or discards damaged staging. Never serves it |
| Ready or release reply lost | Answers `move.status` from durable state. Resends the release if committed | Queries by ID. Never infers an abort |
| Released, destination absent | Stays read-only indefinitely | Recovers staging and release on return. Until activation, neither writes |
| Activation acknowledgment lost | Queries the destination and resends the same proof | Returns the activation receipt, also after a restart |
| Required service lost after activation | Never reopens | Puts the moved Timeline on hold. Mend or wait |

- After a restart, resolve every transfer by ID before enabling changes.
- A frozen source that never released can durably abort if the destination is lost. A destination without proof may ask, but never decide.
- After a release, a destroyed destination may make the original unavailable for good.
- If the advertised holder is several moves ahead, follow the verified chain.
- A stale advertisement, a copied history or elapsed time never creates a new writer.

## 7. On hold and Mend

### 7.1 When a hold starts

A hold is computed from missing parts. Every attached Workspace counts as needed until it returns, or the person replaces or detaches it.

- **Lost contact.** On silence, the holder probes the required services and holds on failure. MQTT needs about 45 seconds to notice a lost iPhone (keepalive 30 seconds). Until then a running Turn says "No news from iPhone for 20 s".
- **Goodbye.** On lock or close, the phone stops admitting Turns and tries to send `node.leaving`. Include only running Turns visible to everyone who can read the notice. Omit local-only work and private totals. Finishing a Turn and sending the notice both depend on available background time.
  - Without a running Turn, the hold shows at once.
  - With a running Turn, the Mac shows "iPhone is closing. Finishing Turn 15…". **Send** is off and there is no **Mend…** yet. If the answer arrives, it is stored, and then the hold shows. If contact ends first, the hold shows with the result not known.
  - A late goodbye is ignored after a reconnect.
- **A missing Workspace.** A Turn that is already running continues, but its calls to that Workspace fail.

```text
Ⅱ On hold · no contact with iPhone since 14:02
  Missing    OpenAI API on iPhone · its Folder
  Turn 15 was running there. Its result is not known.
  [Mend…]  [Fork…]            ☐ Tell me when iPhone is back
```

- Waiting is what happens if you do nothing.
- The first line gives a reason only if the iPhone gave one: "On hold · Yakamoz on iPhone was closed or locked".
- You can read, and write a draft. **Send** is off: "Send works again when this Timeline has an Executor."
- Before **Send** is on again, the holder checks the Session, the open operations and the composition.

### 7.2 Mend

```text
Mend "Trip notes"
OpenAI API · iPhone      → Codex on MacBook ▾
Folder · iPhone          → A new empty folder ▾
Turn 15                  ◉ Wait for its result
                         ○ Close it as "result not known"
      iPhone may still finish. Changes already started can still
      happen. Repeating the request may change something twice.

Codex on MacBook
  ✓ may read Turns 1 to 15                          [Change…]
  ✗ does not remember them
  ✗ does not have the files on iPhone
  Text goes to: OpenAI

After this: ready
                                          [Cancel]  [Mend]
```

- *Wait for its result* is preselected, and keeps **Mend** off until the result is known. Closing Turn 15 is the person's decision.
- A missing Workspace has three choices: *Keep and wait*, *Replace with…*, *Detach*.
- The last line can say: "After this: still on hold. logs (Pi) is missing."
- If the replacement disappears first: "Codex on Studio stopped answering. Nothing was changed." If it disappears after the change, the new composition is on hold.

After Mend the transcript shows: "Codex on MacBook continues from here. Turn 15 closed: result not known." Above the composer:

```text
Your next message also tells Codex:  "This Timeline has 15 earlier
Turns. You can read them with timeline_history."   [Edit]  [Remove]
```

Turn 15's message is not put back by itself. The Turn has **Copy Message**. Nothing runs until **Send**.

### 7.3 Change of parts, protocol

Mend, **Change Executor…**, **Attach** and **Detach** use `timeline.change`:

- The holder previews the edits without reserving a slot. On confirmation it rechecks the expected state, destination, history grant and warnings. If the reviewed facts changed, ask the person to review the new preview.
- It waits until unsettled attempts are resolved. Otherwise the person can close an unknown attempt after the warning above.
- One atomic journal record, checked against the expected head and Span, holds the closure, the retired rights, the new composition and the next generation.
- A replacement Executor gets a fresh Span and Session. It reads history only with a separate grant (section 8.1). Losing an Executor never gives another one its Session.
- Returning owners get the revocation before anything is reused. An old native process may still act.
- Late evidence stays beside the old Turn. The prompt is never refilled or sent automatically.
- Without atomic replacement, the person can wait or fork.

Section 11.5 has the rule for files that a closed Turn may still be changing.

### 7.4 The holder is gone

```text
Holder unavailable. Last seen at Turn 12.
[Fork from Copy…]
```

- You can wait and keep your draft. **Send** is off.
- Mend is off: "Only iPhone can change this Timeline's parts."
- **Fork from Copy…** needs a placed copy (section 8.2). Without one: "There is no copy on another machine. This Timeline continues when iPhone is back."

### 7.5 The iPhone comes back

| You had | What happens |
|---|---|
| Waited and Turn 15 finished | Show “Finished at 14:03 on iPhone.” |
| Waited and interruption was confirmed | Show “Turn 15 was interrupted on iPhone.” Offer **Send Again…** as in §3.2. |
| Waited and the app restarted | Resume a proven matching conversation. If used context was lost, explain the loss and ask before starting fresh. Keep ambiguous work on hold. Earlier Turns require a separate history grant. |
| Mended | The iPhone receives the revocation before reuse. A late result stays on Turn 15 as “Late result from iPhone, not used” with **View** and **Quote**. The old process may still act. |
| Forked | The fork continues independently. **Bring Back to "Trip notes"…** becomes available when the original can accept it. |
| Never taken over | The iPhone still holds it. |

Before clearing a hold, verify the Session, required parts and outstanding
operations. Reconcile uncertain writes separately before allowing conflicting
work. Nothing is sent when a hold ends. Your draft is still there.

While it is away, the iPhone shows for a Timeline that the Mac took over: "Held by MacBook, which can't be reached. You can read Turns 1 to 14." **Fork from Copy…** is there only if a copy was placed on this iPhone before.

## 8. Fork, copies, bring back and handover

See the [Lineage plan](timeline-workbench/README.md) for the reader, reverse lookup, recovery tests and the archived V3 study.

### 8.1 Fork

**Fork from Here…** on a Turn, or **Fork…** on a hold:

```text
Fork "Trip notes"
From         Turn 14 ▾
Title        Trip notes, Mac version
Executor     Codex on MacBook ▾
Folder       A new empty folder ▾
May read     ◉ Turns 1 to 14   ○ Only a link
Not included Files on iPhone · Turn 15 · chat connections
                                          [Cancel]  [Fork]
```

- The sheet also has **Held by**. A writing fork of a Git-backed Project gets its own worktree. Other Projects work as today.
- A Turn whose result is not known can't be a starting point. The original stays unchanged. The new Timeline records the origin once. A reader finds reverse links on demand through authorized holders and shows where coverage is incomplete.
- A fork needs no Errand, has no keeper and no seat, and starts without a chat connection.
- `timeline.fork` creates a new key from a verified position, with an operation ID and an optional history grant. It records `timelineForked(operationID, sourceAnchor)`.
- A history grant names the Span that may read and the highest position. The source checks it on every page. A link alone gives no access. A fork with a grant can read the Turns but does not remember them.

### 8.2 Placed copies

**Put a Copy on…** asks which machine keeps the copy. The copy is fixed, can only be read, and does not grow. It says "Copy of Turns 1 to 12, made 13:40". No copy is made by itself.

While the holder is away, only such a copy, on a reachable machine and authorized for this use, permits a fork. The staging of a move, a former holder's journal and the visible transcript never do.

### 8.3 Bring back

**Bring Back to "Trip notes"…** lets the person select a verified result of the fork. `timeline.converge` checks the destination's head and Span and records a single marker there. Two intentional returns after the same Turn need distinct previews and operation IDs. The editable handoff leaves the ordinary draft intact. Its initial text remains open (§14.6). Nothing is sent. Joining files stays separate work.

### 8.4 Handover to a new Timeline

When both machines support handover and take over is unavailable,
**Continue in a New Timeline…** creates a successor on the other machine.
When neither operation is available, offer only an independent new Timeline (§2.1).

1. The person reviews a note. It must stand alone, because the successor remembers nothing.
2. With the source idle, the source journals *handing over* and refuses new Turns.
3. The destination creates an inactive successor and returns a committed receipt.
4. The source journals *handed over*, then sends *activate*. It resends this after sleep.
5. The source reopens only when the destination has journaled *withdrawn*. The destination refuses a withdrawal from the moment it admits the successor's first Turn. A withdrawal is final, and a late *activate* is rejected.

At most one of the two is active, sometimes none. The source says "Keep this Mac awake" until the destination confirms. The destination says "Waiting for the laptop" and offers a fork under section 8.2. If the destination is away, the source stays closed. Open Errands do not move, and the sheet lists them. The successor needs a fresh chat connection.

## 9. Subagents: Errands

An **Errand** is an optional layer inside a Timeline: a brief, the positions it may read, named **seats**, an allowance and a done rule. A subagent is a Timeline started for a seat. A swarm is the seats of one Errand and ends with it. There is no scheduler, leader or agent tree.

### 9.1 Open an Errand

At Turn 14 of *Plan*, held by mini, press ⌥⌘↩ (**Ask Another Executor…**). The sheet collects offers:

```text
◉ tower · Codex (has commit, 1/4 Turns, model: OpenAI)
◉ mini · Claude (idle, model: Anthropic)
- nas · declines: does not have this repository
? laptop · visible, no reply
```

- Each Node judges itself and says why it declines. One collected query, compared with the visible Nodes, separates "declined" from "silent". After a lost or cut reply the header says "Incomplete offer list: one reply may be lost".
- Above **Send**: "Every machine on this namespace can read this brief."
- A seat can be live, or filled by a finished Turn of an existing Timeline without starting work.
- The allowance is split between children, never shared. Each limit says if it is enforced or only asked: "May: read only (asked, not enforced for its shell)", "Limit: 30 min · cannot open Errands".
- A long brief travels as the Turn's prompt.

### 9.2 The card

```text
✓ Codex · tower · Done: use a 4-byte length prefix    [Open Beside] [Use in Plan]
✋ Claude · mini · Waits for you: swift test (complete) [Review]
↩ Trace · mini, Turn 6 · Existing Turn: p99 rose 8 ms -> 17 ms
                                                       [Open Beside] [Use in Plan]
```

- One card in the opening Timeline has a row per seat, also for empty seats, with **Compare** and **Stop Errand…**. **List | Lanes** switches to causal lanes, which draw arrows only between verified positions. The card opened wide is the swarm view.
- Seat Timelines stay folded out of the sidebar. Their approvals still show in Attention and in the sidebar.
- **Use in Plan** first commits the selection against the Errand revision, the destination's head and its Span. Then it quotes the answer into the composer without sending. If Plan moved on: "Plan moved from Turn 14 to 15. Review change before confirming."
- Selection, access to history, synthesis and changes outside are four separate decisions.

### 9.3 Records and recovery

- The *keeper* is the holder of the opening Timeline. It journals the Errand (`errandOpened` with ID, revision, seats and allowance), awards and selection. Workers journal attempts and cancellation tombstones.
- A seat has an identity apart from its attempts, and can be empty, filled or retried. By default its Timeline is held by its Executor's machine.
- The keeper starts a seat with `timeline.create` and `turn.submit`, with a history grant. After a lost reply it uses the same operation IDs. It reads each result and journals it with its verified position.
- Lost hints prove nothing. The keeper reconciles open attempts periodically and after a restart. Results (`result.offer`) are deduplicated by Errand, seat, attempt and last position.
- While the keeper is away, admitted Turns finish, and nobody awards, selects or closes. Silence never causes a new award. Work that writes is never run again automatically.
- An Errand can opt in, off by default, to a bounded number of automatic wake Turns that deliver results.
- **Take over.** Errand records, revisions, awards and selections move with the Timeline's journal. Decisions are frozen during the copy, and worker attempts stay where they are. Workers keep results and report to the new holder. The new keeper reconciles every award by its original operation ID before it replaces or selects.
- Results that are code in a Git-backed Project are Git references. The Project's Git origin and commit are optional metadata. Large files outside Git stay on the producing Node as an `ArtifactRef`, with limits for size, page and retention, and a "gone" state. That ships later.

### 9.4 A seat loses contact

The other seats and Plan continue.

- **The seat's holder is gone:** "Seat holder unavailable · may still be working." **Mend Seat…** is disabled. The person can use **Wait**, or **Fork from Copy…** with a placed copy. **Stop** records a request at the keeper and stays unconfirmed until the worker answers.
- **Only the seat's Executor is gone:** **Mend Seat…** opens the ordinary Mend sheet.
- A late answer shows under its seat: "Late result from tower, not used", with **View** and **Quote**.

## 10. Chat and phone alerts

### 10.1 The gateway

`gnostic-chat` is a separate client process on an always-on machine. It hosts no Node, connects outward only, and runs under its own user account, so that no Executor's shell can read its bot tokens or its signing key. It stores pairings, bindings and command receipts, never history.

Telegram ships first (`getUpdates` long polling and `answerCallbackQuery`). Discord follows (Gateway interactions, deferred within 3 seconds).

- **Pair.** Settings ▸ Reach me ▸ **Pair Telegram…** or **Pair Discord…** shows a one-time 8-character code and the rights `Read`, `Reply`, `Start` and `Approve`. `Approve` is off by default. The person sends `/pair <code>` to the bot in a private chat. The gateway stores the numeric user ID and chat or guild ID, enrolls its key with those rights, and ignores other users, bots and forwarded messages.
- **Bind.** One Telegram topic or Discord thread belongs to one Timeline. By default a binding sends only an opaque alias and a state: "amber-7 · Working". The title, the machine's name and answers are each opt-in. Yakamoz previews what is exported. Section 4.4 says what each reach allows.
- **Check.** The holder checks the binding, the reach, the account, the conversation, its rights and the current generation on every action. Old buttons are invalid after a change.

### 10.2 Actions

| Action | In chat |
|---|---|
| Read | One status card, edited every 1.5 to 2 s: "amber-7 · Accepted · waiting for Executor", then "amber-7 · Working 2 min". Answers are cut at 4,000 characters, with "Open in Yakamoz" |
| Reply | One message is one Turn, with a client Turn ID from platform, chat and message ID. States are those of section 2.3. Busy: "Refused · amber-7 is busy. Nothing was queued." |
| Start, fork, mend | `/new`, `/errand`, `/fork` and `/mend` work only from a preset made in Yakamoz, and need **Confirm**. Otherwise: "Set a preset in Yakamoz first." |
| Take over | Not in chat: "Take Over is available only in Yakamoz." |
| Approve | "amber-7 · Waits for you" with **Deny** and **Review**. **Review** loads the details. **Allow** appears only if the request is complete, may be shown under the reach, and the account has the right. Otherwise: "Review in Yakamoz." Then "Answer sent", and "Allowed", "Denied", "Already answered" or "Expired" |

- **On hold:** "amber-7 · On hold: a part is missing", with **Mend…** if there is a preset, and **Tell Me When Back**. A reply gets "Not sent. amber-7 is on hold."
- **Holder away:** "Not sent. Holder is away." before dispatch, "Checking…" after it. Approval buttons are off. A delayed approval is never replayed.
- **Gateway restart:** it reconciles its cards from `timeline.status` and durable operation lookup, and drops expired buttons. For messages older than 10 minutes it asks "Sent 3 h ago. Run it?"
- **Take over:** the binding follows the new holder, for the same audience and reach. Only a wider reach needs fresh consent.

### 10.3 Phone alerts

The holder runs `notify [-p min|low|default|high|urgent] [-t title] [-c click-url]` without a shell, with the text on standard input. A Node without `notify`, such as an iPhone, relays to one named watcher. The watcher also reports lost Nodes. Nothing replaces the watcher automatically.

| Event | Priority | Sent by |
|---|---|---|
| Approval open for more than 15 s; a seat needs your decision | high | Holder |
| Active Turn on hold for 60 s, or at once if an approval is pending. One push for both | high | Holder |
| Errand done or failed; a direct Turn of more than 10 min ended; Node lost with work | default | Holder or watcher |
| No taker for an Errand after 10 min; late result arrived | low | Holder |

- The holder durably claims each event ID before it runs `notify` or relays. Claims and delivery status move with the Timeline. An uncertain send is never repeated and never falls back to the watcher.
- A push can be lost in a crash. Attention stays the truth.
- A push never contains a prompt, a command or a secret. Its title follows the chat alias rule. Seats get no separate alert for a lost Node.
- `-c` carries the chat topic's link, or `yakamoz://timeline/<id>` on a Mac. Such a link only navigates, and access is checked again.

## 11. Protocol

Section 6.2 has the protocol for a move, and section 7.3 for a change of parts.

### 11.1 Calls and byte budgets

| Calls and Returns | Application value | Complete event |
|---|---:|---:|
| All control operations, including `timeline.move`, acknowledgments, status, Channels and page requests | 1,800 | 2,048 |
| `turn.submit`, `executor.start` with prompt blocks | 520,192 | 524,288 |
| `executor.updates`, `turn.replay`, targeting 65,536 encoded update bytes per page | 520,192 | 524,288 |
| `timeline.journal.read` Return, up to 65,536 raw bytes | 131,072 | 135,168 |
| `workspace.read` Return and `workspace.write` Call, up to 16,384 raw bytes each. Larger writes are staged in pages | 32,768 | 36,864 |

- Check the encoded value and the complete event on both ends, including JSON escaping and the negotiated wire profile. Use the lower of the two supported limits. Verify the runtime, binding and broker limits before advertising support.
- Prompt and result text are at most 65,536 UTF-8 bytes each. Refuse a larger prompt before admission. Show when a result was cut.
- One larger update may fill its own page within the event limit. Above that, return a digest-bound reference to byte pages. Reassemble and verify before acknowledging that update.
- No large Channel payloads. If a peer can't carry a request, refuse before dispatch.

**Pages** carry an immutable object or version reference, the byte offset, total length, digest and unpadded base64url bytes.

- Verify the offset and the digest before use. Request the next offset only after the previous page is durable. Resume from the last contiguous offset. A wrong digest invalidates the copy.
- Split across records when necessary. For small profiles use at most 768 raw bytes per page, or fewer to fit both limits.
- Stage long lists, tool arguments, decisions and write data as bounded pages under the operation ID and digest. Staging gives no right to execute.
- Set local storage quotas, and discard incomplete staging when it expires. Expiry never deletes an acknowledged transfer stage or an operation's retirement record.

For example, 65,536 journal bytes become 87,382 base64url characters before metadata, and a copy of 5 MiB needs 80 full pages.

### 11.2 A Turn

1. **Admission.** The holder checks the caller, the expected head, term, generation, Span and required services, and that no other Turn is active. `turn.submit` journals `turnAdmitted` with the prompt digest and attempt ID, and returns a receipt at once. No Call stays open for the life of a Turn.
2. **Start.** The holder sends `executor.start` with the attempt, the prompt and the composition reference. The Executor's Node verifies the binding and its limit, and journals admission or refusal before it answers. Keep transport slots free for cancellation and status.
3. **Run.** Each Timeline and Span has its own Session. Persist the intent to dispatch before prompting. After a crash between intent and proof, query the backend if possible. Otherwise the result is not known. Never prompt again automatically.
4. **Updates.** The Executor's Node spools numbered updates and the final evidence. A Channel hint makes the holder call `executor.updates(after)`. The holder appends consecutive updates once, acknowledges the durable number, polls across gaps and after a reconnect, and then records completion. Unacknowledged evidence is kept. If space runs out, the Turn stops with an explicit incomplete status.
5. **Stop.** `turn.cancel` journals the intent. `executor.cancel` records a tombstone, even if it arrives before the start. Losing contact changes no outcome.

After a restart, the holder replays its pending operations and calls `executor.status(attemptID)` and `workspace.status(effectID)`. A recovered Executor reports its durable number, its final marker and whether its Session continued, each separately. An empty replay is no evidence of an end.

### 11.3 Lost replies

- After any lost reply to a change, query `operation.status` at the Node that admits it, with the same ID and digest. A matching repeat returns the recorded outcome. A different digest is a conflict.
- A retired ID keeps a tombstone that refuses it. Lookup, digest matching and retirement records survive restarts and moves.
- Never redirect a create to another Node, and never infer a refusal from a timeout.

### 11.4 Tools and approvals

- **Route.** An Executor sends `tool.request` to the holder, which sends `workspace.invoke` to the Workspace's Node. Both check the attachment, scope, attempt and generation. The Workspace's Node refuses direct calls from an Executor. Without this route there are no remote tools.
- **Receipts.** Both return a receipt with an effect ID at once. A Channel hint signals the result, which is read with `workspace.status(effectID)`.
- **Deadlines.** Waiting for a person uses the approval's own deadline. An Errand's Turn may wait longer than today's 120 seconds, and sends the deadline. After admission the Workspace's Node has 60 seconds, or the limit that it advertises. Then the Executor gets "No answer from travel-docs." and, for a write, also "It is not known if the change was made." Nothing repeats automatically.
- **Gateway.** The MCP gateway serves requests concurrently, with deadlines.
- **Decisions.** `permission.decide` is a Call signed by an enrolled person's key that carries rights. An agent never approves. The signature binds the key, authority, Turn, request, tool, argument digest, resource version and deadline. It replaces the unsigned paths of today.
- **Check at the effect.** The Node that performs the effect verifies the rights and that the request is complete, and journals a receipt: accepted, already decided or expired. Until it can do this, no remote tool that needs an approval is offered.
- **Keys.** The key is where no Runtime can read it: the Keychain on a Mac, a separate system user for the gateway. Without that isolation the action is disabled.
- **Standing read permission.** It is explicit, scoped and revocable. Check it on every page, and refuse changed versions.

### 11.5 Writes and locks

- Workspaces of files can be written, and return useful read sizes. Path containment stays.
- The Workspace's Node creates separate Git worktrees, or serializes shared writes by Workspace and Turn. At admission it checks the lock number, the live authority and the expected version.
- It records the intent, changes the file once, and durably records an effect receipt and the new version before it reports completion. After a crash between change and receipt, it blocks conflicting use until the effect is reconciled.
- It orders admission against the retirement of an old binding. Each new remote effect needs fresh confirmation from the holder, which stays outstanding until the owner returns a receipt or a definite refusal. If the holder is lost, refuse new requests. If a receipt is lost, reconcile by effect ID. Stale calls are refused, also after a reconnect.
- **When a Turn is closed with its result not known:** the new attempt inherits no lock. Files with unresolved changes stay unavailable for conflicting writes until their owner confirms the retirement and has drained the admitted effects.
- A lock timeout never proves that a write stopped.

## 12. Changes by repository

### 12.1 Yakamoz

The screens in sections 2 to 10, supervision of `gnostic serve`, and an iPhone app. The New Timeline sheet replaces `Sources/Yakamoz/Views/NewTimelineSheet.swift:12-66`. The base layout stays, and there is no new top-level destination.

### 12.2 Gnostic

Paths are in the Gnostic repository, under `Sources/` unless they start with another folder.

| Change | Section | Today |
|---|---|---|
| Stable TimelineKey, term, generation, Span and composition records | 1.2, 1.3 | One Node owns a Timeline for life (`CONTEXT.md:9-13`); journal in `GnosticCore/Persistence/TimelineJournal.swift:14-55,82-99` |
| Restore every held Timeline | 1.3 | Skips a Timeline whose Executor is not local (`GnosticCore/Runtime/NodeRegistry.swift:162-177`) |
| Operation IDs on create and start; durable lookup with digests and tombstones | 11.3 | Finished replay entries can be evicted (`GnosticCore/Runtime/AscendantTurnUpdateStore.swift:1059-1066`) |
| Atomic `timeline.change`; bounded history grants, checked on every page | 7.3, 8.1 | `timeline.history` checks no requester |
| Holder transfer | 6.2 | None. A local UUID match demands the local caller (`GnosticCore/Runtime/NodeRuntime.swift:455-477`) |
| Start and local work without a broker; live joining and leaving; key enrollment | 3, 4.2 | Start waits for the broker (`GnosticCore/Runtime/NodeRuntimeHost.swift:129-146`) |
| Foreground iOS Node and in-process Executor adapter: Session, prompt, updates, tool decisions, cancellation | 3 | Starts programs (`GnosticACPRuntime/ACPAscendantBackend.swift:1029-1055`), which iOS does not have |
| `node.leaving` with authorized running Turns | 7.1 | None |
| One Node on an MQTT and a Zenoh network | 4.3 | One transport in the manifest (`GnosticCore/Manifest/NodeManifest.swift:51`) |
| Remote Executor: bind, start, updates, status, cancel; enforced Turn limit | 5.1, 11.2 | Same provider required (`GnosticClient/GnosticTurnClient.swift:19-29`); shared transport slots (`GnosticCore/Compatibility/AxolotyCompatibility.swift:645-659`) |
| Turn submission that returns a receipt at once | 11.2 | Call stays open |
| Byte budgets and pages | 11.1 | Only Turn and replay may be large (`GnosticCore/Compatibility/AxolotyPayloadCodec.swift:17-25`, `GnosticProtocol/GnosticWirePayload.swift:16-50,80-99`); large-update exception (`AscendantTurnUpdateStore.swift:1036-1051`) |
| Tool route through the holder; receipts and deadlines | 11.4 | 5-second timeout (`GnosticCore/Runtime/AxolotyNetworkWorkspaceInvoker.swift:31-38`) |
| Signed decisions, completeness mark, longer waits, concurrent gateway | 2.4, 11.4 | Trusts a boolean (`GnosticCore/Runtime/MultiplexedWorkspaceProvider.swift:55-81`) |
| File writes, read sizes, standing read permission, worktrees, locks | 5.5, 11.5 | Read-only, 1,200-byte output (`GnosticHost/FilesystemWorkspace.swift:48-56,78-84`); shells reach outside the Folder (`GnosticProtocol/GnosticProject.swift:5-9`) |
| Fork, placed copies, `timeline.converge`, successor handover | 8 | Handoff between Runtimes is deferred (`CONTEXT.md:101-102`). These stay separate operations from Errands |
| Journaled reach, enforced at the source | 4.4 | None |
| Operator declarations, offers, Errands, wake Turns, Git metadata, `ArtifactRef` | 4.6, 9 | None |
| `gnostic-chat`, chat bindings, `notify` with durable claims, watcher | 10 | None |
| Several Zenoh connect endpoints. Running peers or routers is a separate later decision | 12.2 | One endpoint (`GnosticCore/Compatibility/AxolotyCompatibility.swift:603`) |

### 12.3 Axoloty

No Axoloty change was approved, and none is required. The design uses its discovery, Calls, Returns and Channels (`Source/Runtime/AxolotyRuntimeOperations.swift:7-25,40-46`) and assumes this behavior:

- Every Node on a namespace gets every Call. Gnostic decodes the payload before it filters by provider (Gnostic `Sources/GnosticCore/Compatibility/AxolotyCompatibility.swift:322-330`).
- The source ID is a routing identity, not a credential.
- A submission confirms only local admission (`Source/Runtime/AxolotyRuntimeScopeCalls.swift:122-131`). Channel hints can be lost.
- One collected query returns many offers (`Source/Runtime/AxolotyRuntimeScopeCalls.swift:178`), and can report lost or cut replies.
- The MQTT keepalive is 30 seconds (`Packages/AxolotyMQTT/Sources/AxolotyMQTT/RuntimeMQTTClient.swift:134-138`).
- There is no broker discovery, MQTT on iOS is experimental, and Zenoh supports neither iOS nor Linux arm64 (`docs/SUPPORT_MATRIX.md:91,107,110-114`). Payload limits: `docs/SUPPORT_MATRIX.md:93`.

## 13. Build order and acceptance

Each step gates the next. Sections 4 to 7 are proven first with a laptop in the role of the iPhone, then on a real iPhone. The laptop's Executor can be Codex CLI with a shell, so the Mend sheet adds: "Codex's own shell on laptop can't be stopped from here." A closed laptop gives no notice, so its hold appears later. The local start and the lock screen can be proven only on an iPhone.

1. **Composition bar and hold screen**, on today's Nodes. Make a laptop disappear. Check the fallbacks for older Nodes and that the draft survives. In parallel, try offline creation, local tools, lock interruption and restart on a real iPhone.
2. **Change Executor and Mend**, with local Executors. Verify atomic Span changes and bounded history grants. Return an old Executor late, and verify that it gets no new rights.
3. **Take over**, with durable operation lookup, journal pages and restart restoration. Cut contact at each failure in section 6.3, on MQTT and on supported desktop Zenoh pairs. Restart both Nodes. Require zero or one writer, an identical prefix and retained lookup. Check that the moved Timeline stays on hold until the local replacement succeeds.
4. **iPhone app and joining.** Repeat the first three steps on hardware. Check explicit sharing, lock departure and recovery.
5. **Remote Executor.**
   - Take over an iPhone Timeline and continue without a replacement. Run one Timeline over three machines.
   - Drop receipts, race clients and fill the capacity. Require one admission per ID and ordered replay.
   - Test the wire limits, one byte too many, and an interrupted replay of a maximally escaped update followed by the final marker.
   - After both Nodes restart, read the original iPhone Workspace through the new Mac holder. Reject the old authority, and an unrelated Timeline with the same UUID.
6. **Signed approvals, then shared writing.** Race writers, revoke a grant, and interrupt a change before its receipt. Require a conflict or a reconciliation, without repeating the effect.
7. **Errands.** Move a keeper while a result is late. Verify one selection and no duplicate award.
8. **Chat and phone alerts.** Replay an old button and interrupt delivery during a take over. Require a rejection and one durable claim.

## 14. Open gaps

Decided items retain their numbers for links from the implementation tickets.

**Screens**

1. Pairing on a Mac that uses only Zenoh and has no MQTT broker: two messages apply, and they have no order.
2. **Decided.** Show external and unknown destinations even in the short bar (§2.1).
3. A file locked for a Timeline that went silent has no unlock button.
4. "Tell me when iPhone is back" has no alert priority.

**Sources that disagree**

5. **Decided.** Require an explicit fresh start after losing conversation context (§7.5).
6. *Bring back.* One source puts a quote in the composer, the other opens an editable synthesis draft.
7. **Decided.** Use an app-owned starting Folder and checked Workspaces for picked files (§3.1).
8. **Decided.** Local-only Timelines are invisible over the network (§4.4). Use “Busy” unless aggregate counts are authorized (§5.4).
9. *Fallback on older Nodes.* **Continue in a New Timeline…** uses the handover in section 8.4, which needs new Gnostic records too. A Node that is too old for both can offer only an independent new Timeline.
10. *Two wordings for one message.* This document uses the first:
    - "Every machine on this network can read what is sent here." / "Other machines on this namespace can read transmitted text". The Errand sheet also says "namespace".
    - "MacBook is using this iPhone. Keep Yakamoz open." / "MacBook is using OpenAI API on this iPhone. Keep Yakamoz open."
    - "These Executors can chat and use files you add." / "Built-in Executors can chat and use folders you pick."

**Scheduling and platform decisions**

11. These approved items have no build step: fork, placed copies and bring back; handover; reach; operator declarations; file read sizes and standing read permission; the concurrent gateway, completeness mark and longer waits; wake Turns; `ArtifactRef`; the two-network Node; several Zenoh endpoints; and supervision of `gnostic serve`, which take over on a Mac needs.
12. Take over needs signed manifests and enrolled machines in step 3, but the only described enrollment is iPhone pairing (step 4) and chat pairing (step 8).
13. **Decided.** Mobile, Workstation and Server, with Unspecified when missing (§4.6).
14. **Decided.** [ADR 0006](../adr/0006-timeline-hosting-by-platform.md) permits foreground hosting only on iPhone, subject to a supported Gnostic release. The Mac remains a client.

**Questions for the owner**

15. May an agent open Errands, or only a person at first?
16. Which providers may receive code, prompts and measurements? Does any work stay on the owner's own models?
17. Which machines are always on, and which one runs the chat gateway and the watcher?
18. May answers leave for Telegram or Discord, and may **Allow** work from there?

## 15. Rejected and replaced options

Do not propose these again without a new reason.

| Area | Rejected or replaced |
|---|---|
| Transport | A bridge between MQTT and Zenoh for the iPhone. Zenoh on iOS and Linux arm64. Testing on Android's Linux Terminal |
| Axoloty | An ordered stream of host arrival and loss. More than 256 tracked objects. Static IO registration for embedded devices. QUIC mutual TLS between hosts on Zenoh |
| Copies and forks | Automatic read-only copies of opened Timelines. A fork from the staged copy of a move |
| Mend | Only after every attempt has settled, with no way to close an unknown one |
| Locks | A button that unlocks files after the person has checked them. Two other wordings of the lock rule also failed, so section 11.5 stands |
| Large updates | Always splitting them into byte ranges, and replacing the largest with a marker |
| Take over | Blocking it while an Errand is open. Pausing chat until fresh consent. Starting it from chat |
| Errands | An Errand as the container for all work. A fork as a kind of Errand. A shared board of tasks and claims as a Workspace. A separate swarm screen |
| Network page | A new fleet page with "clear, hazy and lost" in place of Network |
| Authority | Signed capability tokens on grants, remote calls and reports |
| Alerts | One Node that sends all pushes. Default priority for a hold |
| Build order | Remote execution before Mend and take over. Errands before a change of Executor |
