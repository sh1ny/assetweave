# Review

## Metadata

- **Scope:** Narrow, owner-authorized check of the D3 exception removal only (item 762, event e21051). This is not a new full design round.
- **Prior rounds:**
  - Round 1: `APPROVE_WITH_CHANGES`, changes not yet applied.
  - Round 2: `APPROVE_WITH_CHANGES`, M1 and M2 confirmed resolved, `CHANGES_APPLIED: yes`.
- **Reviewer:** Claude (claude-opus-5-6)
- **Reviewed:** `review.md` for history, the affected passages of `proposal.md`, `design.md`, `tasks.md` and the spec delta, and the listed ranges of `export_catalog.dart` and `export_service.dart`.
- **Method:** Reading only. No commands, tests or edits.

## Findings

### Critical (blocking)

None.

### Moderate

None.

### Checks supporting approval

- **Consistent documents:** `proposal.md:10`, `design.md:42-50,59` and `tasks.md:17-18` describe the same normal protected move. No prior-plan lookup remains. The spec delta contains no exception that contradicts D3.
- **Completed defaults stay put at startup:** Classification rebuilds the default path from the recorded extension, so a completed `.bin` stays `in-sync` (`export_catalog.dart:869-877,897`). The sweep selects only pending slots or those with preserved backups (`export_catalog.dart:752-753`). No new startup scan is needed.
- **Unfinished writes are safe:** Retry handles preserved backups and recovers each pending planned file before it chooses the new path. It also adds the unfinished `.bin` to the known files (`export_service.dart:481-516`). If recovery leaves anything outstanding, it stops before publication.
- **The old file is removed last:** Cleanup follows publication and removes only a `.bin` whose bytes match a known record (`export_service.dart:707-743`).
- **Edits block visibly:** An edited old `.bin` is outside the new plan's paths, so overwrite consent cannot approve it (`export_service.dart:606-638`). An edit detected during cleanup also returns `blockedModified`.
- **Custom `.bin` stays:** A custom target uses its stored path exactly (`export_service.dart:843-845`).
- **Simplest-first and libraries-first:** The removal deletes a special case and reuses the existing recovery, hash and cleanup checks. It adds no custom mechanism or dependency.

Task 1.2 covers these cases, but its tests have not been written or run yet.

## Verdict

VERDICT: APPROVE

This approval covers only the D3 exception removal.

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Mywic2NvcGVfcm91bmQiOjMsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IkNvcnJlY3RlZCB0aGUgdHJpbW1lZCBzb3VyY2UtbmFtZSBib3VuZCB0byAyMDAgVVRGLTE2IHVuaXRzLiBBZGRlZCBDMyBuYW1pbmcgUkVBRE1FLm1kIGZvciBjdXN0b20gLmJpbiBhbmQgZ2xURiBpbnN0cnVjdGlvbnMsIGFuZCBsaW5rZWQgRDMgYW5kIFJpc2tzLiJ9LHsicm91bmQiOjMsInJlcGFpcnMiOiJPd25lciBpdGVtIDc2MiByZW1vdmVkIHRoZSBwcmlvci1wbGFuIGV4Y2VwdGlvbiBhbmQgaXRzIHN1cHBvcnRpbmcgcmVxdWlyZW1lbnRzLCB0ZXN0cyBhbmQgaW5zdHJ1Y3Rpb25zLiBOb3JtYWwgcHJvdGVjdGVkIG1vdmVzIGFwcGx5LiJ9XX0= -->

## Review progress

- Validated round: 3 (scope round 3)
- Repairs before round 2: "Corrected the trimmed source-name bound to 200 UTF-16 units. Added C3 naming README.md for custom .bin and glTF instructions, and linked D3 and Risks."
- Repairs before round 3: "Owner item 762 removed the prior-plan exception and its supporting requirements, tests and instructions. Normal protected moves apply."
