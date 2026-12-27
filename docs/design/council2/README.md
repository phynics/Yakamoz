# Council 2: Timeline composition

Members: Claude Opus, Gemini Neon, GPT Astra. All three approved the spec.

## Spec

1. [Screens and walkthroughs S1, S2, S3, S5](spec/1-experience.md)
2. [Composing, subagents, forks, chat and the iPhone app: S4, S6, S7](spec/2-fleet.md)
3. [Protocol, safety and build order](spec/3-protocol.md)

## Outside amendments

Passed (3 of 3): X02, the macOS app can supervise a local `gnostic serve`. It is not written into
the spec.
Failed: X01 (Zenoh on iOS and Linux arm64), X03 (test on Android's Linux Terminal).

## Gaps

- Pairing on a Mac that uses only Zenoh and has no MQTT broker: the two messages have no order.
- The short bar on a Mac ("All on Studio") does not show that Codex sends text to OpenAI.
- A file locked for a Timeline that went silent has no unlock button.

## Scores

| Delegate | Round 1 | Round 2 | Round 3 | Round 4 | Round 5 |
|---|---|---|---|---|---|
| Opus | no score | 7 | 7.5 | 8 | 8.5 |
| Neon | no score | 7.5 | 8.5 | 8 | 9 |
| Astra | no score | 6 | 8 | 7.5 | 8.5 |

Ballots: `ballot-r2.md`, `ballot-r3.md`, `ballot-r5.md`. Results: `result-r3.md`, `result-r5.md`.
The briefs and the members' round reports are not recorded here. Source ids in the ballots
(such as RO-15 or O-c2) refer to those reports.

## Council 1

This spec builds on an earlier council. Ids such as C-32 or C-41 are defined in its
[passed amendments](../council/amendments-passed.md), [proposal](../council/proposal.md) and
[rejected items](../council/ledger-final.md). Where the two disagree, this spec is newer.

Gnostic paths are written `G/` or `G:`, Axoloty paths `A/` or `A:`. Code was read at Gnostic
`8ec79e76` and Axoloty `5af91d0b`. Nothing in the spec is built.
