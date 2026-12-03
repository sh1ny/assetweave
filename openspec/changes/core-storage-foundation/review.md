# Review

## Metadata

- **Round:** 6. This is the full review after the owner's round-5 checkpoint (`scoped-pass`: record ADR-026 as D6 and clarify the ADR list).
- **Prior round:** Round 5 returned APPROVE_WITH_CHANGES with one Moderate finding: the ADR-026 decision had no D6 entry and no summary row. It also left four Suggestions. The owner limited the author's repairs to that scope. This round still applies the whole checklist to the whole current design.
- **Reviewer:** fresh-context Claude reviewer (Claude Opus 5.5). I did not see the authoring transcript.
- **Reviewed:**
  - **Change artifacts:** `proposal.md`, `design.md`, `specs/library-storage/spec.md`, `specs/project-catalog/spec.md`, `tasks.md`, the round-5 `review.md`, and `openspec/specwright.yaml`.
  - **Schema:** the FULL checklist in `openspec/schemas/specwright/schema.yaml` and the template `templates/review.md`.
  - **DESIGN.md:** 60-180 (triage, components), 323-370 (ADR-001 to ADR-003), 530-570 (ADR-011, ADR-012), 770-837 (ADR-024 to ADR-026), 843-1009 (§8, §9.1-§9.6), 1026-1085 and 1250-1376 (§10 and its notes, §11.1-§11.4).
  - **ROADMAP.md:** 70-99, 265-285, 985-1004.
  - **Tracked source:**
    - `pubspec.yaml`
    - `lib/assetweave_core.dart`
    - `lib/src/library.dart`
    - `lib/src/store/migrations/0001_v1.dart`
    - the doc comments in `lib/src/pagination.dart` (`KeysetCursor`) and `lib/src/mutation/mutation.dart` (`ProjectMutationProjection`)
    - `test/library_test.dart`
    - a search of the core package for sleeps, `Future.delayed`, `Stopwatch`, `DateTime.now` and elapsed-time checks
- **Tracked-file check:** I had no shell, so I could not run `git ls-files`. I relied on the session's git status snapshot. Every file I opened is either modified or clean in tracked history.
- **Not opened:** `packages/assetweave_core/lib/src/store/migration.dart`, because it is untracked (`??`). The design cites no line in it. Its "WAL before migration" and "migrate under `BEGIN EXCLUSIVE`" statements (`design.md:186-188`) describe how this change should behave; they do not claim anything about code that already existed. Test map rows 10-11 cover that behavior and are green.
- **Owner decisions treated as settled:**
  - D1: fail-closed opening.
  - D2: one transaction per write with immutable audit.
  - D3: unsigned, query-bound keyset cursors.
  - D4: numbered migration SQL in Dart.
  - D5: absolute library paths.
  - D6: shipped schema versions stay upgradable (ADR-026 supersedes only ADR-012's squash clause, and ADR-025 covers only packaging).
- **Applicable installed project skills:** none.
- **Owner test rules (carried forward):**
  - **Fresh temp directory per test:** yes (`library_test.dart:19-20`).
  - **SQLite closed before Windows cleanup:** yes. Connections close in `finally` or through LIFO `addTearDown` (`library_test.dart:120-124, 145, 183-190, 252-262`).
  - **No sleeps or elapsed-time checks:** none found. The only `DateTime.now` is the production default clock (`asset_weave.dart:14`). `mutation_test.dart:183` is only a comment saying elapsed time is not used.
  - **Injected clock:** `Library.open` takes no clock.
  - **Loader regression** (`library_test.dart:274-292`): it opens no SQLite connection, uses the per-test root, and checks that no directory was created.
  - **No violations found.**
- **Red-first evidence (owner's report):** the loader regression failed before the catch-all at `library.dart:171-173` and passes after it. Row `tasks.md:20` and tasks 4.1-4.3 stay unticked until this review, as the owner intends.
- **Citations re-checked (all support their claims):**
  - `assetweave_core.dart:15-16`
  - `pubspec.yaml:9-12`
  - DESIGN.md:82-89, 103-108, 165-168
  - ROADMAP.md:278-281 (location rules at 280, migration exclusion at 281), 996-998
  - §5.1, §8, §9.2 (912-915, matches D5), §9.5 (960-983, matches D1 and the Flow & State text), §10, §11.1 and §11.4 all exist and match.
- **Carried-constraint destinations (all present):**
  - C1, C2, C8: `specs/library-storage/spec.md:27-29, 55, 66-68`
  - C3: `pagination.dart:70-72`
  - C4, C6: `library.dart:111-113`
  - C5: `0001_v1.dart:4-6`
  - C7: `mutation.dart:33-35`
  - C9: `0001_v1.dart:8-9`, plus the INSERT guards at 58-89
- **Status of round-5 findings:**
  - **Moderate 1 / Required Change 1 (D6): fixed.**
    - D6 is at `design.md:62-68` and its summary row at `design.md:80`.
    - The Choice and Rejected text matches ADR-026 (DESIGN.md:824-837).
    - The Important line names high reversal cost and binding future migrations.
    - Chosen by is the user, item 293.
    - No other decision entry or row changed.
  - **Suggestion 2 (ADR list): fixed.** `design.md:213` lists "ADR-012 except its squash-before-1.0 clause", and ADR-026 is now under "To record during apply" (`design.md:214`). One small wording gap remains; see Suggestion 3.
  - **Suggestion 1 (ROADMAP exit criterion):** still open; see Suggestion 1.
  - **Suggestion 3 (`migration.dart` with group 4):** the owner has confirmed it will be committed with group 4. Only a task-text note remains; see Suggestion 4.
  - **Suggestion 4 (no diagnostic for unexpected open failures):** still open; see Suggestion 2.

## Findings

### Critical (blocking)

None.

### Moderate

None.

I applied the full checklist to the whole current design:
- **Ownership:** each piece of state has one writer.
- **Failure:** every path either rolls back or reports to the caller.
- **Bounds:** paging is `limit+1`, folder inspection reads at most one entry, the busy timeout is 5000 ms, and audit growth without a retention cap is justified.
- **Ordering:** concurrent bootstrap, interrupted migration, renames across the cursor, and stale and missing revisions are all covered.
- **Decisions:** every rejected alternative differs in structure, and D2 and D6, the two high-reversal-cost decisions, rest on recorded owner choices and in-force ADRs.
- **Mechanism ledger:** each built mechanism meets the ledger test.
- **Specs:** every requirement has a failure or edge scenario, and every THEN can be asserted.
- **Test map:** no testable scenario is mapped to a user task.
- **Claims:** I found no unsupported, contradicted or unchecked claim.
- **Carried constraints:** every entry has exactly one destination, and that destination exists.

### Suggestions

1. **The ROADMAP M1 exit criterion still names `placed_at` and `captured_at` lists** (carried from rounds 4 and 5).
   - ROADMAP.md:87-88 requires that "a list ordered by `placed_at` or `captured_at` neither skips nor repeats".
   - `proposal.md:7` substitutes project history and moves those lists to M3.
   - Unless ROADMAP is reworded, or that check moves to M3's criteria, the M1 close check will find the criterion unmet as written. This is a ROADMAP edit, not a design defect.

2. **Nobody learns the cause of an unexpected open failure** (carried from rounds 4 and 5).
   - `library.dart:171-173` discards the cause, which matches the "Hide internal error details" scenario and `design.md:169`.
   - Because the core drops the original error, an adapter cannot log it later. A missing `sqlite3.dll` in the release zip would fail the M1 CI unzip-and-self-test (ROADMAP.md:274) with only "AssetWeave could not complete the request."
   - The same catch-all also turns programming errors such as a `TypeError` into that generic message during development.
   - Fix options: add an optional internal diagnostic callback to `Library.open` for M1 change 3 to route to stderr, or record it as "not built" in the Mechanism ledger with the evidence that would change that call.
   - Reversal cost is low (an optional parameter), so this does not block.

3. **Make the "In force" ADR bullet name both partial supersessions** (`design.md:213`).
   - It marks only ADR-012's squash clause. ADR-003's `.sql` asset wording and ADR-012's `0001_v1.sql` file name are also superseded, by ADR-025.
   - That is stated only in the next bullet.
   - Suggested wording: "ADR-003 except its `.sql` asset wording (ADR-025), ADR-012 except its migration file name (ADR-025) and squash-before-1.0 clause (ADR-026)".

4. **Name `store/migration.dart` in the group-4 task text.**
   - The tracked `library.dart:8` and `library_test.dart:6` import it, but tasks 4.1-4.3 do not mention extracting it.
   - The owner has confirmed it goes into the group-4 commit. Naming it in task 4.3 would keep the task list matching what the commit contains.

## Verdict

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Niwic2NvcGVfcm91bmQiOjYsImV4dGVuZGVkIjp0cnVlLCJsb2ciOlt7InJvdW5kIjoyLCJyZXBhaXJzIjoiUmVjb3JkZWQgb3duZXIgY2hvaWNlcyBmb3IgZW1iZWRkZWQgU1FMIGFuZCBhYnNvbHV0ZSBwYXRoczsgY2xhcmlmaWVkIGludGVycnVwdGVkIGJvb3RzdHJhcCwgYnVzeSB3cml0ZXMsIG1pc3NpbmctdnMtc3RhbGUgcHJvamVjdCBjb25mbGljdHMsIHZhbGlkYXRpb24sIGFuZCBrZXB0IHRoZSBmb2xsb3ctb24gY29uc3RyYWludHMuIn0seyJyb3VuZCI6MywicmVwYWlycyI6IlNldCBXQUwgYmVmb3JlIGFueSBtaWdyYXRpb24gdG8gcHJlc2VydmUgdGhlIGFwcHJvdmVkIHJlYWQtb25seSBjcmFzaC1yZWNvdmVyeSBiZWhhdmlvcjsgcmVmcmVzaCBiYXNlbGluZSBjaXRhdGlvbnMgYW5kIGtlZXAgYWxsIG93bmVyIGRlY2lzaW9ucyB1bmNoYW5nZWQuIn0seyJyb3VuZCI6MywiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJQcmVzZXJ2ZSBldmVyeSBzaGlwcGVkIHNjaGVtYSB2ZXJzaW9uIHN0YXJ0aW5nIHdpdGggdGhlIE0xIHppcDsgZG9jdW1lbnQgUkVQTEFDRSBwcm90ZWN0aW9uIGZvciBpbW11dGFibGUgcmVjb3Jkczsgc2FuaXRpemUgdW5leHBlY3RlZCBsaWJyYXJ5LW9wZW4gZmFpbHVyZXMgYW5kIGFkZCBhIHJlZ3Jlc3Npb24gdGVzdC4ifSx7InJvdW5kIjo0LCJyZXBhaXJzIjoiUHJlc2VydmUgZXZlcnkgc2hpcHBlZCBzY2hlbWEgdmVyc2lvbiBzdGFydGluZyB3aXRoIHRoZSBNMSB6aXA7IGRvY3VtZW50IHRoZSBleGlzdGluZyBSRVBMQUNFIGd1YXJkczsgcmV0dXJuIGEgZ2VuZXJpYyBsaWJyYXJ5LW9wZW4gZmFpbHVyZSBhbmQgY292ZXIgdGhlIGxvYWRlciBlcnJvciB3aXRoIGEgcmVncmVzc2lvbiB0ZXN0LiJ9LHsicm91bmQiOjQsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiQWRkIEFEUi0wMjYgc3VwZXJzZWRpbmcgb25seSB0aGUgc3F1YXNoLWJlZm9yZS0xLjAgY2xhdXNlIG9mIEFEUi0wMTI7IHByZXNlcnZlIGFuIHVwZ3JhZGUgcGF0aCBmb3IgZXZlcnkgc2hpcHBlZCB1c2VyX3ZlcnNpb24uIEFEUi0wMjUgcmVtYWlucyBsaW1pdGVkIHRvIG1pZ3JhdGlvbiBwYWNrYWdpbmcuIn0seyJyb3VuZCI6NSwicmVwYWlycyI6IlJlY29yZCBBRFItMDI2IHRvIHN1cGVyc2VkZSBvbmx5IHRoZSBvbGQgc3F1YXNoLWJlZm9yZS0xLjAgY2xhdXNlIGFuZCBrZWVwIGV2ZXJ5IHNoaXBwZWQgdXNlcl92ZXJzaW9uIHVwZ3JhZGFibGUuIExlYXZlIEFEUi0wMjUgbGltaXRlZCB0byBwYWNrYWdpbmcuIn0seyJyb3VuZCI6NSwiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJSZWNvcmQgdGhlIGFwcHJvdmVkIEFEUi0wMjYgZGVjaXNpb24gYXMgRDYgYW5kIGluIHRoZSBzdW1tYXJ5LCBhbmQgY2xhcmlmeSB3aGljaCBBRFItMDEyIGNsYXVzZSBpcyBzdXBlcnNlZGVkLiBObyBiZWhhdmlvdXIsIGNvbnRyYWN0LCBvciBzY29wZSBjaGFuZ2UuIn0seyJyb3VuZCI6NiwicmVwYWlycyI6IlJlY29yZCB0aGUgb3duZXItYXBwcm92ZWQgQURSLTAyNiBkZWNpc2lvbiBhcyBENiBhbmQgaW4gaXRzIHN1bW1hcnkgcm93OyBjbGFyaWZ5IHRoZSBzdXBlcnNlZGVkIEFEUi0wMTIgY2xhdXNlLiJ9XX0= -->

## Review progress

- Validated round: 6 (scope round 6)
- Repairs before round 2: "Recorded owner choices for embedded SQL and absolute paths; clarified interrupted bootstrap, busy writes, missing-vs-stale project conflicts, validation, and kept the follow-on constraints."
- Repairs before round 3: "Set WAL before any migration to preserve the approved read-only crash-recovery behavior; refresh baseline citations and keep all owner decisions unchanged."
- Owner round 3: `scoped-pass` — "Preserve every shipped schema version starting with the M1 zip; document REPLACE protection for immutable records; sanitize unexpected library-open failures and add a regression test."
- Repairs before round 4: "Preserve every shipped schema version starting with the M1 zip; document the existing REPLACE guards; return a generic library-open failure and cover the loader error with a regression test."
- Owner round 4: `scoped-pass` — "Add ADR-026 superseding only the squash-before-1.0 clause of ADR-012; preserve an upgrade path for every shipped user_version. ADR-025 remains limited to migration packaging."
- Repairs before round 5: "Record ADR-026 to supersede only the old squash-before-1.0 clause and keep every shipped user_version upgradable. Leave ADR-025 limited to packaging."
- Owner round 5: `scoped-pass` — "Record the approved ADR-026 decision as D6 and in the summary, and clarify which ADR-012 clause is superseded. No behaviour, contract, or scope change."
- Repairs before round 6: "Record the owner-approved ADR-026 decision as D6 and in its summary row; clarify the superseded ADR-012 clause."
