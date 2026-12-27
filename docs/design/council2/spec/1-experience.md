# Part 1: Experience

Author: Claude Opus. Everything here is new unless it says "today". Text in quotes or boxes is exact. Bold words are buttons or menu items.

## 1. Words

| Word on screen | Meaning |
|---|---|
| **Timeline** | One piece of work and its history. It keeps its identity when its parts change |
| **Held by** | The one machine that keeps the Timeline's history and accepts new Turns |
| **Executor** | What does the work: Codex on MacBook, or OpenAI API on iPhone. In code, a Runtime instance |
| **Folder** | Where the Executor starts, on the Executor's machine |
| **Workspace** | Files or tools attached to a Timeline, on any machine |
| **On hold** | A part that the Timeline needs is missing |
| **Mend** | Replace or remove the missing parts. Same Timeline |
| **Fork** | Start a new Timeline from a Turn of this one |
| **Take over** | Change which machine holds the Timeline |

An Executor with a shell uses its Folder directly, and can also reach other files that its user account can reach. It uses a Workspace only through tools that Yakamoz can check.

The screen never says Node, Span, Session, term or journal, except in the Inspector.

One label for each control and message, in all parts of this spec:

| Use | Not |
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

## 2. The model a person learns

1. A Timeline has one holder, one Executor, and any number of Workspaces.
2. Each part has a machine. The bar under the title always names it.
3. Opening is looking. **Send** is working. Neither moves anything.
4. If a part goes missing, the Timeline goes on hold and waits. Its history stays readable, and nothing restarts by itself.

## 3. Screens

### 3.1 The bar

Under every Timeline title:

```text
Trip notes
Held by iPhone · OpenAI API on iPhone · Folder: iPhone · + travel-docs (MacBook)
```

- If all parts are on one machine: "All on this iPhone" or "All on Studio". A click shows the full form.
- With OpenAI API on iPhone, the short form names it: "Held on iPhone · OpenAI API". "All on this iPhone" is only for Apple on-device.
- A missing part shows a hatched background and the word: "OpenAI API on iPhone, missing". Meaning never depends on color or pattern alone.
- In a narrow pane the bar becomes "3 machines ▾".
- VoiceOver reads each part: "Executor, OpenAI API, on iPhone, available, button".

Each part is a menu:

| Part | Menu |
|---|---|
| Held by | **Take Over…**, **Put a Copy on…**, Show in Network |
| Executor | **Change Executor…**, Show in Network |
| Folder | Copy Path, Show in Finder (only on its own machine) |
| Workspace | **Access…**, **Detach…**, Show in Network |
| + | **Attach Workspace…** |

An action that a machine cannot do stays visible, disabled, with its reason: "Studio runs an older Gnostic and can't give up Timelines." Under it, the fallback: **Continue in a New Timeline…**.

**Put a Copy on…** asks which machine keeps the copy. The copy is fixed, can only be read, and shows its last Turn. No copy is made by itself.

### 3.2 Sidebar and Network

The sidebar lists Timelines. A row has the title, then the holder's name. A Timeline on hold shows "Ⅱ On hold" in place of its last activity.

**Network** (⌘0) has a switch: **Machines · Executors · Workspaces**.

- *Machines*: what each machine holds and offers.
- *Executors*: where text goes, "2 of 3 busy", and the Timelines that use it.
- *Workspaces*: who reads, who writes, and who has the write lock.

### 3.3 What happened to my message

One set of states everywhere:

| Text | Meaning | You can |
|---|---|---|
| "Not sent" + reason | It never left this app. The draft is still there | Send |
| "Checking…" | It left, and no answer came. Yakamoz looks it up | Wait |
| "Accepted · waiting for Executor" | The holder has stored it. The Executor has not answered yet | Stop |
| "Working" | The Executor has started on it | Stop |
| "Refused" + reason | The holder or the Executor said no. Nothing was queued. The draft is still there | **Try Again**, or change something |
| "Waits for you" | An approval is open | Review |
| "Stop sent, not confirmed" | Stop was asked for | Wait |
| "Done", "Stopped", "Failed" + reason | Final | |
| "Result not known" | Nobody can say how it ended | Check Again |

**Send** and **Try Again** are never offered while a message is "Checking…". A holder that can't be reached can't confirm that a message did not arrive, so that is "Checking…" and never "Not sent". Yakamoz never sends a message by itself.

### 3.4 Approvals

```text
OpenAI API on iPhone wants to change a file
packing.md in travel-docs (MacBook)
+ 1 rain jacket
+ 2 power adapters
                                        [Deny]  [Allow]
```

- If a part of the request is missing, the card says "This request is not complete" and has no **Allow**.
- After a click: "Answer sent". Then one of: "Allowed. The file was changed", "Denied", "Already answered on iPhone", "Expired. Nothing was changed".
- If the machine with the file vanishes after **Allow**: "Allowed. It's not known whether the file was changed." **Check Again**.
- **Allow** has no keyboard shortcut, and there is no "Allow All" (today's rule).

## 4. S1: a Timeline starts on the iPhone

An iPhone app cannot start other programs, so Codex CLI cannot run there. The app contains its own Executor.

### 4.1 First start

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

- **OpenAI API** opens a field for the person's own key. It is kept in this iPhone's Keychain and never leaves it, except to call OpenAI.
- With a saved key, **OpenAI API** is preselected for new Timelines. Before its first use the screen says: "Sends messages and file contents to OpenAI · API charges apply".
- An existing Timeline never changes its Executor by itself, also when a key is saved or an Executor stops being available.
- **Apple on-device** is disabled where iOS says it is not available, with iOS's reason.
- With neither: "No Executor on this iPhone. You can write a draft, or start on another machine." **Save Draft**, **Pair with a Mac…**

### 4.2 The first Turn

1. Tap **New Timeline**. The sheet has a title, the Executor, and "Files: Trip notes (a new folder in this app)". **Add Folder from Files…** adds a folder you pick. Tap **Create**.
2. The bar reads "Held on iPhone · OpenAI API". No other machine or broker is needed.
3. Type "Make a packing list from my notes" and tap **Send**.
4. If the Executor wants to save a file, an approval card appears.
5. The answer appears. While it works, a line says "Keep Yakamoz open until this is done."

**What the iPhone does.** It stores the Timeline and your message first, then calls the Executor inside the app. Each tool use and piece of the answer is stored as it arrives.

### 4.3 When it goes wrong

| What happened | The screen says | Buttons |
|---|---|---|
| No internet, OpenAI API | "Can't reach OpenAI. Your message is still here." | **Change Executor…** |
| Key refused | "OpenAI refused the key. Your message is still here." | **Open Settings** |
| On-device conversation too long | "This conversation is too long for Apple on-device." | **Change Executor…**, **Fork…** |
| App closed or locked during a Turn | "Interrupted when Yakamoz closed. What arrived is above." | **Send Again…** |

**Send Again…** puts the message in an empty composer, with the line "The first try may already have changed files." It does not send.

If the composer already has text, the message is offered as **Copy Message** instead. A draft is never replaced.

## 5. S2: at the Mac

### 5.1 Prepare the Mac, once

To hold Timelines, a Mac needs its own Gnostic Node. In Settings ▸ This Mac:

```text
☑ Keep Timelines on this Mac
   Runs Gnostic in the background. If you turn this off, Timelines
   held here can't be used from other machines.
```

Yakamoz starts and watches that process, and stores no Timeline itself.

### 5.2 Pair, once

1. On the Mac: Network ▸ **Pair iPhone…**. A sheet shows a six-digit code and a QR code.
2. On the iPhone: Settings ▸ **Nearby**. "MacBook" appears. Tap it and enter the code, or scan.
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

In this example the person has selected the folder.

A Timeline made on the iPhone starts as "Only on this iPhone". The sheet lists every one of them, and each can be unticked. **Share** changes the ticked ones to "My machines". Timelines made later stay on the iPhone until you choose **Share…** in the Timeline's menu. On a Mac, a new Timeline starts as "My machines".

| What happened | The screen says |
|---|---|
| iPhone may not look at the local network | iPhone: "Yakamoz can't look for nearby machines. Allow Local Network for Yakamoz in Settings." **Open Settings** |
| The Mac uses only Zenoh | Mac: "iPhone can't join a Zenoh network. The machines that work with it must use the same MQTT broker." **Open Network Settings…** Nothing is switched for you |
| No MQTT broker is configured | Mac: "No MQTT broker is configured. Set up a broker reachable by both devices in Network Settings." **Open Network Settings…** |
| No broker answers | Both: "Can't reach the MQTT broker at studio.local. Your Timelines on iPhone still work." |
| Wrong code | iPhone: "That code didn't match. Ask the Mac for a new one." |

A Mac can join one MQTT and one Zenoh network at the same time, and passes nothing between them. A Timeline held by that Mac can then use the iPhone's Executor on one network and a Workspace on the other. Sharing on one network gives no rights on the other.

### 5.3 Look, then work

*Trip notes* appears in the Mac's sidebar with "iPhone". Click it to see its history and new text as it arrives.

Type "What about rain?" and press **Send**. The Turn runs on the iPhone, and both screens show it. The iPhone shows: "MacBook is using this iPhone. Keep Yakamoz open."

Nothing moved. The iPhone still holds the Timeline, and the bar still says so.

If both devices send at once, one Turn starts. The other sees: "Refused · this Timeline is working on Turn 3. Nothing was queued. Your message is still here."

### 5.4 Take over only the Timeline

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

If the Mac is paired and the Timeline is idle and shared, one click is enough. A Timeline that is "Only on this iPhone" can't be taken over until you share it. The iPhone refuses the move before anything is copied.

If the new holder can't use a remote Executor yet, the sheet replaces the "Stays" row:

```text
Executor     Codex on MacBook ▾
Folder       A new empty folder ▾
OpenAI API on iPhone can't be used from MacBook yet.
```

- The Timeline moves first. The Mac then changes the Executor and the Folder in one recorded step. If that step fails, the Mac holds the Timeline and it is on hold, with **Mend…**.
- The Executor list has a second choice: "Keep OpenAI API on iPhone (on hold for now)". The Timeline then moves with its parts unchanged and is on hold.

If a Turn is running, the button is replaced by **Take Over After This Turn** and **Stop Turn and Take Over**. If the Stop is not confirmed, the move does not start.

**What each machine does**

1. The iPhone stops accepting Turns for this Timeline.
2. The Mac copies the history and checks that it is complete.
3. The iPhone gives the Timeline up. This cannot be undone.
4. The Mac receives proof of that and starts to hold it. The iPhone keeps a copy that can only be read.

The screen shows "Copying 2.1 of 5.0 MB", then "Waiting for iPhone to confirm", then "Held by MacBook".

**If contact is lost**

| When | iPhone says | Mac says |
|---|---|---|
| Before step 3 | "Still held by this iPhone. MacBook isn't answering." **Cancel Move** | "Move not confirmed. iPhone isn't answering." **Check Status** |
| After step 3, before step 4 | "Given to MacBook. Not confirmed yet." **Check Status**. No Cancel | The same text. The Mac can't tell these two moments apart, and does not pretend to |
| After step 4 | "Given to MacBook. Not confirmed yet." It clears at the next contact | "Held by MacBook". It works |

- After **Cancel Move**, the iPhone continues, and the Mac discards its copy at the next contact.
- The copy that a move makes can't be used for a fork, also when it is complete. While the holder is away, only a copy that you made with **Put a Copy on…** can be forked.
- At most one machine ever accepts Turns. For a while it can be none.

### 5.5 Attach a Mac Workspace

Press **+** ▸ **Attach Workspace…** and choose *travel-docs*.

```text
Attach travel-docs (MacBook)
Reading     ◉ Allow without asking   ○ Ask each time
Writing     ◉ No   ○ Ask before each change

Files it reads are sent to OpenAI, because the Executor is
OpenAI API on iPhone.
                                        [Cancel]  [Attach]
```

The last sentence names the Executor's own destination. If that is not known: "It is not known where this Executor sends text."

If another Timeline already writes there, the choice in 7.2 appears first.

**Detach…** asks: "Trip notes can no longer use travel-docs. No files are deleted. What was already read stays in the history."

### 5.6 Keep working

This needs a remote Executor, which ships after Take Over (part 3, section 3.8).

Type "Compare my list with the checklist in travel-docs" and press **Send** on the Mac.

- The Mac stores the message and asks the iPhone's Executor to run it.
- When the Executor wants a file from *travel-docs*, the request goes to the Mac, which holds the Timeline. The Workspace's machine checks it again.
- The time for an approval doesn't count against the tool. After that, the Workspace's machine has 60 seconds, unless it states another limit. If no result arrives, the Executor gets "No answer from travel-docs. It is not known if the change was made." For a read it gets only "No answer from travel-docs." Neither is repeated by itself.
- Approvals appear on both screens. The first answer counts.
- The answer is stored on the Mac.

If this Mac also has an Executor, **Change Executor…** lists it first: "Codex on MacBook". For work on Mac files this is usually better.

## 6. S3: the iPhone leaves

### 6.1 On hold

The hold appears when a needed part stops answering. If the app is closed or locked, the iPhone says goodbye and names the Turns that still run:

- With no running Turn, the hold shows at once.
- With a running Turn, the Mac shows "iPhone is closing. Finishing Turn 15…". **Send** is off and there is no **Mend…** yet. If the answer arrives, it is stored, and then the hold shows. If contact ends first, the hold shows as below.

If the iPhone just disappears, the network needs about 45 seconds to notice. Until then a running Turn says "No news from iPhone for 20 s".

```text
Ⅱ On hold · no contact with iPhone since 14:02
  Missing    OpenAI API on iPhone · its Folder
  Turn 15 was running there. Its result is not known.
  [Mend…]  [Fork…]            ☐ Tell me when iPhone is back
```

- Waiting is what happens if you do nothing.
- The first line gives a reason only if the iPhone gave one: "Yakamoz on iPhone was closed or locked."
- You can read and write a draft. **Send** is off: "Send works again when this Timeline has an Executor."
- Every attached Workspace counts as needed until it returns, or you replace or detach it.

### 6.2 Mend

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
- If the replacement disappears first: "Codex on Studio stopped answering. Nothing was changed."

**What the Mac does.** It records all changes as one step, ends the old Executor's rights, and opens a new conversation for the new one. Files that the closed Turn may still be changing follow the rule in part 3, section 3.6.

**After Mend** the transcript shows a line: "Codex on MacBook continues from here. Turn 15 closed: result not known." Above the composer:

```text
Your next message also tells Codex:  "This Timeline has 15 earlier
Turns. You can read them with timeline_history."   [Edit]  [Remove]
```

Turn 15's message is not put back by itself. The Turn has **Copy Message**. Nothing runs until **Send**.

### 6.3 Fork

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

A Turn whose result is not known can't be a starting point. The original stays on hold, unchanged. Each links to the other.

### 6.4 If the iPhone still held the Timeline

If you never took over, the holder itself is gone:

```text
Holder unavailable. Last seen at Turn 12.
[Fork from Copy…]
```

- You can wait and keep your draft. **Send** is off.
- Mend is off: "Only iPhone can change this Timeline's parts."
- **Fork from Copy…** needs a copy that you put on a reachable machine before (3.1), and that you may use. The copy says "Copy of Turns 1 to 12, made 13:40". It does not grow by itself.
- Without a copy: "There is no copy on another machine. This Timeline continues when iPhone is back."

### 6.5 The iPhone comes back

| You had | What happens |
|---|---|
| Waited; Turn 15 finished | The answer appears: "Finished at 14:03 on iPhone." The hold ends |
| Waited; Turn 15 was cut off | "Turn 15 was interrupted on iPhone." The hold ends. **Send Again…** as in 4.3 |
| Waited; the app was restarted | The hold ends. "OpenAI API on iPhone has a new conversation. It can read the earlier Turns, but doesn't remember them." |
| Mended | The iPhone learns that it was replaced and stops. If it had a result, Turn 15 gets the note "Late result from iPhone, not used" with **View** and **Quote**. **Change Executor…** lists it again |
| Forked | The original's hold ends. The fork goes on. **Bring Back to "Trip notes"…** lets you pick a Turn, and puts a quote in the original's composer |
| Never taken over | The iPhone still holds it, and it goes on there |

Nothing is sent when a hold ends. Your draft is still there.

**What the iPhone itself shows while it is away.** For a Timeline that the Mac took over: "Held by MacBook, which can't be reached. You can read Turns 1 to 14." **Fork from Copy…** is there only if you put a copy on this iPhone before.

## 7. S5: sharing

### 7.1 Several Timelines, one Executor

Each Timeline has its own conversation with the Executor. Nothing is mixed. They share its account and its machine, and the operator sets how many Turns may run at once.

"Refused · Codex on Studio is busy with 3 of 3 Turns: Frame plan, Trace, and 1 private Timeline. Nothing was queued. Your message is still here." **Try Again**, **Change Executor…**

There is no queue. A Timeline that you may not see is only counted.

### 7.2 Several Timelines, one Workspace

Any number may read. When a second Timeline wants to write:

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

- *Own copy* is the default for Git folders, and is not offered for others. There, *Take turns* is the default.
- The last paragraph appears only if an Executor with a shell shares the files' machine.
- With a Node that can't order writes, only *Read only* is offered, with the reason.

**Own copy.** The bar shows "gnostic (Studio), branch yakamoz/trip-notes". Joining branches is ordinary Git work. **Detach…** then asks: "Keep the copy" or "Delete the copy. It has 2 uncommitted changes."

**Take turns.** The first change in a Turn takes the write lock. It ends when the Turn ends.

| What happened | The person sees | The other Executor gets |
|---|---|---|
| Locked by another | "Waits for Frame plan, Turn 8, to finish writing" | "gnostic is being changed by Frame plan, Turn 8. Nothing was changed." |
| The file changed since it was read | "notes.md changed after it was read. The change was not made." | The same text, and must read again |
| The lock's Timeline went silent | "Locked by Frame plan, Turn 8. No contact since 14:02." | As in the first row |

When such a file can be changed again follows the rule in part 3, section 3.6.

## 8. The laptop rehearsal

Sections 5 to 7 are proven first with a laptop in the role of the iPhone, then on a real iPhone. The screens are the same. Two things differ:

- The laptop's Executor can be Codex CLI, with a shell. The Mend sheet then adds: "Codex's own shell on laptop can't be stopped from here."
- A closed laptop gives no notice, so its hold appears later.

S1 and locking can be proven only on an iPhone.
