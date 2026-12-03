# Review

## Metadata

- **Round:** 3
- **Prior round:** 2 (`openspec/changes/workspace-skeleton/review.md`, APPROVE_WITH_CHANGES, 1 Required Change, `CHANGES_APPLIED: no`)
- **Reviewer:** fresh-context subagent (Claude Agent SDK, claude-opus-5-5)
- **Scope:** I re-checked only round 2's Required Change 1, which fixes M1. I read `openspec/changes/workspace-skeleton/specs/runtime-workspace/spec.md:18-20` and `openspec/changes/workspace-skeleton/design.md:45`, and searched the change for wording that would make a step non-fatal. I edited no files.

## Required Change re-check

| # | Round 2 requirement | Status | Evidence |
|---|---|---|---|
| 1 | **Spec:** the THEN clause must read "the Windows job fails before analysis and reports the mismatch". | **Met** | `spec.md:20` reads exactly: "**THEN** the Windows job fails before analysis and reports the mismatch". The WHEN clause at `spec.md:19` covers both an SDK that differs from the pins and a lockfile that can't resolve the pubspecs. |
| 1 | **Design:** the `flutter --version --machine` comparison step must exit nonzero on a mismatch. | **Met** | `design.md:45` says: "The `flutter --version --machine` comparison step fails if Flutter differs from the 3.50.1 pin or its bundled Dart differs from 3.14.0. Only after that step passes does CI run `flutter pub get --enforce-lockfile`." It names both pins, says the step fails rather than reports, and forbids later steps until it passes. In GitHub Actions a failing step means a nonzero exit, so the job fails. |

**Ordering:** `design.md:45` puts the steps in this order:

1. The SDK comparison.
2. `flutter pub get --enforce-lockfile`, which fails when the lockfile can't resolve.
3. `dart format`.
4. `dart analyze --fatal-infos`.

So both kinds of mismatch fail the job before analysis, which matches the spec's "before analysis".

**Nothing makes these steps non-fatal:** searching the change for `continue-on-error`, `warn`, or `non-fatal` finds nothing in `spec.md` or `design.md`. The only match is the round 2 text quoted in `review.md:18`.

The spec and design now both say clearly that the Windows job fails before analysis on an SDK or lockfile mismatch. M1 is resolved.

## Findings

### Critical (blocking)

None.

### Moderate

None. Round 2's M1 is resolved.

### Suggestions

This round did not re-check round 2's suggestions S1 and S2. I noticed that `design.md:45` now calls `tool/check_clean_machine.ps1 -ConsoleOnly`, which appears to address S2, but I did not check this further.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

None remain. Round 2's Required Change 1 has been applied to both `spec.md:20` and `design.md:45`.

CHANGES_APPLIED: yes

## Rebuttals

None.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Mywic2NvcGVfcm91bmQiOjMsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6Ik5hbWUgYW5kIHNlcGFyYXRlIGZhdGFsIENJIGNoZWNrczsgcGluIGFuZCB2ZXJpZnkgU0RLIGFuZCBsb2NrZmlsZTsgcmVtb3ZlIHN0YWxlIGJ1aWxkIG91dHB1dHM7IGNvdmVyIHByb2Nlc3MgZmFpbHVyZSB3aXRoIHJlYWwgdG9vbCBpbnZvY2F0aW9uczsgcmVjb3JkIE1hdGVyaWFsIHBpbiBhbmQgY2xlYW4tbWFjaGluZSB2ZXJpZmljYXRpb24gbGltaXRzLiJ9LHsicm91bmQiOjMsInJlcGFpcnMiOiJTdGF0ZSBleHBsaWNpdGx5IHRoYXQgYW4gU0RLIG1pc21hdGNoIGZhaWxzIHRoZSBXaW5kb3dzIGpvYjsgbmFtZSB0aGUgY29uc29sZS1vbmx5IHN3aXRjaC4ifV19 -->

## Review progress

- Validated round: 3 (scope round 3)
- Repairs before round 2: "Name and separate fatal CI checks; pin and verify SDK and lockfile; remove stale build outputs; cover process failure with real tool invocations; record Material pin and clean-machine verification limits."
- Repairs before round 3: "State explicitly that an SDK mismatch fails the Windows job; name the console-only switch."
