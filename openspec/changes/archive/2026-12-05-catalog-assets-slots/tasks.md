# Tasks

## Test map

In the test paths below, `core/` means `packages/assetweave_core/test/` and `mcp/` means `apps/assetweave_mcp/test/`.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| asset-slot-catalog: Create and read assets within a project | Create two assets with the same name | core/catalog_test.dart | creates distinct assets with the same name | green |
| asset-slot-catalog: Create and read assets within a project | Reject creation for an unknown project | core/catalog_test.dart | rejects an unknown parent without writing | green |
| asset-slot-catalog: Validate names and notes before catalog writes | Omit notes on creation and preserve them on edit | core/catalog_test.dart | preserves notes in partial and unchanged edits | green |
| asset-slot-catalog: Validate names and notes before catalog writes | Reject invalid input before the revision check | core/catalog_test.dart | rejects invalid editable values before checking revisions | green |
| asset-slot-catalog: Identify slots by normalized name within an asset | Create slots with the same identity in different assets | core/catalog_test.dart | scopes normalized slot identity to an asset | green |
| asset-slot-catalog: Identify slots by normalized name within an asset | Preserve the existing Unicode lowercase behavior | core/catalog_test.dart | uses the pinned Unicode vectors for normalized slot identity | green |
| asset-slot-catalog: Identify slots by normalized name within an asset | Rename without changing the slot's identity | core/catalog_test.dart | renames a slot within its own identity | green |
| asset-slot-catalog: Identify slots by normalized name within an asset | Reject a normalized duplicate within the same asset | core/catalog_test.dart | returns the occupying slot for a duplicate identity | green |
| asset-slot-catalog: Identify slots by normalized name within an asset | Reject creation for an unknown asset | core/catalog_test.dart | rejects an unknown parent without writing | green |
| asset-slot-catalog: Revise assets and slots without changing ownership or decisions | Apply a partial or unchanged edit | core/catalog_test.dart | preserves notes in partial and unchanged edits | green |
| asset-slot-catalog: Revise assets and slots without changing ownership or decisions | Reject stale and missing records on edit | core/catalog_test.dart | rejects stale and missing asset and slot edits | green |
| asset-slot-catalog: Place a whole artifact without a review or selection | Place an artifact from a different project | core/candidates_test.dart | places a foreign artifact without changing ownership or selection | green |
| asset-slot-catalog: Place a whole artifact without a review or selection | Reject duplicate placement even when the candidate is hidden | core/candidates_test.dart | keeps the placement identity of a hidden candidate | green |
| asset-slot-catalog: Place a whole artifact without a review or selection | Reject placement without an existing destination or artifact | core/candidates_test.dart | rejects unregistered artifacts and missing slots | green |
| asset-slot-catalog: Hide and unhide candidates without purging them | Hide and restore a candidate without moving it | core/candidates_test.dart | hides and restores a candidate without changing review or selection | green |
| asset-slot-catalog: Hide and unhide candidates without purging them | Record an accepted visibility request with the same value | core/candidates_test.dart | audits an unchanged visibility request | green |
| asset-slot-catalog: Hide and unhide candidates without purging them | Reject visibility changes at a stale revision | core/candidates_test.dart | rejects stale or missing candidate visibility edits | green |
| asset-slot-catalog: Hide and unhide candidates without purging them | Reject visibility changes for a missing candidate | core/candidates_test.dart | rejects stale or missing candidate visibility edits | green |
| asset-slot-catalog: Page through the catalog and its histories | Page using the raw display names | core/catalog_test.dart | pages raw asset and slot names within scope | green |
| asset-slot-catalog: Page through the catalog and its histories | Page a candidate history across a write and reopen | core/candidates_test.dart | resumes candidate history after a write and reopen | green |
| asset-slot-catalog: Page through the catalog and its histories | Reject cursors used with different filters | core/catalog_test.dart and core/candidates_test.dart | binds asset and slot cursors to their query; binds candidate cursors to slot, scope, and page size | green |
| asset-slot-catalog: Page through the catalog and its histories | Read a missing catalog record | core/catalog_test.dart and core/candidates_test.dart | returns not found for missing asset and slot reads and history; returns not found for missing candidate reads and history | green |
| library-storage: Open a compatible catalog | Bootstrap and reopen | core/library_test.dart | bootstraps and reopens a WAL catalog | green |
| library-storage: Open a compatible catalog | Refuse an engine that folds non-ASCII letters | core/library_test.dart | refuses non-ASCII SQLite folding before creating or migrating a catalog | green |
| library-storage: Open a compatible catalog | Recover an interrupted first open | core/library_test.dart | recovers a catalog snapshot taken during its first migration | green |
| library-storage: Open a compatible catalog | Empty catalog beside existing content | core/library_test.dart | refuses an empty catalog beside existing content (artwork); refuses an empty catalog beside existing content (staging) | green |
| library-storage: Open a compatible catalog | Catalog missing beside existing files | core/library_test.dart | refuses occupied directories without creating a catalog (artwork, staging, unrelated.txt) | green |
| library-storage: Open a compatible catalog | Existing catalog cannot be used | core/library_test.dart | rejects unsupported catalogs without writing to them (newer, unversioned, foreign-v1, corrupt) | green |
| library-storage: Preserve M1 data on upgrade | Upgrade a populated M1 library | core/library_test.dart | upgrades an M1 catalog without changing projects or audit history | green |
| library-storage: Preserve M1 data on upgrade | Refuse a catalog with a missing table for its advertised version | core/library_test.dart | rejects an incomplete catalog at the current version before writing | green |
| library-storage: Retain catalog records and their revision history | Append a revision while retaining the original | core/catalog_test.dart and core/candidates_test.dart | preserves notes in partial and unchanged edits; hides and restores a candidate without changing review or selection | green |
| library-storage: Retain catalog records and their revision history | Reject purging, replacement, or identity edits | core/library_test.dart | retains catalog records and history against direct SQL edits | green |
| mcp-stdio: Serve catalog tools over stdio | Initialize and discover the three original tools | mcp/stdio_test.dart | advertises catalog tools with strict schemas | green |
| mcp-stdio: Serve catalog tools over stdio | Discover the six added catalog mutations | mcp/stdio_test.dart | advertises catalog tools with strict schemas | green |
| mcp-stdio: Serve catalog tools over stdio | Client offers an older protocol | mcp/stdio_test.dart | negotiates a supported protocol above the floor | green |
| mcp-stdio: Open the selected library for the agent | Select a library by explicit path or environment | mcp/stdio_test.dart | selects an explicit library ahead of the environment | green |
| mcp-stdio: Open the selected library for the agent | Refuse unsafe startup paths without writing | mcp/stdio_test.dart | refuses relative paths and missing parents without writing | green |
| mcp-stdio: Open the selected library for the agent | Project arguments stay explicit | mcp/stdio_test.dart | reads and writes the shared catalog across the process boundary | green |
| mcp-stdio: Open the selected library for the agent | Reject invalid console arguments | mcp/console_test.dart | invalid invocations only write usage to stderr | green |
| mcp-stdio: Register strict tool contracts | List schemas and annotations | mcp/stdio_test.dart | advertises catalog tools with strict schemas | green |
| mcp-stdio: Register strict tool contracts | Reject invalid tool arguments without a write | mcp/stdio_test.dart | rejects invalid arguments without writing | green |
| mcp-stdio: Run catalog mutations with explicit IDs | Create and edit catalog records over stdio | mcp/stdio_test.dart | creates and edits catalog records outside the bound project | green |
| mcp-stdio: Run catalog mutations with explicit IDs | Preserve the core conflict payload | mcp/stdio_test.dart | returns stale and duplicate catalog conflicts | green |
| mcp-stdio: Run catalog mutations with explicit IDs | Reject a missing placement target or clip input | mcp/stdio_test.dart | rejects unknown artifacts and clip input over stdio | green |

## 1. Upgrade the library schema

- [x] 1.1 Verify A1 with the bundled SQLite in `library_test.dart`: an empty candidate FK may precede its artifact table, slot insertion still works, and installing the correctly keyed parent satisfies the candidate FK without a rebuild.
- [x] 1.2 Add the migration, partial-schema refusal, and retention tests before implementing the migration. Confirm the new assertions fail on the M1 implementation.
- [x] 1.3 Add and register the numbered migration and guard required tables by claimed schema version. Leave `0001_v1.dart` unchanged for C6. Run `library_test.dart`, including the carried M1 cases, and mark the corresponding test map rows green.

## 2. Add assets and slots

- [x] 2.1 [evidence] Verify A2 by comparing the pinned Dart and Node scalar mappings and sigma properties outside CI. Record the versions, counts, and mismatches → evidence/unicode-comparison.txt
- [x] 2.2 Check in Node-generated identity and property fixtures. Add catalog tests for the asset and slot scenarios and a Dart-only exhaustive property comparison. Confirm the new catalog tests fail before implementation.
- [x] 2.3 Add the pinned NFKC dependency, the lowercase generator and generated table, and the normalization comment for C8 and C9. Add the asset and slot methods and snapshots, including C2. Run `catalog_test.dart`, `normalize_name_test.dart`, and the existing mutation and pagination tests. Verify the upgraded M1 catalog can create an asset through the core. Mark the passing test map rows green.

## 3. Add candidate placement and visibility

- [x] 3.1 Add candidate scenarios with isolated artifact table fixtures. Confirm they fail before implementation. Cover placement after the fixture registers an artifact, no parent table on a fresh catalog, unchanged existing selection, hidden duplicates, candidate order and visibility, and history across a reopen.
- [x] 3.2 Implement candidate placement, read and history methods, and audited visibility with expected revisions. Carry C1, C5, and C7 in `CandidateCatalog` and exercise C3 and C4 in the candidate tests. Run `candidates_test.dart` and the asset and slot tests. Mark the passing test map rows green.

## 4. Publish catalog mutations over stdio

- [x] 4.1 Add the six mutations to the test's expected tool set and exercise correct and invalid requests, explicit project IDs, conflicts, and candidate placement through the stdio process. Confirm the new assertions fail before registering the operations.
- [x] 4.2 Register the six mutations in the core catalogue. Run `stdio_test.dart`, `console_test.dart`, and the core catalog callers' tests. Keep the existing output schema and check that all map rows are green.

## 5. Verify the change together

- [x] 5.1 Run format and analysis for changed code and strict OpenSpec validation. Confirm the new core and stdio tests use only temporary libraries and fixture inputs. Check that the selected migration number does not collide with main.

## Workflow follow-up

- Pass Claude pre-ship review. Ship and watch the PR until code CI and both GitHub reviews settle.
- Archive on the PR branch without merging. Check fetched main again for a migration collision before reporting.
