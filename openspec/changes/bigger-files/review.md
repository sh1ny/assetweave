# Review

## Metadata

- **Round:** 2 (confirmation only)
- **Prior round:** Round 1, APPROVE_WITH_CHANGES: no Critical findings, four Moderate findings and eight Required Changes.
- **Reviewer:** cross-model, Claude Opus 5.6 (`claude-opus-5-6`) through the Claude Agent SDK, read-only. The requester states that Astra authored the design, so the author and reviewer are from different model families.
- **Reviewed:** the prior `review.md`; `design.md` D1, D2, D4 and Risks; the changed passages in the `artwork-capture`, `desktop-workbench` and `artwork-media` delta specs.
- **Not checked:** source code and unrelated plan text. Nothing was executed. The recount of 220 private headers is the planner's result, not independently verified.

## Findings

### Critical (blocking)

None.

### Moderate

All prior findings are fixed. The repairs introduce no new blockers.

- **M1. Drive-full message and retry: fixed** (changes 1–3).
  - `design.md:66` translates SQLite FULL before `protectStorage`, returns `INCOMPLETE_CAPTURE` without an ordinal or reason, and has the app show the core message. It keeps the draft and retries with the same operation ID.
  - `specs/artwork-capture/spec.md:45` requires the path-free result to say that the library drive filled up.
  - `specs/desktop-workbench/spec.md:17-20` forbids the "busy" and "nothing changed" messages. It also lets an unchanged retry reach the core when the estimate exceeds free space.
- **M2. Unworkable migration checks: fixed** (changes 4–5).
  - `design.md:48` now relies on a failed row rolling back the whole upgrade. The row comparison and `PRAGMA foreign_key_check` are in the populated upgrade test.
  - The instruction to reject a claimed v8 is gone from D1.
- **M3. Repeated encoded textures: fixed** (changes 6–7).
  - `specs/artwork-media/spec.md:80` sets the 134,217,728-byte encoded limit and the counting rule. Lines 90–92 add the testable refusal scenario.
  - `design.md:99` uses the same rule and limit before import.
  - The planner's recount reports a maximum of 101,900,047 bytes, with none of the 220 models over the limit. `design.md:29` records this. On that result, no model needs to go to the owner under this rule.
- **M4. Release gate that missed the deadline: fixed** (change 8).
  - `design.md:235` opens captured files through the core display, description, thumbnail and frame reads. It rules out `checkModelDisplay` alone and applies the 30-second open deadline.
  - It also names the only parts that may be built before the gate.

### Suggestions

None new. The Round 1 suggestions remain non-blocking and were not reopened.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

This confirms the eight repairs only. It is not owner approval. The owner decisions and the Opus disk drawing remain pending.

## Required Changes

All eight Round 1 edits are present as written. No further changes are required.

1. **`design.md`, D2, SQLite FULL translation and app message:** applied, line 66.
2. **`specs/artwork-capture/spec.md`, "Lose free space after the check":** applied, line 45.
3. **`specs/desktop-workbench/spec.md`, "Retry after the drive fills":** applied, lines 17–20.
4. **`design.md`, D1, rollback and populated upgrade test:** applied, line 48.
5. **`design.md`, D1, deletion of the claimed-v8 check:** applied, absent from D1.
6. **`specs/artwork-media/spec.md`, encoded limit and new scenario:** applied, lines 80 and 90–92.
7. **`design.md`, D4, encoded-byte counting rule:** applied, line 99.
8. **`design.md`, Risks / Trade-offs, core-read measurement and pre-gate scope:** applied, line 235.

CHANGES_APPLIED: yes

## Rebuttals

None. M1–M4 were fixed as cited above, with no rebuttals to accept.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Miwic2NvcGVfcm91bmQiOjIsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6Ik0xIHByb3BhZ2F0ZSBkaXNrLWZ1bGwgZmFpbHVyZXMgYW5kIHByZXNlcnZlIHJldHJ5OyBNMiB0ZXN0IHRoZSB0cmFuc2FjdGlvbmFsIG1pZ3JhdGlvbiB3aXRob3V0IHJ1bnRpbWUgc2NoZW1hIGluc3BlY3Rpb247IE0zIGNvdW50IHJlcGVhdGVkIGVuY29kZWQgcGljdHVyZXMgYW5kIHJlY291bnQgaGVhZGVyczsgTTQgbWVhc3VyZSByZWFsIGNhcHR1cmVkIGZpbGVzIHRocm91Z2ggcHJvZHVjdGlvbiBkZWFkbGluZXMuIn1dfQ== -->

## Review progress

- Validated round: 2 (scope round 2)
- Repairs before round 2: "M1 propagate disk-full failures and preserve retry; M2 test the transactional migration without runtime schema inspection; M3 count repeated encoded pictures and recount headers; M4 measure real captured files through production deadlines."
