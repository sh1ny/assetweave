# Review

## Metadata

- **Round:** 2
- **Prior round:** 1. It found five Moderate items (M1–M5), each with a matching Required Change, plus three Suggestions (S1–S3).
- **Reviewer:** Claude (claude-opus-5-5), Specwright design review. This round only confirms the round-1 Required Changes; it is not a new scope review.
- **Review targets:** `openspec/changes/decision-mcp-tools/proposal.md`, `openspec/changes/decision-mcp-tools/specs/mcp-stdio/spec.md`, `openspec/changes/decision-mcp-tools/design.md`
- **Files examined:**
  - Change: `review.md` (round 1), `proposal.md`, `specs/mcp-stdio/spec.md`, `design.md`
  - Core source:
    - `packages/assetweave_core/lib/src/asset_weave.dart:40-119`
    - `packages/assetweave_core/lib/src/store/startup_wait.dart`
    - `packages/assetweave_core/lib/src/export/export_service.dart:60-339`
    - `packages/assetweave_core/lib/src/export/export_catalog.dart:105-144`
    - `packages/assetweave_core/lib/src/decisions/decision_inputs.dart`
  - Tests and fixtures:
    - `packages/assetweave_core/test/decision_process_test.dart:1-50`
    - `packages/assetweave_core/test/fixtures/export_process.dart`
    - `apps/assetweave_mcp/test/fixtures/capture_console.dart`
  - Project docs: `DESIGN.md:236-237,1922-1924,2414-2420`; `ROADMAP.md:312,675,680,811`

## Findings

### Critical

None.

### Moderate

None. All five round-1 Required Changes are confirmed:

- **M1 (one time source; ordered events): confirmed.**
  - **One time source in both processes.** Design Flow & state gaps 4 now gives both processes the same test time source, set to the same instant, for the mutation `clock` and for `exportWait`. Both are passed through the fixture console. `StartupWait(elapsed:, pause:)` is driven by logical time, not a `Stopwatch` or a real delay.
  - **The seams exist.** `AssetWeave.open` accepts both `clock` and `exportWait` (`asset_weave.dart:51-59,101-108`). The export deadline reads only `_wait.elapsed()` and `_wait.pause` (`startup_wait.dart:17-33`, `export_service.dart:290,317-325`), so logical time fully controls the lease deadline.
  - **This replaces the current fixtures' real time.** Today `capture_console.dart:27-33` passes only `clock`, and `export_process.dart:83` uses `StartupWait.real()`. The design explicitly replaces that real-time wait.
  - **One-winner ordering uses an event barrier, not a race.** The spec scenario ("one process submits its review after the other receives its commit result") and the design's sequence diagram order the two writes with a barrier, so the outcome no longer depends on the SQLite busy timeout. The concurrent-writer race stays in the existing core test (`decision_process_test.dart:16-39`).
  - **Pending case is deterministic.** It holds a real lease before the request and advances only the logical deadline. A refused lease maps to `pending` (`export_service.dart:198-202`), so the outcome does not depend on host speed.
  - **Real files, not inserted rows.** Backup recovery uses the shipped fault seam's real displaced bytes in a temporary game folder (`export_process.dart:50-55`). It does not insert ledger rows. The proposal uses a shared temporary library.
- **M2 (description wording): confirmed.**
  - D1 now names DESIGN Appendix B as the wording source.
  - It records `decisions_slot` → `Get current slot selection.` and gives the reason: M4 returns no clips or playback. The original wording is at `DESIGN.md:2414`.
  - It keeps `decisions_review` as listed and aligns `decisions_select` and `decisions_set_stage` to `ONLY after a specific reported human instruction`. Appendix B currently reads "specific human instruction" and "retained reported human instruction" (`DESIGN.md:2419-2420`).
  - The added requirement makes both rules normative: the phrase is required in every decision mutation description, and `decisions_slot` must not advertise clip playback.
- **M3 (argument fields; `rationale`): confirmed.**
  - The spec table lists required and optional fields for all seven tools, including optional `rationale` on the three decision mutations. This matches `DecisionInput` (`decision_inputs.dart:10-60`).
  - It gives the enum values, says decision revisions are positive, and says the export target revision starts at zero.
  - "Reserved" fields are now named: `channel`, `recordedBy` and `actor`. `rationale` is not among them.
  - "Retain the supplied rationale" checks that a rationale with surrounding whitespace is kept as supplied while only the instruction is trimmed.
- **M4 (export error order): confirmed.**
  - **Design D2.** It records the core's order for both export tools:
    - `export_retry`: authority comes before the slot ID shape and existence checks.
    - `export_set_target`: slot, then link, then target revision, then path safety.
  - **Retry order matches the source.** Retry checks `MISSING_AUTHORITY` and then the instruction's `INVALID_REQUEST` (`export_service.dart:232-245`) before `_catalog.slot` checks shape and existence (`export_service.dart:261`, `export_catalog.dart:112-133`).
  - **Target-edit order matches the source.** It runs slot, then link (`:76-83`), then `guardTarget` (`:85`), then `validateExportRelative` (`:86-88`). Only after that does the disconnected check return `SERVICE_UNAVAILABLE` (`:97-98`).
  - **Spec coverage.** The modified strict-contract scenario now states the retry exception. "Refuse unsafe, stale, or unavailable target edits" and "Check overwrite authority before resolving the slot" cover each precedence.
  - **Round-1 S2 is covered too:** the instruction-without-overwrite case, the missing link, and the disconnected folder.
- **M5 (omitted clear fields): confirmed.**
  - Design Flow & state gaps 1 requires `containsKey` before reading the nullable `nextCandidateId`, `stage` and `relativePath`. Only an explicit `null` clears a value or restores the default.
  - The spec adds "Reject an omitted clear field". It expects `INVALID_REQUEST` at the omitted field, with selection, stage, target, watermark and game files unchanged.
  - The table states that `string or null` does not accept an omitted required field.

The round-1 Suggestions have also been taken up:
- **S1:** The proposal's Impact section now carries the ROADMAP MCP-5 correction.
- **S3:** "Return a pending export as data" was added.

The added negative cases keep the core's existing outcomes. Each precedence the spec states matches the cited source order.

### Suggestions

- **S1.** D1 changes the Appendix B description text, but nothing in the change says to update `DESIGN.md:2414,2419-2420` or the ROADMAP row that says "descriptions as in the prototype" (`ROADMAP.md:312`). Add both to the proposal's Impact section so the docs agree with the shipped descriptions after apply.
- **S2.** The phrase "same test time source" in design Flow & state gaps 4 could be read as one shared clock across processes. It can't be: each process has its own logical source, and they start at the same instant. Saying so would stop an implementer from trying to share state between processes. Barriers order the events, not elapsed time.

## Verdict

All five round-1 Required Changes are present in the revised proposal, spec and design, and each matches the tracked source. The test plan meets the requested Windows test properties:
- One logical time source per process, started at the same instant, drives both the mutation clock and the export lease deadline.
- Barriers order the cross-process events.
- Tests use temporary libraries and game folders.
- Faults come from the existing fixture seams, not from prose.

VERDICT: APPROVE_WITH_CHANGES
CHANGES_APPLIED: yes

## Required Changes

None. All prior Required Changes (M1–M5) are confirmed.

## Rebuttals

None. The revision adopted every round-1 Required Change, and no finding was disputed.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Miwic2NvcGVfcm91bmQiOjIsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IkRvY3VtZW50ZWQgYWxsIHNldmVuIHdpcmUgZmllbGQgbGlzdHMgYW5kIGRlc2NyaXB0aW9ucywgZXhwbGljaXQgbnVsbCBoYW5kbGluZywgY29yZSBleHBvcnQgZXJyb3IgcHJlY2VkZW5jZSwgVGltZSBhbmQgbGVhc2UgaW5qZWN0aW9uLCBvcmRlcmVkIHN0YWxlLXJldmlzaW9uIHBhcml0eSwgYW5kIHBlbmRpbmctZXhwb3J0IGV2aWRlbmNlLiJ9XX0= -->

## Review progress

- Validated round: 2 (scope round 2)
- Repairs before round 2: "Documented all seven wire field lists and descriptions, explicit null handling, core export error precedence, Time and lease injection, ordered stale-revision parity, and pending-export evidence."
