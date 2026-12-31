# Review

## Metadata

- **Round:** 2 of 2
- **Prior round:** APPROVE_WITH_CHANGES — two required changes to D2.
- **Reviewer:** Cross-model CLI (OpenAI Codex)
- **Reviewed:** Round 1 findings, revised `design.md`, `proposal.md`, `.openspec.yaml`, the Specwright review schema and template, the export helper and tests, and cited source ranges relevant to the revisions. Static review only.

## Findings

### Critical (blocking)

None. Both required changes are resolved.

**C1 — Resolved.** D2 now exercises wrong input and EOF independently at both `disputed` barriers. The second case requires a normal `go` at `before-replace` before observing `after-replace` and injecting the failure. This matches the helper's execution order (`export_process.dart:51–64`) and the parent's protocol (`export_process_test.dart:168–182`). Natural exit is required in every case.

**C2 — Resolved.** D2 now stops launches at the measurement cutoff, accounts for every outstanding start, excludes killed helpers from successful completions and requires termination before resource reuse. Incomplete accounting cannot pass. A fixed-helper hang stops the investigation regardless of the old-arm count. The 30-minute job limit does not weaken these conditions.

### Moderate

None outstanding within this round's scope.

The revisions to M1, M2 and M3 correctly distinguish the combined subscription-and-cancellation change, document stdin consumption and correct the release-line bound. Removing the unused `dart:async` import is appropriate.

### Suggestions

**What can we delete?** D1 already removes the unnecessary iterator, both cancellation calls and their import. The synchronous read remains the simplest standard Dart solution.

The brief does not require the probability estimates, three-run allowance or exactly 20 repetitions per malformed-input case. These are optional measurement details, not permanent machinery. No further deletion is required for approval.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **Applied and verified:** D2 exercises both `disputed` failure positions independently, after observing the targeted event, and requires natural exit.
2. **Applied and verified:** D2 accounts for every start before evaluating success, requires confirmed termination before resource reuse and prevents incomplete runs or fixed-helper hangs from passing.

CHANGES_APPLIED: yes

## Rebuttals

None. Both required changes were applied as requested.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Miwic2NvcGVfcm91bmQiOjIsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IkQyIHRlc3RzIGJvdGggZGlzcHV0ZWQgYmFycmllcnMgd2l0aCBhIHdyb25nIGxpbmUgYW5kIGNsb3NlZCBzdGRpbjsgRDIgYWNjb3VudHMgZm9yIGV2ZXJ5IHN0YXJ0LCB3aXRoIGEgOTAtc2Vjb25kIGhhbmcgcnVsZSBhbmQgYSAzMC1taW51dGUgam9iIGxpbWl0OyB3b3JkaW5nIGFuZCBjaXRhdGlvbnMgY29ycmVjdGVkIGZvciBNMSB0byBNMyJ9XX0= -->

## Review progress

- Validated round: 2 (scope round 2)
- Repairs before round 2: "D2 tests both disputed barriers with a wrong line and closed stdin; D2 accounts for every start, with a 90-second hang rule and a 30-minute job limit; wording and citations corrected for M1 to M3"
