# Export tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Decision results | Return the audit reference for a committed selection write | `apps/assetweave_app/test/core_host_test.dart` | relays decision state history and conflicts through the isolate | green |
| Decision results | Page decision history across changes and reopen | `packages/assetweave_core/test/decisions_test.dart` | pages each decision history across revisions and reopen | green |
| Decision results | Reject an invalid history request | `packages/assetweave_core/test/decisions_test.dart` | binds history cursors to parent kind and limit | green |
| Decision results | Return an export outcome without undoing selection | `packages/assetweave_core/test/export_test.dart` | returns a failed export with the durable selection audit | green |
| Decision results | Keep a decision durable while waiting to export | `packages/assetweave_core/test/export_process_test.dart` | commits selection before the slot lease deadline | green |
| Targets | Resolve and edit a safe target | `packages/assetweave_core/test/export_targets_test.dart` | reads a default hint and changes and resets guarded targets | green |
| Targets | Reserve a format-aware default | `packages/assetweave_core/test/export_targets_test.dart` | reserves default formats and suffixes at revision one | green |
| Targets | Freeze a default stem and follow the format | `packages/assetweave_core/test/export_targets_test.dart` | keeps the stem and moves unmodified bytes on format change | green |
| Targets | Do not silently move a frozen stem on a format collision | `packages/assetweave_core/test/export_targets_test.dart` | refuses a format collision without changing files or stem | green |
| Targets | Resolve an empty or reserved slug | `packages/assetweave_core/test/export_targets_test.dart` | derives safe paths from empty and reserved slugs | green |
| Targets | Resolve the default sequence folder | `packages/assetweave_core/test/export_targets_test.dart` | places default sequence frames in ordinal order | green |
| Targets | Refuse unsafe or stale targets | `packages/assetweave_core/test/export_targets_test.dart` | refuses unsafe paths and stale target revisions | green |
| Targets | Refuse overlap across case, sequence folders, and nested links | `packages/assetweave_core/test/export_targets_test.dart` | refuses nested case and sequence ownership collisions | green |
| Targets | Refuse a short-name alias of another slot's path | `packages/assetweave_core/test/export_targets_test.dart` | refuses a canonicalized short path alias | green (conditional on short names) |
| Targets | Keep a moved target reserved until cleanup | `packages/assetweave_core/test/export_targets_test.dart` | releases old paths only after their owner cleans them up | green |
| Publish | Select then reselect with a new original | `packages/assetweave_core/test/export_test.dart` | publishes and atomically replaces exact originals and audits hashes | green |
| Publish | Replace a longer sequence with a shorter one | `packages/assetweave_core/test/export_test.dart` | shrinks the sequence without touching sidecars | green |
| Publish | Serialize two selection writes across processes | `packages/assetweave_core/test/export_process_test.dart` | serializes exports and publishes the latest committed selection | green |
| Publish | Report an unavailable destination or source | `packages/assetweave_core/test/export_test.dart` | distinguishes an absent link from unreachable folders and damaged originals | green |
| Publish | Do not fall back from guarded replacement | `packages/assetweave_core/test/export_test.dart` | refuses to replace a file held open for writing | green |
| Publish | Preserve an existing file on an unsupported volume | `packages/assetweave_core/test/export_test.dart` | refuses unsupported replacement before writing intent | green |
| Preserve | Block an edit and authorize a retry | `packages/assetweave_core/test/export_test.dart` | blocks edited bytes and rechecks overwrite authority | green |
| Preserve | Read a preview without adopting the game file | `apps/assetweave_app/test/export_host_test.dart` | reads blocked bytes through the app isolate without catalog writes | green |
| Preserve | Refuse stale preview consent | `packages/assetweave_core/test/export_test.dart` | does not replace a second edit using a stale preview | green |
| Preserve | Preserve the file actually displaced by a competing rename | `packages/assetweave_core/test/export_process_test.dart` | preserves a competing rename at the native call boundary | green |
| Preserve | Clear while game files are edited | `packages/assetweave_core/test/export_test.dart` | keeps edited files under both clear policies | green |
| Preserve | Reuse an unchanged kept file | `packages/assetweave_core/test/export_test.dart` | uses kept owned hashes when selecting again | green |
| Recover | Retry after an interrupted export of an older selection | `packages/assetweave_core/test/export_process_test.dart` | resumes after a dead writer without deleting unrelated temp files | green |
| Recover | Recover a verified backup left just after replacement | `packages/assetweave_core/test/export_process_test.dart` | removes a proven redundant backup after process death | green |
| Recover | Keep an unrestored edit visible on retry | `packages/assetweave_core/test/export_process_test.dart` | keeps unresolved recovery paths visible across retry | green |
| Recover | Preserve the backup after a partial replacement fails | `packages/assetweave_core/test/export_process_test.dart` | reports a partial native replacement and retains recovery bytes | green |
| Recover | Refuse publication after another process selects with a backup outstanding | `packages/assetweave_core/test/export_process_test.dart` | commits a new selection but blocks publication until backup resolution | green |
| Recover | Retry a failed sequence replacement | `packages/assetweave_core/test/export_test.dart` | retries after release of a locked frame and trims stale frames | green |
| Recover | Retry a missing or edited file | `packages/assetweave_core/test/export_test.dart` | restores a deleted target and refuses an unapproved edit | green |
| Recover | Clear an obsolete block when a game edit is reverted | `packages/assetweave_core/test/export_test.dart` | records up-to-date and clears attention after a verified revert | green |
| Recover | Confirm an already-exported original for a new selection decision | `packages/assetweave_core/test/export_process_test.dart` | confirms the same bytes for the latest selection audit once | green |
| Recover | Change the target or game root | `packages/assetweave_core/test/export_targets_test.dart` | cleans up paths within the same folder and leaves a former folder alone | green |
| Recover | Lock contention leaves no false failure | `packages/assetweave_core/test/export_process_test.dart` | commits selection before the slot lease deadline | green |
| Recover | Treat a held game-link lease as pending | `packages/assetweave_core/test/export_process_test.dart` | returns pending when the exclusive link lease remains held | green |
| Status | Show a completed export and an explicit clear | `apps/assetweave_app/test/export_host_test.dart` | returns the written path and retained paths through the app isolate | green |
| Status | Hide recovery bookkeeping from slot status | `packages/assetweave_core/test/export_process_test.dart` | hides the newest recovery bookkeeping row during retry | green |
| Status | Distinguish stale outcomes and a missing link | `packages/assetweave_core/test/export_test.dart` | classifies current status by plan epoch and selection audit | green |
| Status | Preserve current status when a target edit does not move the file | `packages/assetweave_core/test/export_targets_test.dart` | stays current after changing target mode at the same path | green |
| Status | Count current failures when the game folder is unreachable | `packages/assetweave_core/test/export_process_test.dart` | keeps an unreachable backup and current selection in attention | green |
| Summaries | Count attention beyond the visible asset page | `apps/assetweave_app/test/export_host_test.dart` | summarizes visible assets and computes attention for the whole project | green |
| Summaries | Refuse an invalid summary scope | `apps/assetweave_app/test/export_host_test.dart` | rejects summary inputs outside the page and project scope | green |
| Visible slot status | Read a visible slot page in one snapshot | `apps/assetweave_app/test/export_host_test.dart` | reads only requested slot states with a common watermark | green |
| Visible slot status | Reject invalid visible slot scope | `apps/assetweave_app/test/export_host_test.dart` | rejects oversized duplicate missing and foreign slots | green |
| Proposed target | Show a format-aware unreserved default | `apps/assetweave_app/test/export_host_test.dart` | hints target formats without claiming a path or requiring a link | green |
| Proposed target | Mark a hint that needs the eventual slot ID | `apps/assetweave_app/test/export_host_test.dart` | hints ID-dependent and Windows-reserved default names | green |
| Proposed target | Reject an invalid hint request | `apps/assetweave_app/test/export_host_test.dart` | rejects missing assets and invalid prospective slot inputs without writing | green |
| Upgrade | Open a library with a stored selection | `packages/assetweave_core/test/export_migration_test.dart` | preserves a v5 selection and audit on upgrade | green |
| Upgrade | Reject absent or rewritten ledger data | `packages/assetweave_core/test/export_migration_test.dart` | rejects missing schema and immutable row rewrites | green |
| Clear policy | Set and retain the clear policy | `packages/assetweave_core/test/export_migration_test.dart` | updates clear policy once and preserves it across save and reopen | green |
| Clear policy | Refuse a stale policy edit | `packages/assetweave_core/test/export_migration_test.dart` | rejects a stale clear policy without writing | green |
| Clear policy | Do not change the clear policy during export | `packages/assetweave_core/test/export_process_test.dart` | refuses a policy change while another process clears files | green |
| Link ownership | Relink without adopting previous exports | `packages/assetweave_core/test/export_targets_test.dart` | does not adopt files across game-folder epochs | green |
| Link ownership | Do not redirect a running export | `packages/assetweave_core/test/export_process_test.dart` | blocks a link destination edit under another process's shared lease | green |
| Link ownership | Release former claims as part of a relink | `packages/assetweave_core/test/export_process_test.dart` | releases retired claims even for interrupted owners | green |
| Link ownership | Do not revive ownership when a link returns | `packages/assetweave_core/test/export_targets_test.dart` | does not delete identical files another slot owns on return | green |

## 1. Export catalog and registry contract

- [x] 1.1 Add the four migration and registry cases from the test map; run `dart test test/export_migration_test.dart` from `packages/assetweave_core` and verify the missing migration or policy contract fails first.
- [x] 1.2 Record ADR-031 and C5 in DESIGN, including lease order and the §9.6 inventory. Update DESIGN §§3–4, 6 and 10 for ownership, limits, and schema. Verify ADR-031 is indexed and covers the ordering used by the registry and export module.
- [x] 1.3 Add migration 0006, extend the schema probe, write the insert-only journal and ledger protections, and add audited clear policy, folder epochs, claim retirement and the registry lease. Re-run the migration and game-project registry tests, plus the existing tests of affected migration and workspace metadata contracts. Mark the passing rows green.

## 2. Guarded publication, targets and recovery

- [x] 2.1 Write the new core export, target and process tests in the map. Use the actual filesystem and independent processes for path, sharing, and ordering cases, and use the adapter seam for deterministic native faults. Confirm the named tests fail before implementing their export behavior.
- [x] 2.2 Implement plan resolution, transactional claims and the indexed classifier; publish verified originals under both leases; keep consent, backup, rollback and clear behavior in the same writer. Wire the async post-commit decision handoff. Re-run `export_test.dart`, `export_targets_test.dart`, `export_process_test.dart` and the existing decision tests. Mark the passing rows green.
- [x] 2.3 Carry C1–C3 to the decision and export specs, and C4 to `AssetWeave.readModifiedExportPreview`. Update DESIGN §§5.4, 12, 18.2 and 20 and the ROADMAP export ownership rows. Verify the requirements remain present and `openspec validate godot-export --strict` passes.

## 3. Desktop contract and integration

- [x] 3.1 Write the desktop isolate cases in `export_host_test.dart`, including startup recovery, both grouped reads and proposed-target hints. Run `flutter test --no-pub test/export_host_test.dart` from `apps/assetweave_app` and observe the missing service contracts first.
- [x] 3.2 Implement the typed command family extensions, bounded grouped reads, proposed-target hint, and startup reconciliation. Carry C6 into both grouped status requirements. Record the new reads and their limits in DESIGN §§6.1, 18.2 and 20.1. Re-run the focused desktop tests and existing core host tests. Mark the passing rows green.
- [x] 3.3 Verify the affected Dart packages with scoped analysis, the shipped formatter check on touched Dart files, the existing affected decision and workspace metadata tests, and `openspec validate --all --strict`. Check the test map covers every delta scenario.

## 4. Keep clear policy stable during export

- [x] 4.1 Under a shared link lease, reject an actual clear-policy change while allowing a current-revision no-op. Use a Windows process barrier before file removal. Cover a stale identical save in the registry test. Record the lock in DESIGN ADR-031 and §9.6, rerun the process and registry regressions, and mark the new scenario green.

## Workflow follow-up

- Run Claude pre-ship review. Open the PR as KintsugiBot and request Codex and KintsugiReview as sh1ny. Watch code CI and reviews, then sync and archive on the PR branch after strict validation. Recheck the migration number against main. Leave merging to the owner.
