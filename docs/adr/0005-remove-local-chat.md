# Remove local chat

Yakamoz is only a Gnostic client. Local chat, which ran Turns on this Mac through PositronicKit,
is deleted with its operators, workspaces, terminals, provider settings, SwiftData store, and
five-tab inspector. This completes [ADR 0004](0004-yakamoz-is-a-gnostic-client.md) and supersedes
[ADR 0003](0003-inspector-is-glass.md).

Local chat was more than three times the size of the network client, needed an adaptation for
each PositronicKit version, and had open storage faults. The network client used only its log and
its secret store. Those are now in `YakamozNetwork`, and Yakamoz no longer depends on
PositronicKit directly.

## Considered options

- **Keep both**: rejected — each PositronicKit version costs work in both parts, for a chat that a
  Gnostic Node on the same Mac also offers.
- **Fixes only, hidden by a setting**: rejected — the code still has to build and pass its tests,
  and users meet two kinds of conversations.

## Consequences

A chat now needs a Node. Nobody can look at the assembled prompt, the exact messages to the
provider, or the prompt journal in Yakamoz anymore; that belongs to the Runtime of a Node.

Yakamoz does not open or delete what local chat stored. These files stay on the user's Mac:

- `~/Library/Application Support/me.atkn.Yakamoz/Yakamoz.store`: conversations and operators.
- `~/Library/Application Support/Yakamoz/Agents/<operator ID>/`: the vaults of the operators, with
  their notes and memory.
- `~/Library/Preferences/me.atkn.Yakamoz.plist`: provider settings, next to the broker settings that
  Yakamoz still uses.
- `~/Library/Preferences/me.atkn.Yakamoz.secrets.plist`: API keys of providers in plain text, next
  to the broker password that Yakamoz still uses.

The last commit before the removal has the tag `last-local-chat`. An app built from it still opens
the store.
