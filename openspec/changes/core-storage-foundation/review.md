# Review

## Metadata

- **Round:** 2
- **Prior round:** 1 (`VERDICT: APPROVE_WITH_CHANGES`, nine Required Changes, `CHANGES_APPLIED: no`)
- **Reviewer:** independent fresh-context reviewer (Claude Opus 5.5). I did not see the authoring transcript.
- **Scope:** This round only checks whether each of the nine round-1 Required Changes was applied to the FULL design. New design questions were not reopened.
- **Reviewed:**
  - `openspec/changes/core-storage-foundation/review.md` (round 1)
  - `proposal.md`, `design.md`, `specs/library-storage/spec.md`, `specs/project-catalog/spec.md`
  - Tracked citations re-checked: DESIGN.md:359 (ADR-003 `.sql` assets), 550 and 1240 (`0001_v1.sql`), 823 (§8 migration path), 844 (`PlatformPaths`)
- **Owner decisions applied (item 293, answer A to both, given by the owner and not by the orchestration fallback):**
  - Embed each handwritten numbered migration as a Dart raw SQL string, and record ADR-025 superseding only the earlier `.sql` asset wording.
  - Reject relative explicit and environment library paths before creating anything.
  - I took both as settled.
- **Standing constraints:** carried forward and not re-argued. These are plain query-bound keyset cursors (D3), fail-closed opening of unknown non-empty folders (D1), and the M1 change 3–5 and M2 boundaries.
- **Implementation:** none has started.

## Findings

### Critical (blocking)

None.

### Moderate

None. All nine round-1 Required Changes are applied:

1. **D4 (migration format): applied.**
   - `design.md:46-52` sets `Important: yes` because "the source format binds future migrations". It records `Chosen by: user, item 293`.
   - It adds the structurally different rejected alternative: `.sql` files found relative to `Platform.resolvedExecutable`, with the reasons it lost (an extra packaging requirement and a risk of mismatched versions). It also rejects generating a Dart copy from `.sql` source.
   - The build-hook claim and its external URL are gone, and `## Assumptions` says None. That is the "drop it" option.
   - The summary row at `design.md:70` matches.
   - `## ADRs` at `design.md:202` replaces "No ADR changes the approved storage contract" with ADR-025, "Migrations are numbered SQL strings in Dart source". ADR-025 supersedes only ADR-003's `.sql` asset wording (DESIGN.md:359) and ADR-012's `0001_v1.sql` file name (DESIGN.md:550). It also directs updates to §8 (DESIGN.md:823) and §10 (DESIGN.md:1240).
   - This matches the owner's answer.

2. **C3 and C6 destinations: applied.**
   - C3 now points to `doc comment: packages/assetweave_core/lib/src/pagination.dart KeysetCursor` (`design.md:81`).
   - C6 now points to `doc comment: packages/assetweave_core/lib/src/library.dart Library.open` (`design.md:84`).
   - Neither one points at an existing immutable ADR any more.

3. **C7 (missing search projector): applied.**
   - `design.md:85` says M1 writes no project search documents and the search change must backfill one document per existing project revision, with the latest marked current.
   - Kind: deliberate gap.
   - Destination: `doc comment: packages/assetweave_core/lib/src/mutation/mutation.dart ProjectMutationProjection`.

4. **C8 (AssetWeave's own entries): applied.**
   - `design.md:86` records the invariant, names `locks`, `logs` and `settings.json`, and offers keep-out-or-amend as the way forward.
   - Destination: the spec requirement.
   - The matching sentence is in `specs/library-storage/spec.md:29`: "AssetWeave SHALL create the catalog before it writes its own metadata files or directories inside a new library."

5. **Absolute library paths: applied.**
   - `specs/library-storage/spec.md:11` requires every source to supply an absolute path.
   - The scenario at lines 21-23 returns `SERVICE_UNAVAILABLE` without creating a directory or catalog when the explicit path or `ASSETWEAVE_DATA_DIR` is relative.
   - The new D5 (`design.md:54-60`, user, item 293) records the owner's choice.

6. **Resolver injection seam: applied.**
   - `design.md:173` resolves settings through a supplied environment map and `PlatformPaths`, and cites DESIGN.md:844-845. I confirmed that citation at DESIGN.md:844.
   - Only production defaults read the process environment.
   - Tests point both profile folders at the test's absolute temp directory.

7. **Busy-timeout result: applied.**
   - The scenario at `specs/library-storage/spec.md:82-85` returns `SERVICE_UNAVAILABLE` with `The library is busy; nothing was changed.` and leaves the catalog and watermark unchanged.
   - `design.md:158` (Failure table, mutation engine row) and `design.md:166` (Resource Bounds) match it.

8. **Update of a missing project: applied.**
   - The scenario at `specs/project-catalog/spec.md:38-40` returns `CONFLICT` with `expectedRevision` and `current: null`, and writes nothing.
   - `specs/library-storage/spec.md:72` states that a conflict can explicitly report `current: null`.

9. **Recovery of an empty version-0 catalog: applied.**
   - `specs/library-storage/spec.md:37-39` migrates a version-0 catalog with no user schema objects to version 1 when the folder holds neither `artwork` nor `staging`.
   - Lines 41-43 return `SERVICE_UNAVAILABLE` without writing when the same file sits next to `artwork` or `staging`.

### Suggestions

None new. Both round-1 suggestions were also taken up:
- The out-of-range limit scenario is at `specs/project-catalog/spec.md:59-61`.
- The proposal's Why now says project history stands in for the `placed_at` and `captured_at` paging exit criterion (`proposal.md:7`).

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

All nine round-1 Required Changes are applied in the current `proposal.md`, `design.md`, and both delta specs, as listed under Findings. No further edits are required before apply. During apply, the tasks must still record ADR-025 and update DESIGN §8, §9.2, §9.5 and §10, as `design.md:202` requires.

CHANGES_APPLIED: yes

## Rebuttals

None.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Miwic2NvcGVfcm91bmQiOjIsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IlJlY29yZGVkIG93bmVyIGNob2ljZXMgZm9yIGVtYmVkZGVkIFNRTCBhbmQgYWJzb2x1dGUgcGF0aHM7IGNsYXJpZmllZCBpbnRlcnJ1cHRlZCBib290c3RyYXAsIGJ1c3kgd3JpdGVzLCBtaXNzaW5nLXZzLXN0YWxlIHByb2plY3QgY29uZmxpY3RzLCB2YWxpZGF0aW9uLCBhbmQga2VwdCB0aGUgZm9sbG93LW9uIGNvbnN0cmFpbnRzLiJ9XX0= -->

## Review progress

- Validated round: 2 (scope round 2)
- Repairs before round 2: "Recorded owner choices for embedded SQL and absolute paths; clarified interrupted bootstrap, busy writes, missing-vs-stale project conflicts, validation, and kept the follow-on constraints."
