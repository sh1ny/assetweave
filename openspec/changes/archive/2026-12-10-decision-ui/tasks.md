# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Artwork decisions → Newest-first history | Continue from the newest decisions after another write | `packages/assetweave_core/test/decisions_test.dart` | continues all newest-first histories across writes and reopen | green |
| Artwork decisions → Newest-first history | Refuse a cursor from the opposite order | `packages/assetweave_core/test/decisions_test.dart` | rejects history cursors from the opposite order | green |
| Artwork decisions → Stage suggestions | Suggest distinct recent stages across assets | `packages/assetweave_core/test/decisions_test.dart` | suggests bounded distinct recent stages across assets | green |
| Artwork decisions → Stage suggestions | No suggestion before any stage is set | `packages/assetweave_core/test/decisions_test.dart` | returns no suggestions for an empty stage history | green |
| Asset-slot catalog → Overview window | Count records beyond the loaded page and resolve a hidden selection | `packages/assetweave_core/test/catalog_overview_test.dart` | counts beyond the loaded page and includes hidden selections | green |
| Asset-slot catalog → Overview window | Reject an invalid overview window without returning partial counts | `packages/assetweave_core/test/catalog_overview_test.dart` | refuses out-of-scope and oversized overview windows | green |
| Desktop workbench → Project and asset browse | Open a populated project and an asset | `apps/assetweave_app/test/decision_export_workbench_test.dart` | opens project and asset overviews with current export and artwork | green |
| Desktop workbench → Project and asset browse | Distinguish an empty overview from a failed read | `apps/assetweave_app/test/decision_catalog_workbench_test.dart` | distinguishes loading empty and failed overviews | green |
| Desktop workbench → Project and asset browse | Keep overview rows when a summary fails | `apps/assetweave_app/test/decision_export_workbench_test.dart` | preserves navigation when grouped catalog or export summary fails | green |
| Desktop workbench → Create assets and slots | Create and focus the new record | `apps/assetweave_app/test/decision_catalog_workbench_test.dart` | creates and focuses both kinds of child outside the loaded page | green |
| Desktop workbench → Create assets and slots | Fix an invalid, duplicate, or failed create | `apps/assetweave_app/test/decision_catalog_workbench_test.dart` | keeps invalid and duplicate drafts and opens the existing slot | green |
| Desktop workbench → Create assets and slots | Recover from an unknown create outcome | `apps/assetweave_app/test/decision_catalog_workbench_test.dart` | refreshes an unknown create before another explicit submit | green |
| Desktop workbench → Review workspace | Navigate alternatives and return to the same grid | `apps/assetweave_app/test/media_workbench_test.dart` | pages the filmstrip and restores the filtered grid without deciding | green |
| Desktop workbench → Review workspace | Keep viewing after a placement no longer matches | `apps/assetweave_app/test/media_workbench_test.dart` | keeps the stage but refuses decisions for a placement outside scope | green |
| Desktop workbench → Review and select | Select a candidate and undo that choice | `apps/assetweave_app/test/decision_workbench_test.dart` | selects rejected artwork and records Undo to the prior or empty slot | green |
| Desktop workbench → Review and select | Refuse to overwrite a newer selection from Undo | `apps/assetweave_app/test/decision_workbench_test.dart` | refuses stale Undo after an external selection | green |
| Desktop workbench → Review and select | Keep keyboard review separate from writing a reason | `apps/assetweave_app/test/decision_workbench_test.dart` | gates decision shortcuts while typing and in modal focus | green |
| Desktop workbench → Selected rejection | Choose a disposition for the selected candidate | `apps/assetweave_app/test/decision_workbench_test.dart` | records keep clear and replace only after a disposition choice | green |
| Desktop workbench → Selected rejection | Cancel or reject when no other candidate exists | `apps/assetweave_app/test/decision_workbench_test.dart` | does not reject on cancel and disables replace with no other candidate | green |
| Desktop workbench → Decision drafts | Keep or discard a draft after a competing write | `apps/assetweave_app/test/decision_workbench_test.dart` | keeps conflicts scoped and retries only after an explicit choice | green |
| Desktop workbench → Decision drafts | Save after returning to an unchanged draft | `apps/assetweave_app/test/decision_workbench_test.dart` | restores draft rationale after navigating and retains a failed save | green |
| Desktop workbench → Stage and history | Record stage and open its audit entry | `apps/assetweave_app/test/decision_workbench_test.dart` | sets and clears stage then expands its audit record | green |
| Desktop workbench → Stage and history | Notice a reported decision without losing a draft | `apps/assetweave_app/test/decision_workbench_test.dart` | announces current reported decisions and bridges a multi-page history gap | green |
| Desktop workbench → Stage and history | Report a failed history page | `apps/assetweave_app/test/decision_workbench_test.dart` | preserves history and its draft on read failure and retries on request | green |
| Desktop workbench → Export feedback | Follow an export or a clear | `apps/assetweave_app/test/decision_export_workbench_test.dart` | distinguishes active pending written cleared and disconnected export states | green |
| Desktop workbench → Export feedback | Retry a failed export without repeating Select | `apps/assetweave_app/test/decision_export_workbench_test.dart` | retries failed export without a decision and drops obsolete results | green |
| Desktop workbench → Edited game file | Review the two images and confirm overwrite | `apps/assetweave_app/test/decision_export_workbench_test.dart` | prompts only on direct Select and overwrites only with preview consent | green |
| Desktop workbench → Edited game file | Dismiss or encounter a superseded preview | `apps/assetweave_app/test/decision_export_workbench_test.dart` | keeps the game file on dismiss or stale consent | green |
| Desktop workbench → Edited game file | Dismiss or encounter a superseded preview | `apps/assetweave_app/test/decision_export_workbench_test.dart` | keeps a reported block passive and refuses consent without an image | green |
| Desktop workbench → Edited game file | Keep other blocked actions non-modal | `apps/assetweave_app/test/decision_export_workbench_test.dart` | leaves blocked replace Undo and retry as passive warnings | green |
| Desktop workbench → Export target | Save a custom target and return to default | `apps/assetweave_app/test/decision_export_workbench_test.dart` | shows the new slot hint and changes then resets the target | green |
| Desktop workbench → Export target | Refuse a conflicting or unsafe target | `apps/assetweave_app/test/decision_export_workbench_test.dart` | preserves the path draft on overlap traversal and stale revision | green |

## 1. Core overview and decision reads

- [x] 1.1 Add the six core tests in the map and confirm their red results. Cover two or more pages, an older ascending cursor, a fresh read after an intervening write, distinct stages across assets, shown versus hidden counts, preview order and limits, wrong parents, and no change to the watermark. Run `dart test test/decisions_test.dart test/catalog_overview_test.dart` from `packages/assetweave_core`.
- [x] 1.2 Implement opt-in history ordering, bounded stage suggestions, and typed grouped catalog overview reads in one snapshot per request. Reuse indexed reads and keep artwork bytes out of summaries. Verify C1 and C6 at their delta requirements and mark the core tests green only after the group command passes.

## 2. Project and asset pages and creation forms

- [x] 2.1 Write failing tests in `decision_catalog_workbench_test.dart` for project and asset rows, retained asset artwork, grouped catalog failure, and both forms. Exercise the loaded-page boundary and a host loss with an unknown outcome. Port the tree count assertion in `media_workbench_test.dart` to the new source, including while a slot is open. Run the new catalog workbench test and the scoped tree-count test before implementation.
- [x] 2.2 Route typed catalog reads and guarded edits and inserts through the app host. Replace the placeholder project panels with the approved content and inspector, implement tree and content actions, preserve the existing asset artwork pane below Slots, and support project and asset notes edits with observed revisions. Keep asset overview counts current while its slots, viewer or capture draft are open. Delete the old tree-count read so both views use the same snapshot. Verify C2, C5 and the catalog part of C8 at their delta requirements. Run `decision_catalog_workbench_test.dart`, `workbench_test.dart`, `capture_workbench_test.dart`, `media_workbench_test.dart` and affected `core_host_test.dart` tests with Flutter.

## 3. Candidate review and selection

- [x] 3.1 Add failing cases for filmstrip and viewer navigation, placement mismatch, review shortcuts and rationale, stale and first-selection Undo, and the selected-rejection choices from the map. Assert resulting revisions, no writes on navigation or dismiss, focus, and slot selection. Run the affected tests in `media_workbench_test.dart` and `decision_workbench_test.dart` before implementation.
- [x] 3.2 Extend the current media viewer rather than replacing it. Add the state cells, IDs, badges, filmstrip and decision bar; preserve the grid's filters, sizes and anchor and keep decisions out of artwork-only scope. Route review, immediate Select, Undo and rejection through typed revision-guarded commands. Verify C3, then run the mapped media and decision tests and their host callers.

## 4. Decision drafts, stage, and history

- [x] 4.1 Add failing cases in `decision_workbench_test.dart` for draft scope and explicit conflict choices, stage and audit details, reported instructions and announcements, failed history reads and repeated gaps across pages. Use a single test clock and event barriers. Run the new cases before implementation.
- [x] 4.2 Implement the Decisions and stage inspectors, stage suggestions, typed history paging, audit detail and reported decision arrivals. Keep the written revision separate from navigating and use the explicit conflict actions. Verify C7 at its delta requirement and run `decision_workbench_test.dart` and the affected media and host tests.

## 5. Godot export feedback and target editor

- [x] 5.1 Verify A1 and A2 against the pinned `godot-export` specs and merged typed host, including grouped asset and slot statuses, project attention count, consent token, current target or attempt identity, and change discovery. Verify A3 against the actual core source for an uncreated slot's default hint. Record the merged commit and supported operations. If a required interface is missing, ask the coordinator before building that UI. Do not invent an export API or call a single-slot operation once per row.
  - Verified against `5afc7d92` (PR #32): `ReadProjectExportSummary` returns project attention and per-asset counts; `ReadSlotExportStatuses` batches up to 50 slots per project. `ReadDefaultExportTargetHint` requires no slot ID. `ReadSlotExportTarget`, `SetSlotExportTarget`, `ReadModifiedExportPreview`, and `RetryExport` expose guarded target and overwrite operations. The core binds confirmations to the selection, plan, attempt and file stamps. Export outcomes advance the audited `ChangeWatcher` watermark.
- [x] 5.2 Add failing tests from `decision_export_workbench_test.dart` for grouped overview status, path hints, target edits, each export feedback state, retry, modal focus and consent scope. Use temporary linked folders and deterministic host or filesystem barriers. Run the mapped file on the merged export base before implementing.
- [x] 5.3 Connect the typed export operations to the overview, selection and viewer UI, slot details, tree and status bar. Match displayed status to the current selection and target, keep preview bytes scoped to the dialog, and write only on explicit overwrite consent. Confirm C4 and the export part of C8 at their delta requirements. Run `decision_export_workbench_test.dart` and the affected workbench, decision and export host tests; mark the complete overview, create and export scenarios green.

## 6. Check the Windows workbench

- [x] 6.1 Verify the populated and empty project, new child, review, rejection and edited-file states in dark and light, including the compact review layout. Use a temporary library and game folder. Capture screenshots for the PR. Run the scoped formatting and analyzer checks and `openspec validate --all --strict`; record any Windows build or smoke check deferred to CI under the gaming and single-heavy-job rules.
  - Built the Windows debug runner and ran `AssetWeave.exe --smoke` (exit 0). Both Windows widget-rendered visual scenarios passed using temporary linked libraries and covered all seven states per theme, including the closed inspector at 1024 × 720 and two readable edited-file previews. See `docs/design/decisions/verification/`.

## Workflow follow-up

- Run Claude pre-ship review before shipping. Open the PR as KintsugiBot, close issues #28 and #29 in the PR body, and request Codex and KintsugiReview as sh1ny. Watch for the first CI failure and resolve actionable feedback. Archive on the PR branch after code CI passes, then validate the archive and check current main. Leave merging to the owner.
- The Darksail hand check runs at M4 close, after the separate compare, game-size, Godot export and MCP changes are available.
