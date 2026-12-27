# Keep the Mac a client and isolate the iPhone host

**Accepted 27 December 2026 · [#103](https://github.com/phynics/Yakamoz/issues/103).**
The [composition design](../design/timeline-composition.md) needs an offline
phone and a Mac that can receive a Timeline. This decision amends the
consumer-only rule in [0002](0002-embed-gnosticcore-consumer-client.md)
and [0004](0004-yakamoz-is-a-gnostic-client.md) for an iPhone target only. It preserves
[0005](0005-remove-local-chat.md). The Mac can supervise an optional external
installation. Shipping the iPhone host requires a supported Gnostic release.

## Who holds the history

| Setup | Start and work | Close, quit and restart |
| --- | --- | --- |
| Mac client | Connect to existing machines without a local service or model account. The holder writes the journal. Yakamoz reads through the public client API. | Closing a view leaves its Turn running. Closing a Timeline or quitting discards its in-memory draft and transcript. The holder retains the journal. |
| Mac with **Keep Timelines on this Mac** | Start and supervise a separate `gnostic serve` process on explicit opt-in. Only that process can own a local journal. The app still connects as a client. | Closing a view never stops the service. Disabling supervision preserves journals. On quit request a graceful stop. Relaunch checks the selected state folder and network before restarting. Leave login unchanged. |
| Offline iPhone | A foreground Node in the phone app container records the prompt before dispatch to an in-process Executor. Local work needs no broker. External providers still need a network connection. | Lock or quit may interrupt work. Reopen from the Node's journal, reconcile outcomes and keep unsent drafts separate. Never send on resume. |

On Mac, settings and the existing MQTT password use the app's preferences. Window
restoration keeps identifiers. Files, model credentials and execution belong to the
machines providing them. The client must never open a journal, cache network content
on disk or treat a remote path as a local Finder destination.

On iPhone, the app owns settings, unsent drafts and its starting Folder. Files
chosen through Files stay with their provider. Attach each selected scope as
a revocable Workspace and check access on every tool call. Keep the user's
model key in the iPhone Keychain. Keep signing keys outside Executor access
on either platform. Moving a Timeline transfers neither credentials nor files.

Resume only a matching Session with evidence of continuity. Ask before starting
a fresh conversation after losing context. If the outcome is ambiguous, stay on
hold. Starting fresh does not settle a previous Turn or authorize a second write.

## Supervision on Mac (#107)

Use a trusted executable, configuration and state folder explicitly chosen by the operator.
Store those paths and the opt-in in the current profile. Start `gnostic serve` directly,
without installing a login item or inheriting broker overrides. Gnostic owns its state
folder and takes the exclusive lock. The client checks for a current lock and matching
advertisements before startup. Only a retained child process can receive a stop request.
If the app crashes and the service survives, leave it alone. Retry requires a click.

For the pinned release, match the service's initial advertisement signal with the
configured Node ID on the same network. Require one advertising provider before showing
Ready. Recheck the CLI signal, lock convention and manifest fields when updating Gnostic.

## Dependency boundary

Use an iPhone-only target for the embedded Node. Its
[typed Executor interface](../design/gnostic-contract-decisions.md#941-run-offline-on-iphone)
lets the phone app supply model implementations and platform file access.
Gnostic owns admission, journal recovery and tool authorization. Network
membership has a separate lifetime. Never fall back to a cloud model automatically.
Keep host code out of the Mac app and its network library. The Mac imports Gnostic
only at the existing transport boundary and works without a local executable.

Gnostic still needs independent review and approval of its own hosting contract
in [#941](https://github.com/phynics/Gnostic/issues/941). Prove interruption
and recovery on a real iPhone in [#106](https://github.com/phynics/Yakamoz/issues/106).
Keep #42 for the 0.5 release. Track each later pin separately and verify the real
wire path before enabling capabilities. No local package override belongs in a commit.
