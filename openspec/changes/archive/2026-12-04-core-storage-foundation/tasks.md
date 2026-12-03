# Tasks

## Test map

| Requirement | Scenario | Test file under `packages/assetweave_core/test/` | Test name | State |
|---|---|---|---|---|
| Resolve the library path | Overrides and fallback | `library_test.dart` | `resolves explicit, environment, pointer and default in order` | green |
| Resolve the library path | Unreadable or invalid pointer | `library_test.dart` | `rejects invalid or unreadable pointers without opening the default` | green |
| Resolve the library path | Explicit or environment path is relative | `library_test.dart` | `rejects relative explicit and environment paths` | green |
| Open a compatible catalog | Bootstrap and reopen | `library_test.dart` | `bootstraps and reopens a WAL catalog` | green |
| Open a compatible catalog | Recover an interrupted first open | `library_test.dart` | `migrates an empty version-zero catalog`, `recovers a catalog snapshot taken during its first migration` | green |
| Open a compatible catalog | Empty catalog beside existing content | `library_test.dart` | `refuses an empty catalog beside existing content` | green |
| Open a compatible catalog | Catalog missing beside existing files | `library_test.dart` | `refuses occupied directories without creating a catalog` | green |
| Open a compatible catalog | Existing catalog cannot be used | `library_test.dart` | `rejects unsupported catalogs without writing to them` | green |
| Commit an audited mutation | Audit and revision commit together | `mutation_test.dart` | `commits each project revision with its audit event and watermark` | green |
| Commit an audited mutation | Failure rolls back the transaction | `mutation_test.dart` | `rolls back a project write when audit insertion fails` | green |
| Commit an audited mutation | Records and history cannot be purged | `mutation_test.dart` | `SQLite refuses deletion or rewrite of saved history` | green |
| Return a bounded error envelope | Encode a validation error | `library_test.dart` | `serializes only the validation error fields` | green |
| Return a bounded error envelope | Hide internal error details | `mutation_test.dart` | `rolls back a project write when audit insertion fails` | green |
| Return a bounded error envelope | Hide internal error details | `library_test.dart` | `redacts an unexpected failure to load SQLite` | green |
| Return a bounded error envelope | Write lock is unavailable | `mutation_test.dart` | `reports contention without consuming an audit ID` | green |
| Create and read projects | Create and get by ID | `mutation_test.dart` | `creates distinct projects with the same trimmed name` | green |
| Create and read projects | Invalid project input | `mutation_test.dart` | `rejects invalid names, notes and unknown keys` | green |
| Create and read projects | Missing project read | `pagination_test.dart` | `returns not found for a missing project or its history` | green |
| Update projects at the expected revision | Apply a partial or unchanged update | `mutation_test.dart` | `preserves omitted fields and records unchanged updates` | green |
| Update projects at the expected revision | Reject a stale revision | `mutation_test.dart` | `returns the full current row when a writer is stale` | green |
| Update projects at the expected revision | Reject an update to a missing project | `mutation_test.dart` | `returns a null current record for an update to a missing project` | green |
| Update projects at the expected revision | Validate before checking the revision | `mutation_test.dart` | `validates an update before checking the revision` | green |
| Page through projects and project history | Read a bounded page | `pagination_test.dart` | `paginates duplicate names using IDs to break ties` | green |
| Page through projects and project history | Read immutable history during writes | `pagination_test.dart` | `continues history after another connection appends a revision` | green |
| Page through projects and project history | Reject an invalid page limit | `pagination_test.dart` | `rejects limits outside the integer range` | green |
| Page through projects and project history | Reject a malformed or mismatched cursor | `pagination_test.dart` | `rejects malformed, oversized and mismatched cursors` | green |
| Continue paging across writes | Resume after restarting and inserting a row | `pagination_test.dart` | `uses the old cursor after reopening and another writer inserts` | green |
| Continue paging across writes | Rename across the cursor position | `pagination_test.dart` | `skips or repeats renamed projects only when they cross the cursor` | green |

## 1. Library open and migration

- [x] 1.1 Record ADR-025 and the opening rules in DESIGN. Check that the migration source path, absolute-path rule, non-empty-folder refusal, and existing-content exception match the reviewed design.
- [x] 1.2 Write `library_test.dart` first and run it to confirm that the new core interface is missing.
- [x] 1.3 Add library resolution, migration and the error envelope (C1, C4, C5, C6, C8). Run `dart test test/library_test.dart` from `packages/assetweave_core` and mark its test map rows green.

## 2. Audited project writes

- [x] 2.1 Write `mutation_test.dart` first and run it to confirm that the new project interface is missing.
- [x] 2.2 Add the atomic mutation engine and project create, get and update operations. Keep history and capture the search backfill constraint (C2, C7). Run `dart test test/mutation_test.dart` from `packages/assetweave_core` and mark its test map rows green.

## 3. Project paging and history

- [x] 3.1 Write `pagination_test.dart` first and run it to confirm that the new list and history operations are missing.
- [x] 3.2 Implement project and history paging with query-bound keysets (C3). Run `dart test test/pagination_test.dart` from `packages/assetweave_core` and mark its test map rows green.

## 4. Scoped design review fixes

- [x] 4.1 Record ADR-026 and document shipped schema upgrades and `REPLACE` protection in the migration comment and DESIGN §10 (C5, C9).
- [x] 4.2 Run the SQLite load failure test before mapping unexpected open failures; confirm that the original exception escapes.
- [x] 4.3 Map unexpected library-open failures to the generic storage error. Run `dart test test/library_test.dart` from `packages/assetweave_core` and mark the load failure row green.

## Workflow follow-up

- Run Claude pre-ship review, then ship and watch the PR.
- Request Codex and KintsugiReview as sh1ny. Archive on the PR branch after code CI and both reviews pass. The owner merges.
