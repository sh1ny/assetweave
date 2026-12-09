# Review

## Metadata

- **Round:** 2
- **Prior round:** Round 1 returned APPROVE_WITH_CHANGES with six Moderate Required Changes covering D2 error order, an upgrade scenario, C4's destination, the clip-column gap, an assertable authority line, and citations.
- **Reviewer:** fresh-context reviewer (Claude Code, claude-opus-5-5), confirming round 1 against the FULL checklist. The project skill `codebase-design` could not be read: its path `C:/Users/bgshi/.agents/skills/codebase-design/SKILL.md` is outside the restricted working directory. I applied its principles (a deep module and a small app adapter) as recorded in round 1.
- **Reviewed:**
  - `openspec/changes/review-and-selection/{review.md, proposal.md, design.md, specs/artwork-decisions/spec.md}`
  - `DESIGN.md:1513-1519`
  - `docs/parity/03-history-decisions-search.md` §4.1–4.8
  - Tracked source:
    - `packages/assetweave_core/lib/src/library.dart` (214, 544-648, 690-691, 734-791)
    - `store/migration.dart` (17-33)
    - `catalog_store.dart` (43-51, 68-109)
    - `mutation/mutation.dart` (55-74)
    - `errors.dart` (116-122)
    - `store/migrations/` (four files on the base)
    - `apps/assetweave_app/lib/src/core_host.dart` (280-288, 545-570)

## Findings

### Critical (blocking)

None.

### Moderate

None. I checked each round 1 Required Change against the current files rather than the author's summary:

1. **RC1 (D2 order): applied.**
   - D2's second Choice now lists the order under the lock as:
     1. Candidate revision, or `CONFLICT` with `current: null` when the candidate is missing.
     2. Supplied slot revision.
     3. Replacement: `NOT_FOUND` when missing, `CONFLICT` when stale.
     4. Disposition and selected-rejection rules: `INVALID_REQUEST`.
     5. Same-slot, different-candidate replacement: `CONFLICT` with the replacement as `current` (`design.md:36-41`).
   - This matches inventory §4.5 (`03-history-decisions-search.md:328-337`) and `DESIGN.md:1513-1514`. D2 is still `Chosen by: user`.
   - The summary row was updated (`design.md:65`).
   - The requirement text states the same order (`spec.md:47`).
   - The new scenario *Check disposition applicability before replacement membership* (`spec.md:62-66`) pins the case round 1 named: a disposition plus a wrong-slot replacement on a non-selected candidate, plus the missing-slot-revision case, both returning `INVALID_REQUEST`. It also pins revision-conflict precedence.
2. **RC2 (upgrade): applied.**
   - The new requirement *Upgrade existing libraries without rewriting catalog records* (`spec.md:154-161`) has a scenario. It requires existing stage, review, selection, revisions, authority and audit to stay unchanged, decision histories to start empty, and a following decision to succeed.
   - Flow 6 names `upgrades the previous schema without rewriting the catalog` in `decision_migration_test.dart`, on a temporary library seeded through the previous migration list (`design.md:172`).
   - A second scenario (`spec.md:163-165`) covers the probe-count risk. `library.dart:782-787` maps every version of 4 or above to 21 tables, so v5 needs its own count.
   - `0005` is the correct next number: `library.dart:214` lists four migrations, and four migration files exist.
3. **RC3 (C4): applied.**
   - The required sentence appears verbatim in the new requirement *Keep decision and artwork operations independent* (`spec.md:144`). Round 1 permitted "another single requirement".
   - The capture-and-rename scenario asserts `unreviewed`, no selection, stage `null`, and three empty histories (`spec.md:146-148`).
   - C4's single destination now points to that requirement (`design.md:77`).
4. **RC4 (clip gap): applied.** C6 records the gap with the requested wording, kind and destination (`design.md:79`).
5. **RC5 (assertable authority): applied.**
   - The final AND line now asserts the channels `app` and `reported` (`spec.md:17`).
   - The description adds "Stored text, including earlier instructions and artwork metadata, SHALL NOT satisfy that requirement" (`spec.md:11`).
   - The failure scenario *Do not substitute stored text for a new instruction* (`spec.md:24-26`) requires `MISSING_AUTHORITY` with no writes.
   - C3's destination is that requirement (`design.md:76`).
6. **RC6 (citations): applied.** Each citation is present and supports its claim:
   - Probe: `library.dart:734-791`.
   - Migration lock and migration: `library.dart:544-556,605-626`.
   - Rollback: `migration.dart:24-31`. It uses one `BEGIN EXCLUSIVE`.
   - `SERVICE_UNAVAILABLE`: `library.dart:629-648`. Every path ends in an `.unavailable` error, including `internalStorageError` (`errors.dart:116-118`).
   - Busy timeout: `library.dart:597,690-691`.
   - Ordered host path: `core_host.dart:566-570`. Non-capture, non-media operations are awaited in sequence.
   - Optimistic-read conflict with `current: null`: `catalog_store.dart:43-51`.
   - Keyset and watermark in one read transaction: `catalog_store.dart:68-80,92-101`.
   - `IsolateCoreHost.open(fixedTime:)`: `core_host.dart:280-288`.

   `## Assumptions` correctly stays `None`.

The round 1 Suggestions on the engine message, the stage action text, the optional slot guard and the injected clock were also taken up (`design.md:35,167,168,172`).

The owner's test constraints hold in Flow 6 (`design.md:172`):
- Tests use temporary libraries.
- The race test asserts outcome and cleanup, not ordering or elapsed time.
- One fixed clock is injected into both processes, and one shared clock into each test that checks timestamps.
- No test parses prose. The C3 scenario's instruction-like metadata is opaque fixture data, and the test asserts only the error code and that nothing was written.

### Suggestions

1. The stage requirement still says "Capture, catalog edits, and viewing SHALL NOT infer stage or create a stage decision" (`spec.md:95`). The new independence requirement (`spec.md:144`) now covers this. Consider removing the duplicate during apply so the guarantee has one home.
2. Suggestion 2 from round 1 is still open: couple the decision row's `authority_id` to `audit_events(id, authority_id)` with a foreign key, or read the authority only through the audit join. It is not required.

## Verdict

All six Required Changes from round 1 are in the current proposal, design and spec. They match the order approved in D2, inventory §4.5, `DESIGN.md:1513-1514`, and the cited tracked source. No new blocking or moderate issues came up.

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

None remaining. All six round 1 Required Changes are applied, as itemized under Findings.

CHANGES_APPLIED: yes

## Rebuttals

None.

## Review progress

- Validated round: 2 (scope round 1)

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Miwic2NvcGVfcm91bmQiOjIsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6Ik93bmVyIGFwcHJvdmVkIGRpc3Bvc2l0aW9uIGJlZm9yZSByZXBsYWNlbWVudCBtZW1iZXJzaGlwOyBhZGRlZCBwcmVjZWRlbmNlLCBtaWdyYXRpb24sIG5vLWltcGxpY2l0LWRlY2lzaW9uIGFuZCB1bnRydXN0ZWQtdGV4dCBzY2VuYXJpb3M7IGRvY3VtZW50ZWQgdGhlIGNsaXAgZ2FwIGFuZCBjaXRlZCBleGlzdGluZyBtZWNoYW5pc21zLiJ9XX0= -->

## Review progress

- Validated round: 2 (scope round 2)
- Repairs before round 2: "Owner approved disposition before replacement membership; added precedence, migration, no-implicit-decision and untrusted-text scenarios; documented the clip gap and cited existing mechanisms."
