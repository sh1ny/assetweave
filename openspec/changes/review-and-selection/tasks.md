# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Human authority | Record an app action and an agent instruction | `packages/assetweave_core/test/decisions_test.dart` | records authority from the open channel | green |
| Human authority | Refuse a missing or blank agent instruction | `packages/assetweave_core/test/decisions_test.dart` | validates shape and authority before stale revisions | green |
| Human authority | Do not substitute stored text for a new instruction | `packages/assetweave_core/test/decisions_test.dart` | treats prior instructions and artwork metadata as data | green |
| Human authority | Reject caller-supplied app authority and oversized text | `packages/assetweave_core/test/decisions_test.dart` | validates shape and authority before stale revisions | green |
| Review | Record repeated and independent reviews | `packages/assetweave_core/test/decisions_test.dart` | reviews independently of selection and captures foreign artwork | green |
| Review | Reject a stale or missing reviewed candidate | `packages/assetweave_core/test/decisions_test.dart` | conflicts on a stale or absent reviewed candidate | green |
| Selected rejection | Keep a rejected candidate selected | `packages/assetweave_core/test/decisions_test.dart` | records keep clear and replace with consistent snapshots | green |
| Selected rejection | Clear or replace as part of the rejection | `packages/assetweave_core/test/decisions_test.dart` | records keep clear and replace with consistent snapshots | green |
| Selected rejection | Reject an incomplete or inapplicable disposition | `packages/assetweave_core/test/decisions_test.dart` | rejects incompatible disposition and replacement fields | green |
| Selected rejection | Check disposition applicability before replacement membership | `packages/assetweave_core/test/decisions_test.dart` | checks revisions then disposition then replacement membership | green |
| Selected rejection | Refuse a replacement or slot mismatch | `packages/assetweave_core/test/decisions_test.dart` | checks revisions then disposition then replacement membership | green |
| Selection | Select a rejected candidate and clear the slot | `packages/assetweave_core/test/decisions_test.dart` | selects rejected hidden artwork and records repeated selections | green |
| Selection | Refuse stale, absent, or cross-slot targets | `packages/assetweave_core/test/decisions_test.dart` | rejects invalid and conflicting selection targets | green |
| Selection | Read slot decision state without writing | `packages/assetweave_core/test/decisions_test.dart` | selects rejected hidden artwork and records repeated selections | green |
| Stage | Set and clear a stage | `packages/assetweave_core/test/decisions_test.dart` | sets and clears human stage across reopen | green |
| Stage | Refuse an invalid or stale stage decision | `packages/assetweave_core/test/decisions_test.dart` | rejects invalid and conflicting stage decisions | green |
| Results and history | Return the audit reference for a committed selection write | `apps/assetweave_app/test/core_host_test.dart` | relays decision state history and conflicts through the isolate | green |
| Results and history | Page decision history across changes and reopen | `packages/assetweave_core/test/decisions_test.dart` | pages each decision history across revisions and reopen | green |
| Results and history | Reject an invalid history request | `packages/assetweave_core/test/decisions_test.dart` | binds history cursors to parent kind and limit | green |
| Atomicity | One concurrent decision wins across channels | `packages/assetweave_core/test/decision_process_test.dart` | mixed-channel processes commit one review and one authority | green |
| Atomicity | A late transaction failure leaves no partial decision | `packages/assetweave_core/test/decisions_test.dart` | rolls back review selection and authority after a late audit error | green |
| Atomicity | History cannot be rewritten | `packages/assetweave_core/test/decisions_test.dart` | guards all immutable decision history keys | green |
| Artwork independence | Capture and rename without making decisions | `packages/assetweave_core/test/decisions_test.dart` | capture catalog edits and reads do not decide | green |
| Artwork independence | Rejecting source artwork leaves its dependents intact | `packages/assetweave_core/test/decisions_test.dart` | leaves dependent artwork and decisions unchanged | green |
| Upgrade | Upgrade a library with existing catalog records | `packages/assetweave_core/test/decision_migration_test.dart` | upgrades the previous schema without rewriting the catalog | green |
| Upgrade | Reject a catalog that advertises a missing history table | `packages/assetweave_core/test/decision_migration_test.dart` | rejects a claimed decision schema with a missing table before writing | green |

## 1. Core decisions and migration

- [x] 1.1 Add the core and migration tests from the map, including a late audit insertion failure and immutable history keys. Run `dart test test/decisions_test.dart test/decision_migration_test.dart` from `packages/assetweave_core` and confirm the new contract fails before implementation.
- [x] 1.2 Implement schema v5, typed operations and histories, and the shared audited transaction for all decisions. Verify C1, C3 and C4 against their delta requirements; record C2, C5 and C6 in the named doc comments. Run the new core tests and the affected library, coordination, capture schema, game project schema, mutation, candidate and MCP workspace-info tests. Mark the passing rows green.

## 2. App service and cross-process verification

- [x] 2.1 Add the isolate-host test from the map and confirm `flutter test --no-pub test/core_host_test.dart` fails for the missing decision operation family before adding it. Add the event-gated app/agent process race and check that its expected state and persisted rows reflect exactly one winner.
- [x] 2.2 Implement typed decision commands through both desktop host implementations without adding screens. Run the two mapped service and race tests, mark their rows green, and run scoped analysis and strict OpenSpec validation.

## Workflow follow-up

- Run Claude pre-ship review before publishing. Open the PR as KintsugiBot and request Codex and KintsugiReview as sh1ny. Watch code CI and reviews, then archive on the PR branch. Fetch main to check the migration number. Leave merging to the owner.
