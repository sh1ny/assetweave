# Review

## Metadata

- **Round:** 2 (FULL design confirmation, M1 and M2 only)
- **Prior round:** 1, `APPROVE_WITH_CHANGES` with `CHANGES_APPLIED: no`
- **Reviewer:** Claude (claude-opus-5-6)
- **Reviewed files:**
  - `openspec/changes/model-file-names/review.md`
  - `openspec/changes/model-file-names/design.md`: Resource Bounds, C3, and the C3 references in D3 and Risks
  - `README.md:36-38`
  - `packages/assetweave_core/lib/src/capture/capture_input.dart:260-268,489-495`
- **Method:** Reading only. No builds, tests or analysis commands were run. I relied on the supplied `git ls-files --stage` result for tracked-file status.

## Findings

### Critical (blocking)

None.

### Moderate

None open. Both round 1 findings are resolved.

- **M1: resolved.** `design.md:133` now gives the source-name bound as 200 UTF-16 units after trimming and cites `capture/capture_input.dart:260-268,489-495`. The code matches: `_label` calls `_requiredText`, which trims the name and rejects anything longer than 200 units.
- **M2: resolved.** `design.md:71` adds C3.
  - **Content:** It covers setting the exact custom `.bin` target before selecting again, and supplying external glTF buffers and textures separately. It also states that a successful move otherwise removes the unchanged old file.
  - **Destination:** It names `README.md` as the documentation file, beside Select, and that text exists at `README.md:36-38`. It has exactly one destination entry, in the required spec-reference form.
  - **References:** D3 (`design.md:52`) and Risks (`design.md:151`) both point to C3.

### Suggestions

None new. The round 1 suggestions remain nonblocking and were not re-reviewed.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

This confirms the design only. D1 through D3 still need owner approval before any build.

## Required Changes

Both round 1 required changes are satisfied. No blockers remain.

1. Correct the source-name bound and its citation: applied.
2. Add one carried constraint for the user instructions, with one destination and references from D3 and Risks: applied.

CHANGES_APPLIED: yes

## Rebuttals

None.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Miwic2NvcGVfcm91bmQiOjIsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IkNvcnJlY3RlZCB0aGUgdHJpbW1lZCBzb3VyY2UtbmFtZSBib3VuZCB0byAyMDAgVVRGLTE2IHVuaXRzLiBBZGRlZCBDMyBuYW1pbmcgUkVBRE1FLm1kIGZvciBjdXN0b20gLmJpbiBhbmQgZ2xURiBpbnN0cnVjdGlvbnMsIGFuZCBsaW5rZWQgRDMgYW5kIFJpc2tzLiJ9XX0= -->

## Review progress

- Validated round: 2 (scope round 2)
- Repairs before round 2: "Corrected the trimmed source-name bound to 200 UTF-16 units. Added C3 naming README.md for custom .bin and glTF instructions, and linked D3 and Risks."
