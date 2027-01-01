# Review

## Metadata

- **Round:** 3, a scoped review requested by the owner after item 790 was answered on 2027-01-01
- **Prior round:** Round 2, APPROVE_WITH_CHANGES. All eight edits were confirmed applied.
- **Reviewer:** cross-model, Claude Opus 5.6 (`claude-opus-5-6`) through the Claude Agent SDK, read-only
- **Reviewed:**
  - **Plan:** `proposal.md` S1/S2; `design.md` D2, C2/C6, and the affected diagrams, state, failure and display rules; `tasks.md` map and groups 4/5; the `artwork-capture`, `content-store` and `desktop-workbench` deltas; `design-note.md`; the prior `review.md`.
  - **Main contracts:** `content-store` and `artwork-capture` specs, the capture parts of `desktop-workbench`, and the matching parts of `DESIGN.md` and `ROADMAP.md`.
  - **Source:** `core/capture/capture_service.dart`; `core/content/{content_store,windows_content_fs,member_transfer,content_recovery}.dart`; `core/mutation/mutation.dart`; `core/store/transaction.dart`; `core/{errors,coordination_lock}.dart`; the capture flow in `app/capture_workbench.dart`.
- **Not checked:** `mockup.html`, the screenshots and unrelated plan text. Nothing was executed.

## Findings

### Critical (blocking)

None.

### Moderate

None. The corrections agree with the approved answers A, A and A, and with the existing code paths:

- **Unknown space:** `design.md:62`, both affected specs and the drawing let app and agent captures continue. Only the app shows the neutral notice.
- **Known shortage:** App and core both compare exact file lengths with no margin. The core probes after hashing and after the orphan branch, but before creating a stage. This fits `capture_service.dart:347-365`.
- **Removal:** `design.md:68-70` limits removal to a full drive or quota failure before rename.
  - Ownership starts only after exclusive directory creation, and a failed marker write is covered.
  - Known names, no-follow checks and non-recursive deletion protect sources, other stages, orphans and published art.
  - After rename, nothing is removed.
- **Failed removal:** The original error reaches the caller, and recovery reports what remains. A later copy gets a fresh artifact ID, so it cannot reuse or overwrite the old stage.
- **Same-ID retry:** A receipt or orphan resolves before the core probe, without another copy. If SQLite is full, the transaction rolls back and the orphan stays. The operation lock and fingerprint check still prevent duplicates.
- **Test map:** All five disk readout scenarios and every new capture and stage scenario have a row. Groups 4 and 5 cover the failure points, including a second SQLite FULL.

### Suggestions

These are non-blocking. Handle them during apply without editing the reviewed plan.

1. **Old retention wording.** `DESIGN.md:194` says staging is "never auto-deleted", and `ROADMAP.md:572` (CS-7) says the same. Task 4.4 covers the first only in general terms. Task 5.3 updates only limit references in the roadmap. Suggested text:
   - `DESIGN.md:194`, last cell: "Orphans are never auto-deleted. Staging is kept, except that a full-drive or quota failure removes only the failing attempt's own unpublished stage."
   - `ROADMAP.md:572`, CS-7: "*changed (bigger-files):* Incomplete staging is kept as evidence. Only a full-drive or quota failure before publication removes the failing attempt's own stage."
2. **Other status results while space is short.** `design.md:72` covers committed, orphan and absent results, but not the rest. Suggested rule: "For in-progress, unavailable or a status error, show the existing notice for that result and do not resubmit."
3. **Shortage found partway through a batch.** Another program can use the space after some files are saved, so the core refuses the next file before copying. `design.md:221` already requires the saved names, but the drawing's shortage notice has no place for them. Suggested rule: "If the core finds a shortage after earlier saves in the batch, use the drawn 'filled up after N of M artworks' notice."

**What can we delete?** Nothing in these corrections.

- **Status check before a short retry:** It looks redundant because the core checks again. It is needed for batches: the first file might fit when the whole remainder does not, and the drawing says to copy nothing in that case.
- **Separate app and core checks:** Both are needed. The app covers the whole list, while the core covers agents and late changes.
- **Simpler alternatives:** The plan uses the Windows free-space call and existing file operations. It adds no table, job, lock, cache or setting, and I see no simpler standard solution that meets the approved behaviour.

## Verdict

VERDICT: APPROVE

This covers only the scoped corrections and what they touch. The release proof and the one-second stop rule still apply.

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Mywic2NvcGVfcm91bmQiOjMsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6Ik0xIHByb3BhZ2F0ZSBkaXNrLWZ1bGwgZmFpbHVyZXMgYW5kIHByZXNlcnZlIHJldHJ5OyBNMiB0ZXN0IHRoZSB0cmFuc2FjdGlvbmFsIG1pZ3JhdGlvbiB3aXRob3V0IHJ1bnRpbWUgc2NoZW1hIGluc3BlY3Rpb247IE0zIGNvdW50IHJlcGVhdGVkIGVuY29kZWQgcGljdHVyZXMgYW5kIHJlY291bnQgaGVhZGVyczsgTTQgbWVhc3VyZSByZWFsIGNhcHR1cmVkIGZpbGVzIHRocm91Z2ggcHJvZHVjdGlvbiBkZWFkbGluZXMuIn0seyJyb3VuZCI6MywicmVwYWlycyI6Ik93bmVyIGFuc3dlcnMgNzkwOiBvbmx5IGFwcHJvdmVkIGRyYXdpbmcsIG5vLW1hcmdpbiBjaGVja3MsIHNhdmUgd2l0aCB1bmtub3duIGZyZWUgc3BhY2UsIG5hcnJvdyBzdGFnZSByZW1vdmFsLCBuby1jb3B5IHNhbWUtSUQgcmVjb3ZlcnkgYW5kIGRpcmVjdGx5IGFmZmVjdGVkIGNvbnRyYWN0cyJ9XX0= -->

## Review progress

- Validated round: 3 (scope round 3)
- Repairs before round 2: "M1 propagate disk-full failures and preserve retry; M2 test the transactional migration without runtime schema inspection; M3 count repeated encoded pictures and recount headers; M4 measure real captured files through production deadlines."
- Repairs before round 3: "Owner answers 790: only approved drawing, no-margin checks, save with unknown free space, narrow stage removal, no-copy same-ID recovery and directly affected contracts"
