# Round 5 result (final)

Spec approval: Opus yes (8.5), Neon yes (9), Astra yes (8.5).

Passed: D01, D02, D04, D05, D07, D08a, D09-D15, D16b, D17-D21.
Failed: D03a, D03b (2 of 3, needs 3), D03c, D06a (2 of 3, needs 3), D06b, D08b, D16a.

## How the two failed points are applied

- **D03, write locks on close.** Part 3's current rule stands. Parts 1 and 2 remove "dropped write
  locks" and any other wording of their own, and refer to that rule.
- **D06, fork from a staged copy.** It needed a Gnostic change, which did not pass, and Part 3 forbids
  it. Part 1 removes that offer. Only a copy placed under C05b permits a fork while the holder is away.
