# Round 3 result

18 of 25 passed. Total passed so far: 53.

Passed: C01a, C02b, C02+, C03a, C04, C05b, C06a, C07a, O-new-1 to O-new-4, N-new-2, N-new-3,
A-new-1 to A-new-4.
Failed: C01b, C02a, C03b, C05a, C06b, C07b, N-new-1.

Points for round 4:
- C01a passed, but the voters read "dropped write locks" differently. Opus and Astra say a file
  change that already started stays serialized until it ends or is reconciled. Neon's note says the
  locks are dropped. Propose exact wording.
- N-new-1 and X01 both failed, so nothing passed lets an iPhone work with a Zenoh fleet. Opus offered
  "one Node joins both networks as itself and relays nothing between them"; it was not voted on.
- Parts 1 and 2 use different labels for the same controls.
