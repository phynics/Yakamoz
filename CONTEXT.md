# Yakamoz

Yakamoz is a single-user macOS Gnostic client (ADR 0004).
[ADR 0006](docs/adr/0006-timeline-hosting-by-platform.md) limits foreground
hosting to a future iPhone target. Its starting Folder belongs to the app.
Files picked by the person are checked Workspaces.

## Timeline controls

**This Mac** controls a separate Gnostic service. The service owns the local journals.
Yakamoz can stop only the process it started.

A **machine** is a Node. **Held by** names the machine that records history and
accepts Turns. The **Executor** is a Runtime instance. Its **Folder** is the
starting directory for the Project. A shell may reach other files. An attached
**Workspace** provides tools and can live elsewhere. **On hold** means a
required part is unavailable. History and drafting remain available.

The terms below describe the pinned Mac client and its network in code
and diagnostics. The future phone adapter has a separate hosting boundary.

## Language

Gnostic owns this vocabulary; these entries record only how the terms surface in Yakamoz.

**Gnostic client**:
Yakamoz's role on a Gnostic network: it discovers and interacts with Nodes, Runtime
instances, Timelines, and workspaces without hosting anything. Advertising presence is a
possible future capability, not current behavior.
_Avoid_: node, host

**Node**:
A Gnostic host that owns Timelines, supervises Runtime instances, and advertises its objects.
_Avoid_: server, broker (the broker is transport, not a Node)

**Runtime instance**:
An ACP process supervised by a Node that executes a Timeline's Turns. It owns its model and
provider selection. Yakamoz shows it as an attribute of a Gnostic Timeline. The composition bar calls it an Executor (`NetworkRuntime`).
_Avoid_: operator, agent, Ascendant (Gnostic's name before 0.5)

**Session**:
A Node's record of a Runtime's conversation state for a Gnostic Timeline. Changing the
Project opens a new Session on the same Timeline.
_Avoid_: conversation, thread

**Project**:
The working directory a Gnostic Timeline's Session runs in: a local directory or a scratch
directory that Gnostic manages. It is not a Network workspace.
_Avoid_: workspace

**Gnostic Timeline**:
A remote conversation identity, owned by one Node and addressed by Gnostic operations.
Yakamoz does not own it.
_Avoid_: conversation, thread

**Network workspace**:
A discovered capability resource, such as a folder with its tools, that a Gnostic Timeline can
attach.
_Avoid_: folder

**Network turn**:
A Gnostic Timeline-addressed operation executed by a Runtime instance whose updates the
client streams. Its Node owns it, so it outlives the view, the app, and the connection.

**Follow**:
To watch a Network turn until its terminal update: live updates, with replay for the gaps.
Yakamoz follows its own Turns and those of other clients.
_Avoid_: subscribe, poll

**Lost Turn**:
A Network turn that Yakamoz stopped seeing. It can still be running on its Node, so it is
neither failed nor refused.
_Avoid_: failed turn

**Refused Turn**:
A Network turn that its Node did not start, for example because the Timeline was busy.
_Avoid_: failed turn

**Inspector**:
The right-hand column of a Timeline: the diagnostics of its Node, and the raw network events. It
holds no settings.
_Avoid_: panel, debugger
