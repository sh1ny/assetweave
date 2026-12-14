# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | No | The tests extend existing fixtures and command tests. |
| T2 State | No | The tests create and inspect existing catalog and filesystem states. |
| T3 Concurrency | Yes | A publisher pauses before closing its Windows lock; a scan pauses while another operation reads artwork. |
| T4 Boundaries | Yes | Tests cross a process boundary and check a Win32 result, config bytes, and stdio output. No contract changes. |
| T5 Volume | No | Fixed fixture sizes and counts. |
| T6 Risk | No | All writes target temporary libraries or config fixtures. No production path changes behavior. |

TIER: FULL

## Context

- `Win32LocationProbe.isFixed` compares the `GetDriveType` result with `DRIVE_FIXED` (`packages/assetweave_core/lib/src/windows_library_probe.dart:26-33`). The config test already contains a BOM/CRLF/tab JSON fixture and compares TOML on repeat; it does not compare the JSON bytes again (`packages/assetweave_core/test/agent_config_test.dart:480-526`).
- Capture checks for a receipt before probing the lock. The writer holds the lock through registration and closes it in `finally` (`packages/assetweave_core/lib/src/capture/capture_service.dart:240-278,308-332`). Capture already lets tests inject the lease opener (`packages/assetweave_core/lib/src/capture/capture_service.dart:159-181`).
- The catalog takes a registration snapshot and scans through `ContentStore.reconcile` in an isolate (`packages/assetweave_core/lib/src/capture/artifact_catalog.dart:293-305,518-521`). The store lists artwork without following links and keeps an unregistered directory or link name even when it cannot read the manifest (`packages/assetweave_core/lib/src/content/content_store.dart:303-321`).
- An orphan replay checks the matching fingerprint and verifies content before registration. Registration rechecks references, then inserts the artifact and initial claims, edges, candidate, and receipt in one mutation (`packages/assetweave_core/lib/src/capture/capture_service.dart:347-360,515-547`). The lineage guard checks self-edges and cycles before writing each edge (`packages/assetweave_core/lib/src/capture/capture_lineage.dart:83-124`). Catalog records cannot be purged through the app (ADR-018).
- A capture creates staging after the pre-hash and opens the source again for copying. It reserves a final path after writing the members and manifest (`packages/assetweave_core/lib/src/capture/capture_service.dart:347-405`). The store does not replace an occupied target (`packages/assetweave_core/lib/src/content/content_store.dart:131-161`) and opens staging members with `CREATE_NEW` (`packages/assetweave_core/lib/src/content/windows_content_fs.dart:150-162`). A file-system read error maps to `unreadable` after partial reads too (`packages/assetweave_core/lib/src/content/member_transfer.dart:39-60`).
- Thumbnail eligibility and full verification have different scopes (`openspec/specs/artwork-media/spec.md:76-91`). The core suite already checks a thumbnail that skips four damaged members (`packages/assetweave_core/test/media_test.dart:270-299`), and the stdio suite already checks `missing-or-corrupt` on a two-member capture with damage (`apps/assetweave_mcp/test/stdio_test.dart:2045-2067`). The new test exercises both surfaces on the five-member fixture in the same library.

## Decisions

### D1: Pause the real operation at an observed boundary

- **Choice:** In the existing publisher subprocess fixture, wrap the real operation lease and pause `close` before releasing the Windows lock. The parent reads the receipt and proves the lease is still exclusively held. Keep the existing pre-registration kill mode.
- For R2, invoke `ContentStore.reconcile` directly with registration facts from the temporary catalog's `capture_receipts` query. Use a same-isolate `Completer` checkpoint after the staging pass, before artwork inspection. While the scan is paused, substitute a registered directory with a junction and read it through the core. Then check the scan reports the registered ID as unavailable and a separate unregistered junction as an unknown orphan. The command's isolate wrapper is separate from this fault injection; `reconciles the catalog and store without repairs` exercises it through `AssetWeave.reconcileContent` (`packages/assetweave_core/test/capture_recovery_test.dart:386-421`).
- **Rejected:** Rely on process timing or a simulated lock or scan. None establishes that the real receipt or read occurred while the other operation was still pending.
- **Reversal cost:** Low. The reconcile callback has no caller outside tests and does not add a wait to the default path.
- **Important:** no.
- **Chosen by:** agent.

### D2: Inject faults only at the boundaries the tests exercise

- **Choice:** Inject a `GetDriveType` callback at the existing internal Win32 probe, with the real function as the default. For R4, the copy-pass `openSource` callback finds the newly created stage before `writeNewContentStream` opens its member. Use that stage ID to plant either a staged member or an occupied destination. For a publication write error, use the existing injected parent flush.
- For R5, use the existing injected source stream. Yield part of the member before throwing. For R3, replay a real published orphan against a temporary catalog snapshot without its slot. In a separate test, introduce a reverse edge to a published orphan in a disposable inconsistent catalog and verify exact replay refuses the cycle. No fixture changes production validation.
- **Rejected:** Add new production retries, error mapping, or recovery operations to force a desired assertion. The change only tests what the current interfaces promise.
- **Reversal cost:** Low. The Win32 callback is internal and the other injection points already exist.
- **Important:** no.
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Milestone scope | Twelve coverage gaps, retaining staging on a second-pass failure | Open coverage issues or new cleanup behavior | Low for coverage; deletion loses evidence | yes | user |
| D1 | Concurrent checks | Real process lease and real scan with barriers | Timing or simulated operations | Low | no | agent |
| D2 | Faults | Inject the OS result, source error, flush failure, or test data narrowly | New production behavior | Low | no | agent |

## Assumptions

None.

## Carried constraints

- **C1:** The internal drive-type seam defaults to the real `GetDriveType` entry point. Kind: invariant. Destination: doc comment: `packages/assetweave_core/lib/src/windows_library_probe.dart` `Win32LocationProbe`.
- **C2:** The scan checkpoint is test-only. It defaults to null, and a production scan does not await it. Kind: invariant. Destination: doc comment: `packages/assetweave_core/lib/src/content/content_store.dart` `ContentStore.reconcile`.

## Diagrams (FULL)

```mermaid
sequenceDiagram
    participant T as Parent test and core
    participant P as Capture subprocess
    participant L as Temporary library
    P->>L: Acquire Windows operation lock and publish
    P->>L: Commit receipt
    P-->>T: Ready to close lease
    T->>L: Confirm lease held; read committed receipt
    T-->>P: Release barrier
    P->>L: Close operation lease
    P-->>T: Return final receipt and exit
```

```mermaid
sequenceDiagram
    participant T as Test and core reader
    participant R as Content store scan
    participant L as Temporary library
    T->>R: Reconcile registration snapshot
    R->>L: Scan staging
    R-->>T: Ready to inspect artwork
    T->>L: Add junctions and read affected registration
    T-->>R: Release barrier
    R->>L: Inspect artwork without following junctions
    R-->>T: Report unavailable registered artwork and unknown orphan
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Files and catalog | Core and capture own ordinary mutations; fixtures inject damage only at the selected boundary | Temporary directory for one test | Recreated per test; remove after all handles close | File bytes and SQLite catalog |
| Publisher lease | Real child process | First claim through close, or process exit | Kernel releases after exit | Windows lock |
| Scan barrier | Test completes the release after the scan signals readiness | One store scan in the test isolate | Release and await the scan on cleanup | Two `Completer`s |
| Child barrier | Test closes stdin after the child signals readiness on stdout | One publisher process | Confirm child exit before removing its library | Stdio and process-exit handles |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Capture command | Pre-hash, copy, publication, and registration fail at the injected boundary | Inspect receipt, recovery report, catalog and preserved bytes | The test checks the existing behavior; no retry loop added | Dart test and CI |
| Gated scan or child | Missing event, wrong result, or child exit | Fail the test, release barriers and confirm process exit before deleting fixtures | Fix the test or report a product bug; do not retry for green | Dart test and CI |
| MCP stdio | Wrong reason, unexpected stdout, or missing result | Use the stdio harness to drain and close the child | No retry | Dart test and CI |

## Resource Bounds (FULL)

| Queue / buffer / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Capture and scan fixtures | One child or scan per case; single-digit files and one release signal per barrier | No extra jobs scheduled | One generous hang guard per test | Cases stay isolated in separate temporary directories |
| Media | Existing five 2048 × 2048 PNGs, one thumbnail and one MCP request for the damaged case | Production decoder budgets unchanged; use the existing deadline-free test runtime | Outer hang guard only | No size scales with catalog or machine load |
| Read faults | One partial chunk followed by one injected error per pass | No source retry | Await stream events without a real read deadline | Fixed byte counts |

## Flow & State Gaps (FULL)

- Check K1 both before and after registration with the lease still held. Compare the parent's durable receipt with the child result after release.
- For Appendix C case C5, capture an ordered three-member sequence with three claim states, three named inputs, and a slot in one audit event. Reopen and check exact bytes, claim values and sources, roles, candidate linkage, and unchanged slot selection. Do not assume iteration order for an API that pages random IDs.
- In R2, read during the pause after junction substitution. Report the registered ID as unavailable, the unregistered ID as an unknown orphan, and leave all evidence untouched.
- In R3, test an initial orphan, exact replay refused after catalog drift, unchanged catalog and artwork, and an orphan still visible after refusal. R4 distinguishes storage failures from source failures and checks that collisions do not overwrite bytes. R5 covers both read passes.
- Compare config prefix and suffix as bytes and compare every complete file after the idempotent retry. Verify both failed-preview GIF originals without changing their decode reason. Corrupt member 1 after proving it was the only eligible thumbnail, then check no pixels are returned. In the stdio test, corrupt members 0–3 and assert the ordinal-4 thumbnail succeeds while `media_preview` fails without bytes.

## Exit-criteria coverage

Paths under `test/` below are relative to `packages/assetweave_core`, except the MCP stdio row.

| Audit gap | Test file | Assertions and test seam |
|---|---|---|
| 1. M2 removable and other drive classes | `test/library_location_test.dart` | Give the real probe each Win32 drive type through its query callback. Only `DRIVE_FIXED` passes. |
| 2. M2 OMP config preservation | `test/agent_config_test.dart` | Merge a stale entry surrounded by an unrelated server, BOM, tabs, and CRLF. Compare exact prefix and suffix bytes. No writer injection. |
| 3. M2 idempotent configs | `test/agent_config_test.dart` | Repeat registration for Claude Code, OMP, Codex, and Antigravity. Check `alreadyPresent` and every complete file's bytes. |
| 4. Appendix C case C5 | `test/capture_test.dart` | Capture three ordered files, three claim states, and three named inputs with a slot. Check one audit event and read back the bytes, metadata, claims, inputs, and unreviewed candidate after reopen. |
| 5. K1 committed while unwinding | `test/capture_recovery_test.dart` | Read a committed receipt from the parent while the publisher still owns its real Windows lease. Compare the receipt with the child result after release. Use the existing lease opener. |
| 6. R2 concurrent read | `test/capture_recovery_test.dart` | While the real store scan is paused, refuse an original read through a substituted registered directory. Report that ID as unavailable and report a separate junction as an unknown orphan. Check the target bytes remain untouched. |
| 7. R3 replay revalidation | `test/capture_recovery_test.dart` | Refuse an exact replay with a missing slot and with a lineage cycle. Compare the registered state and immutable artwork before and after each attempt; the orphan must remain. Only the temporary catalog changes during fixture setup. |
| 8. R4 command write failures | `test/capture_recovery_test.dart` | Refuse a pre-existing member, a pre-existing target, and a post-rename flush failure. Assert the error shape, preserved bytes, recovery evidence, and no registered artifact. |
| 9. R5 partial source read | `test/capture_recovery_test.dart` | In each pass, yield bytes before throwing an I/O error. Check `unreadable`, ordinal 0, absent receipt, and no publication or reservation. Only the copy failure leaves staging. |
| 10. M3 GIF originals | `test/media_test.dart` | Compare the exact originals for `corrupt-later-frame.gif` and `excess-frames.gif` while keeping the preview refusals. Use the existing fixture captures. |
| 11. M4 thumbnail eligibility | `test/media_test.dart` | Verify member 1 is the only eligible thumbnail, then corrupt it and check the thumbnail has no pixels. |
| 12. M5 MCP preview after damage | `apps/assetweave_mcp/test/stdio_test.dart` | Damage members 0–3 of the bounded PNG sequence. Check the core thumbnail picks member 4 and the real stdio `media_preview` reports `missing-or-corrupt` without bytes. Use the existing deadline-free media fixture. |

Coverage left in place:

- M2 location refusals for UNC, drive root, bad parent, sync root, OneDrive, and install path are in `packages/assetweave_core/test/library_location_test.dart:47-117,232-263,275-356`. Existing unrelated JSON and TOML byte checks are in `packages/assetweave_core/test/agent_config_test.dart:485-557`.
- C1 source removal, reopen, distinct operations, and corrupted originals are in `packages/assetweave_core/test/capture_test.dart:54-70,396-427`. C3 artifact paging is in the same file at `438-480`, and its C6 metadata, bounds, and content refusals are at `72-303`. Failed registration after publication is in `packages/assetweave_core/test/capture_recovery_test.dart:194-232`.
- R1 kills the publisher and replays its orphan under the same ID in `packages/assetweave_core/test/capture_recovery_test.dart:48-118`. The same test proves a duplicate writer cannot claim an in-progress operation. The reverse-edge mutation and atomic capture audit assertions already used by M3 are in `packages/assetweave_core/test/capture_test.dart:309-368,546-578`; extend the composition assertion in place.
- The kept M1–M4 media checks include GIF eligibility and structural limits (`packages/assetweave_core/test/media_test.dart:88-99,161-181,239-256`), exact eligible PNG and GIF previews (`:301-315`), malformed and opaque files (`:101-145,258-268`), and damaged stored bytes (`:217-235`). The ordered M5 budget and core thumbnail case are at `:194-214,270-299`.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| OS query callback and scan checkpoint | Yes | Test the real mapping and scan ordering without removable hardware or timing assumptions | An existing deterministic boundary that tests the same code |
| Replacement storage adapter or test-only MCP tool | No | Real temporary paths, existing source and lease seams, and the core thumbnail call already provide the coverage | None for this scope |

## Risks / Trade-offs

- The runtime depends on Windows filesystem semantics. Use directory junctions and real locks. Keep the read/check/release order independent of runner speed.
- The lineage drift fixture can represent a catalog upstream APIs cannot create. Keep it disposable, restore foreign-key enforcement after setup, and assert the rollback preserves the pre-replay fixture rather than blessing its consistency.
- If a new test exposes a product bug, keep the evidence and stop for an owner decision. Do not weaken the assertion or change production behavior.

## ADRs

- **In force, constraining this change:** ADR-010, ADR-017, ADR-018, ADR-020, ADR-023.
- **To record during apply:** none.
