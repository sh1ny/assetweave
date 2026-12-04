# Review

## Metadata

- **Round:** 3
- **Prior round:** Round 2 returned APPROVE_WITH_CHANGES with 1 required edit: enable the `avoid_print` lint in the root `analysis_options.yaml`, which is the lint half of DESIGN.md §18.1.
- **Reviewer:** fresh-context agent (Claude Code, claude-opus-5-5)
- **Reviewed:** `openspec/changes/mcp-stdio-skeleton/review.md` (round 2 result) and `openspec/changes/mcp-stdio-skeleton/design.md:182-195` (Flow & State Gaps). Tracked sources: `analysis_options.yaml:1-7` and `.github/workflows/windows.yml:46`. This round only confirms the round-2 required change, so it did not re-review other content.

The round-2 required change is present at `design.md:185`: "Enable `avoid_print` in the root `analysis_options.yaml`. Windows CI runs `dart analyze --fatal-infos`, so a stray `print` fails analysis even in paths the stdout protocol tests do not exercise."

It differs from the requested text in two ways, and neither matters:

- It is a separate bullet placed right after `design.md:184` instead of text appended to that bullet.
- It leaves out the sentence about this being the lint half of §18.1. The bullet still commits to the same lint and the same place for it, and the CI gate it relies on still matches `windows.yml:46` (`mise exec -- dart analyze --fatal-infos`).

`analysis_options.yaml` has not been changed yet. That is correct, because planning must not edit implementation files before this gate. Enabling the lint is now an apply step with exactly one place to go: the root `analysis_options.yaml`.

## Findings

### Critical (blocking)

None.

### Moderate

None.

### Suggestions

None.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **`design.md:184`** (first Flow & State Gaps bullet): append "Enable the `avoid_print` lint in the root `analysis_options.yaml` so that `dart analyze --fatal-infos` in Windows CI rejects `print` anywhere in the workspace. This is the lint half of DESIGN.md §18.1; the stdout-only protocol test is the other half." This is present as `design.md:185`, a separate bullet with the same substance.

CHANGES_APPLIED: yes

## Rebuttals

Round 2, Moderate 1 (`print` lint not carried): fixed at `design.md:185`.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Mywic2NvcGVfcm91bmQiOjMsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IkNsYXJpZmllZCBzaGFyZWQgdmFsaWRhdGlvbiBhbmQgdGVzdHM7IHJlY29yZGVkIG93bmVyLWFwcHJvdmVkIEVPRiBkcmFpbiwgc3RhcnR1cCBiYW5uZXIsIHdpcmUgaXNzdWUgcGF0aCwgZml4ZWQgZGlhZ25vc3RpY3MsIGFuZCAtLXZlcnNpb24gYm91bmRhcnkuIn0seyJyb3VuZCI6MywicmVwYWlycyI6IkFkZGVkIHRoZSByZXF1aXJlZCBhdm9pZF9wcmludCBsaW50IHRvIHRoZSBpbXBsZW1lbnRhdGlvbiBkZXNpZ247IG5vIGJlaGF2aW9yLCBjb250cmFjdCwgb3Igc2NvcGUgY2hhbmdlLiJ9XX0= -->

## Review progress

- Validated round: 3 (scope round 3)
- Repairs before round 2: "Clarified shared validation and tests; recorded owner-approved EOF drain, startup banner, wire issue path, fixed diagnostics, and --version boundary."
- Repairs before round 3: "Added the required avoid_print lint to the implementation design; no behavior, contract, or scope change."
