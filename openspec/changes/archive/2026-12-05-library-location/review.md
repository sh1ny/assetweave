# Review

## Metadata

- **Round:** 3
- **Prior round:** Round 2 returned APPROVE_WITH_CHANGES. All five round-1 Moderate findings were resolved by the revision and the owner's four decisions. One spec-wording gap remained (N1): C1's "before creating directories" was not in the spec. Required Change 1 gave the exact edit, with no owner gate.
- **Reviewer:** fresh-context subagent (Claude Agent SDK, claude-opus-5-5)
- **Reviewed:**
  - **Change files:** `openspec/changes/library-location/review.md` (round 2) and `openspec/changes/library-location/specs/library-storage/spec.md`.
  - **Template:** `openspec/schemas/specwright/templates/review.md`.
  - **Scope:** This round only confirms that Required Change 1 was applied. The round-2 scope, the owner-approved decisions (choices 1–4) and the round-2 findings on M1–M5 stand as recorded. Suggestions S1–S5 stay optional and are not reopened.

## Findings

**Required Change 1 (N1): Applied.**
- `specs/library-storage/spec.md:7` now reads: "The core SHALL check every Windows library open before creating the library directory or opening SQLite, even after a preview. It SHALL NOT write during the check and SHALL use the canonical directory for library I/O."
- This matches the round-2 replacement text word for word, including the change from "SHALL not" to "SHALL NOT".
- The requirement now says three things:
  - The check runs before the library directory is created and before SQLite opens.
  - This applies to every open, even after a preview.
  - Nothing is written during the check.
- An implementation can no longer put the check after the `directory.create()` call at `library.dart:139` and still meet the spec. This carries C1/D1 into the spec, which closes N1 and the last gap in M5.
- The rest of the requirement text and every scenario are unchanged from round 2.

### Critical (blocking)

None.

### Moderate

None open. N1 is resolved by applying Required Change 1.

### Suggestions

None new. Round-2 suggestions S1–S5 are still optional and were not re-reviewed.

## Verdict

The one Required Change from round 2 is in place exactly as specified. The owner-approved design is confirmed with no new findings.

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. *(Documentation/bookkeeping: carries the approved C1/D1 invariant into the spec; no owner gate.)* In `openspec/changes/library-location/specs/library-storage/spec.md`, line 7:
   - **Find:** "The core SHALL check every Windows library open before opening SQLite, even after a preview. It SHALL not write during the check"
   - **Replace with:** "The core SHALL check every Windows library open before creating the library directory or opening SQLite, even after a preview. It SHALL NOT write during the check"
   - **Status:** Applied. Re-checked at `specs/library-storage/spec.md:7`.

CHANGES_APPLIED: yes

## Rebuttals

None.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Mywic2NvcGVfcm91bmQiOjMsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IlJlY29yZCBvd25lci1hcHByb3ZlZCBkaWFnbm9zdGljcywgRGFydCB0ZXN0IHNlYW1zLCBmaXhlZC1sb2NhbCByb290IHJlc29sdXRpb24sIGFuZCBNMyByZXF1ZXN0ZWQtcm9vdCBjaGVjazsgZG9jdW1lbnQgaW5zdGFsbCBsYXlvdXQgYW5kIHRlc3QgZWRnZSBjYXNlcy4ifSx7InJvdW5kIjozLCJyZXBhaXJzIjoiU3RhdGUgdGhlIGFwcHJvdmVkIGJlZm9yZS1kaXJlY3RvcnktY3JlYXRpb24gaW52YXJpYW50IGluIHRoZSBsaWJyYXJ5LXN0b3JhZ2UgcmVxdWlyZW1lbnQuIn1dfQ== -->

## Review progress

- Validated round: 3 (scope round 3)
- Repairs before round 2: "Record owner-approved diagnostics, Dart test seams, fixed-local root resolution, and M3 requested-root check; document install layout and test edge cases."
- Repairs before round 3: "State the approved before-directory-creation invariant in the library-storage requirement."
