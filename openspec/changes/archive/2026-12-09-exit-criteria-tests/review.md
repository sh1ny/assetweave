# Design Review Confirmation: `exit-criteria-tests`

## Metadata

- **Change:** `openspec/changes/exit-criteria-tests`. Read `proposal.md`, `design.md`, and `.openspec.yaml`, which sets `skip_specs: true`, so there are no delta specs.
- **Tier:** FULL. T3 and T4 apply, and the triage still holds.
- **Scope:** this run confirms the four Required Changes (F1–F4) from the previous review against the revised `design.md`, using the full review checklist.
- **Installed project skills for the work under review:** none.
- **R5 owner clarification:** it matches the existing artwork-capture spec.
  - The pre-hash runs before any stage exists (`capture_service.dart:349` hashes before `:365` stages).
  - A copy-pass failure keeps its incomplete staging. Nothing on the `:364-395` path removes it.
  - S1 in the proposal and gap 9 in the coverage table state the same thing.

## Confirmation of Required Changes

### F1: Reconcile pause point — confirmed

- **Entry point:** D1 now names the path R2 uses. The test calls `ContentStore.reconcile` directly, with registration facts from the temporary catalog's `capture_receipts` query. That is the same query `ArtifactCatalog.reconcile` runs (`artifact_catalog.dart:294-304`).
- **Isolate wrapper:** D1 says the isolate wrapper (`artifact_catalog.dart:518-521`) is covered elsewhere and cites the test that covers it. `reconciles the catalog and store without repairs` (`capture_recovery_test.dart:386-418`) calls `f.core.reconcileContent()`. That method calls `_capture.artifacts.reconcile()` (`asset_weave.dart:389`), which goes through `_scanContent`.
- **Barrier:** the scan runs in the same isolate as the test, so a `Completer` barrier works. The State & Ownership row now matches: "One store scan in the test isolate", "Two `Completer`s".
- **Checkpoint position:** "after the staging pass, before artwork inspection" falls between `content_store.dart:304` and `:305`, so it can be built as described.
  - After the pause, the artwork listing uses `followLinks: false` (`:307`). A substituted registered entry is skipped as an orphan because it is registered (`:312-313`).
  - That entry then fails `_checkRegistered` through `_plainDirectory`. `_inspect` turns the failure into `unavailable` (`:328-332`, `:418-426`).
  - An unregistered junction lands in `publishedOrphans`.
  - This is the behavior the R2 row asserts.
- **Reversal cost:** the reversal-cost text fits the chosen path. There is no new production caller and no isolate plumbing.

### F2: Coverage map, label collision, R4 collision setup — confirmed

- **Coverage table:** the new `## Exit-criteria coverage` table lists all twelve audit gaps. Each row gives the target test file, the assertions, and the test seam.
- **Existing coverage:** "Coverage left in place" lists the items already covered, with citations:
  - M2 location refusals
  - C1, C3 and C6
  - R1
  - failed registration after publication
  - M1–M5 media checks
- **Label collision:** the Appendix C case is now always written "Appendix C case C5", and the carried constraints are only C1–C2. Nothing collides.
- **R4 collisions:** D2 now says how a test learns the stage ID without polling.
  - The injected `openSource` is called synchronously while the `writeMember` arguments are evaluated (`capture_service.dart:379`, `_CaptureReads.open` at `:622`). That is before `writeNewContentStream` opens the member with `CREATE_NEW` (`content_store.dart:88-89`, `windows_content_fs.dart:155-162`).
  - The reservation uses the stage's ID (`capture_service.dart:398`, `content_store.dart:142`). So one stage ID, found inside the callback, is enough to plant either the staged-member collision or the occupied-destination collision.
  - The flush failure uses the existing injected `flushArtwork` (`content_store.dart:61-62,169-172`).

### F3: Carried constraints — confirmed

- **Old entries removed:** the entries that pointed at immutable ADRs or at delta specs that cannot exist are gone.
- **New entries:** C1 and C2 now cover the two new seams. Each is an invariant with exactly one `doc comment:` destination, and both target symbols exist:
  - C1: `Win32LocationProbe` (`windows_library_probe.dart:26`) defaults to the real `GetDriveType`.
  - C2: `ContentStore.reconcile` (`content_store.dart:283`) has a null default, adds no wait, and has no production caller.

### F4: Lineage citation — confirmed

- The Context now cites `capture_lineage.dart:83-124`.
- The self-edge refusal is at `:85-90`, the cycle query at `:92-105`, and the `CONFLICT` refusal at `:106-111`. The edge inserts at `:112-124` come after the refusal. D2's reverse-edge replay test relies on exactly this order.

## Findings

### S1 — Suggestion (Claims): some new coverage citations are a few lines off

The "Coverage left in place" citations added for F2 are mostly accurate, but some ranges start or end a few lines away from the test they cite:

| Citation in design | Actual range of the cited test |
|---|---|
| `media_test.dart:301-315` (exact PNG and GIF bytes) | `:299-312` |
| `media_test.dart:217-235` (stored damage) | `:216-232` |
| `media_test.dart:194-214` (ordered budget) | `:196-214` |
| `media_test.dart:161-181` (structural limits) | starts at `:159` |
| `media_test.dart:239-256` (GIF timing availability) | starts at `:234` |
| `capture_test.dart:396-427` (distinct operations) | the test starts at `:393` |
| `capture_test.dart:438-480` (C3 paging) | `:427-450` |

In every case the cited lines still contain the assertions behind the claim. No decision or task depends on the exact bounds, so this does not block. Tightening the ranges while writing tasks.md would make the coverage checks easier to audit.

### Checked with no new finding

- **Ownership:** state and lifetimes are unchanged from the previous review.
  - Fixtures inject damage only at the named boundary.
  - The child process owns the publisher lease.
  - The scan barrier belongs to the test isolate.
- **Failure:**
  - Barriers are released and the scan is awaited during cleanup.
  - Child exit is confirmed before the library is removed.
  - Nothing retries to get a passing result.
- **Bounds:** fixtures have fixed sizes. The only timeout is the existing hang guard, and no test asserts on it.
- **Ordering:** the R2 read happens during the pause, after the junction is substituted. K1 is checked both before and after registration while the lease is still held.
- **Windows test rules:**
  - Barriers are event-driven: stdio for K1, `Completer`s for R2, and the synchronous `openSource` callback for R4.
  - Each case uses its own temporary directory.
  - The child receives a fixed `captureTime`, so each case uses one clock.
  - Nothing relies on fixed durations.
  - No test reads prose files.
- **Decisions:** D1 and D2 each reject a structurally different alternative. Low reversal cost is justified for both. The Decision summary rows match the entries.
- **Specs and test map:** `skip_specs: true` is appropriate because no behavior changes. The coverage table stands in for the test map, and every row maps to a coded test, not a user task.
- **Mechanism ledger:** the two seams meet the build test. Nothing else is built.

## Required Changes

None remaining. All four Required Changes from the previous review are applied.

VERDICT: APPROVE_WITH_CHANGES
CHANGES_APPLIED: yes

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Miwic2NvcGVfcm91bmQiOjIsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6Ik5hbWUgdGhlIHJlYWwgc3RvcmUgc2NhbiBhbmQgc2FtZS1pc29sYXRlIGJhcnJpZXIsIG1hcCBhbGwgbmV3IGFuZCBleGlzdGluZyBleGl0IGNvdmVyYWdlLCBkb2N1bWVudCB0aGUgdHdvIHNlYW0gZGVmYXVsdHMsIGNvcnJlY3QgdGhlIGxpbmVhZ2UgY2l0YXRpb24uIn1dfQ== -->

## Review progress

- Validated round: 2 (scope round 2)
- Repairs before round 2: "Name the real store scan and same-isolate barrier, map all new and existing exit coverage, document the two seam defaults, correct the lineage citation."
