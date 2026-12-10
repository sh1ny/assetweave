# Review

## Metadata

- **Round:** 7. This is a full review after the owner's round-6 `scoped-pass`, which was "Standing owner approval for wording and bookkeeping only: distinguish in-flight commands from the existing Export pending label; state the approved reference contain scale; carry the existing pending-write invariant. No behavior, contract, or scope change."
- **Prior round:** Round 6 returned APPROVE_WITH_CHANGES with three Moderate findings and five Suggestions:
  - M-1: define "pending"
  - M-2: make the reference scale assertable
  - M-3: carry the pending-write invariant
  - S-1 to S-5
- **Reviewer:** Claude Agent SDK (claude-opus-5-5), using the `claude` route from `compare-review-selection.json`. It ran in a fresh, read-only context.
- **Reviewed:**
  - **Change artifacts:** `proposal.md`, `design.md`, `.openspec.yaml`, the three delta specs, and the round-6 `review.md`.
  - **Design note:** `docs/design/decisions/design-note.md` lines 140–209 and 296–755. This covers grid marks, the Review workspace, Compare, Game size, Reference slot (popover, stage, states, keyboard, labels, decisions, owner decisions), the Keyboard table, Accessibility, and the owner decisions of 2026-12-09.
  - **Schema and settings:**
    - `openspec/schemas/specwright/schema.yaml`
    - `templates/review.md`
    - `openspec/specwright.yaml` (`decision_making: important`, release disabled, architecture `DESIGN.md`, roadmap `ROADMAP.md`)
    - `ROADMAP.md` 304–359 (M4 table and user exit criterion)
  - **ADRs (`DESIGN.md`):** ADR-008 (463–480), ADR-012 (550–573), ADR-016 (629–638), ADR-018 (667–685), and ADR-024 to ADR-031 (778–950).
  - **Existing specs:**
    - `openspec/specs/desktop-workbench/spec.md` 334–433 and 554–663
    - requirement headings and the requirements that apply in `game-project-registry/spec.md` (70–183) and `asset-slot-catalog/spec.md` (9–149)
  - **App source:**
    - `media_viewer.dart` 55–144 and 315–339
    - `media_session.dart` 85–109, 160–212, 225–392, 450–474 and 494–607
    - `media_stage.dart` 1–130
    - `media_commands.dart` 1–20
    - `review_session.dart` 40–379
    - `review_widgets.dart` 385–412
    - `media_thumbnails.dart` 30–51
    - `catalog_session.dart` 228–249
    - `workbench.dart` 832–849
    - `capture_workbench.dart` 150–179
    - `export_workbench.dart` (`pending` at 61, 212–216, 290–294)
    - `export_widgets.dart` 36
    - `stage_session.dart` 102–107
  - **Core source:**
    - `media_types.dart` 1–112
    - `mutation.dart` 1–140
    - `library.dart` 205–224
    - `asset_slot_catalog.dart` 88–122 and 215–244
    - `game_project_registry.dart` 165–239 and 420–444
    - `0002_catalog.dart` 85–119
    - `0004_game_projects.dart`
    - `candidates.dart` 231–237 and 260–298
    - the list of tables and triggers in all six migrations
  - **Searches:**
    - `target_type`: no CHECK constraint, used only by `mutation.dart` and `0001_v1.dart`.
    - Game-link deletion or unlink: none exists in core.
- **Not readable:** `C:/Users/bgshi/.agents/skills/codebase-design/SKILL.md`. The file tools are restricted to the worktree. Module and seam terms are used as the request describes them:
  - `GameSizeCatalog` is the new core module.
  - The typed `MediaCommand` host boundary is the seam (`media_commands.dart:6-9`).
  - `MediaSession` and `ReviewSession` are the app-side modules that Compare extends.
- **Tracked-file check:** I had no shell for `git ls-files`, so whether a file is tracked comes from the session's git snapshot.
  - Only `openspec/.specwright/compare-review-*` and the change folder are untracked.
  - Only the three Windows Flutter registrants are modified.
  - No `path:line` in `design.md` points at any of them.
  - `packages/assetweave_core/lib/src/game_size_catalog.dart` (the C6/C8 destination) is a file to be created, not a citation.
- **Round-6 Required Changes:** all three are present in the current artifacts.
  - **M-1:**
    - D12 now defines pending (`design.md:123`).
    - The scenario wording is in delta `specs/desktop-workbench/spec.md:51`.
    - The Export-pending AND line is at `:54`.
    - The removal scenario wording is at `:86`.
  - **M-2:**
    - The reference uses the exact contain scale with a 1 × 2 example (delta `:114`).
    - The note now says "fits exactly within its own footprint … without changing its aspect ratio" (`design-note.md:460-461`).
  - **M-3:** C10 (`design.md:244`).
- **Citations:** I re-read every cited range, and each one supports its claim:
  - **Triage:**
    - T1 `media_viewer.dart:127-136`
    - T2 `media_session.dart:95-102`
    - T3 `:457-468`
    - T4 `media_commands.dart:6-9` and `library.dart:216-223`
    - T5 `asset_slot_catalog.dart:220-242`
    - T6 `review_session.dart:322-357`
  - **Viewer helpers:**
    - `fitMedia` floors at or above 1× and returns a fraction below it (`media_stage.dart:14-21`).
    - `mediaFilter` uses medium filtering below 1 and none otherwise (`:38-39`).
  - **Media limits:** the 4,194,304-pixel frame limit (`media_types.dart:8`) and the RGBA buffer (`:102-108`).
  - **Review session:** `placed` and `canDecide` (`review_session.dart:179-201`), and `saveReview` (`:266-301`).
  - **Registry and catalog:**
    - `UNIQUE project_id` and the identity trigger (`0004:7,25-27`)
    - the stable link ID (`game_project_registry.dart:173`), the epoch and claim retirement (`:217-233`), and `_checkClaim` (`:427-440`)
    - assets and slots cannot be purged and keep their identity (`0002:92-114`)
    - ordered `(name, id)` pages (`asset_slot_catalog.dart:91-118,220-242`)
  - **Refresh:**
    - `contentVersion` (`catalog_session.dart:244`) and its refresh (`media_session.dart:244,264`)
    - the 1280 breakpoint (`workbench.dart:843-846`)
  - **D2:** the mutation `unchanged` and audit path (`mutation.dart:82-93,116-137`).
  - **Flow 2:** the retry re-scope (`review_session.dart:63-70`) and the filmstrip bindings (`review_widgets.dart:392-407`).
  - **Flow 3:** `MemberMedia` dimensions (`media_types.dart:49-55`) and the 160 px Shift step (`media_viewer.dart:331-333`).
  - **Other:** the refusal label (`media_stage.dart:115-124`) and the two-decode queue (`media_thumbnails.dart:42-48`).

  `## Assumptions: None` holds. I found no uncited claim about existing behavior.
- **Windows CI and fixture constraints (Flow 6, `design.md:339`):**
  - Each test uses a disposable library and one injected clock.
  - Screenshots use a temporary game folder and library.
  - The unavailable-pin fixture seeds a well-formed slot ID that the fixture catalog lacks, plus a saved label. This works because D2 puts no foreign key on the pin and `audit_events.target_type` has no CHECK constraint (`0001_v1.dart:29`).
  - The Godot editor and agent hand check stays at milestone close, which matches the user exit criterion in `ROADMAP.md:355-359` and the proposal's Why.

  These constraints are consistent with the specs, and no finding depends on them.

**Can it ship without expanding game-link ownership?** Yes.
- `game_projects.project_id` is UNIQUE and its identity cannot change (`0004:7,25-27`). No core path deletes a link, so a settings row keyed by the stable link ID (`game_project_registry.dart:173`) cannot be orphaned or re-pointed.
- Sizing writes are separate `mutate()` calls with their own target types:
  - They never call `_checkClaim`.
  - They never touch `revision` or `ownership_epoch` (`:220-232`).
  - They never take the ADR-031 leases (C6).
- The pin's membership in the owning project is verified inside the save transaction (D2, Flow 5).
- The picker stays inside the link's one project (C7, ADR-030).
- An asset's project and a slot's asset cannot change (`0002:92-95,104-107`). So once checked, membership holds unless a future catalog version removes slots, and the unavailable-pin state covers that case.
- All four of the owner's choices are kept:
  - one canonical game folder per project (S2)
  - an unavailable pin kept until Save (registry delta `:24-27`, C3, note `:493-495,558-559`)
  - empty slots can be pinned (desktop delta `:144`, note `:542-544`)
  - the reference is named on the stage only (desktop delta `:115`, note `:560`)

**Can it ship without bypassing decision or export guards?** Yes.
- Every compare write goes through `placed` (`review_session.dart:179-194`), `canDecide` (`:196-201`) and the core's revision checks.
- Even a stale local placement cannot slip through, because hiding bumps the candidate revision (`candidates.dart:234-235`).
- D12, D21 and C10 keep the pending candidate active, so these stay attached to the candidate that wrote:
  - the blocked-modified prompt condition (`review_session.dart:363-366`)
  - conflict re-scoping (`:63-70`)
- D12's definition matches the code: `writing` and `review.pending` for the decision, and `exports.pending` (`export_workbench.dart:61,212,290`) for an in-flight export. It is not `ExportState.pending` (`export_widgets.dart:36`).
- C9 and D20 keep the review-only keys that would retarget the active candidate unbound in Compare (`media_viewer.dart:119-143`).

## Findings

### Critical (blocking)

None.

### Moderate

None. All three round-6 Moderate findings are fixed, as listed under Metadata.

### Suggestions

None of these changes a user decision. Each is labelled by kind.

- **S-1 (contract coverage; carried from round 6).**
  - D2 defines `NOT_FOUND` for a missing slot or link and `INVALID_REQUEST` for malformed IDs (`design.md:47`).
  - The footprint failure scenario covers neither code (`specs/asset-slot-catalog/spec.md:19-21`).
  - The registry scenario has no case for a malformed link or slot ID (`specs/game-project-registry/spec.md:20-22`).
  - Adding both cases gives the test map red-first rows for codes the design already promises.
- **S-2 (ordering wording; carried from round 6).**
  - T3 names only compare previews and picker queries as needing stale-reply protection (`design.md:9`). The State row says reads are "scoped to the current project, game link and slot" (`:306`).
  - Say explicitly that a settings or footprint snapshot is applied only while its link ID and slot ID still match the view. The snapshot already carries both (`:47`).
  - This follows the existing late-read rule (`openspec/specs/desktop-workbench/spec.md:358-360`). Without it, a late reply after a slot change can briefly draw the previous slot's footprint and seed the draft's observed revision.
- **S-3 (mechanism wording; carried from round 6).**
  - D3 lowercases with Dart's Unicode mapping (`design.md:51`), and Resource bounds has the database do the scan (`:328`).
  - SQLite's `lower()` is ASCII-only, and ADR-027 relies on that (`DESIGN.md:845-847`).
  - So name the mechanism: either a deterministic function registered on the core connection or Dart-side filtering over the keyset pages. List it in the Mechanism ledger.
  - Add a non-ASCII example to the scenario at delta `:134-137` so an ASCII-only implementation fails.
  - D3 is `Chosen by: user`. Only changing the matching itself (for example to NFKC) would go to the owner.
- **S-4 (documentation; carried and extended).**
  - **Filmstrip row:** the note's Keyboard table still reads "Arrows, Enter | filmstrip | Move, view" (`design-note.md:599`). In Compare, Enter activates only a marked row (`:341-342`, D18). Add a "filmstrip (compare)" row.
  - **"Pending" wording:** the note's "A pending decision or export" (`:328-329`) and "decision or export is still pending" (`:350`) predate D12's definition. They can be misread as the Export pending state in the same way round-6 M-1 described. Add a pointer to D12's definition.
- **S-5 (wording; carried from round 6).**
  - D21's refusal still has no exact copy (`design.md:195`, delta `:87` "announces that it cannot be removed while the action is pending"). Every other refusal in the change gives its string.
  - Giving one lets the scenario assert it.
- **S-6 (ownership wording; new).**
  - D1 activates a column by changing `viewer` and its current placement synchronously (`design.md:32`). The design does not say where an inactive column's placement comes from or how it is invalidated.
  - Existing refresh re-reads only the viewer's candidate (`media_session.dart:365-375`), while the grid rows are re-read through the loaded depth (`:337-358`).
  - If an implementation cached each column's `CandidateArtwork` when it was marked, an inactive column hidden externally would not show the D13 mismatch. Activating it would then surface a core `CONFLICT` (`candidates.dart:234-235`) instead of the specified notice. The core guard still holds, so this is not a bypass.
  - Suggested fixes:
    - Name the refreshed grid rows as the source of inactive placements in the State & ownership row (`design.md:304`).
    - Make the scenario "Keep a column that becomes mismatched" (delta `:56-59`) name an inactive column, so its test catches the cached-snapshot variant.
- **S-7 (documentation; new).**
  - The ADR list (`design.md:359`) omits ADR-012 (audit written once in `mutate()`, identity guard triggers) and ADR-018 (nothing is purged). Both govern the two `0007` tables.
  - The design is consistent with both: rows are never deleted, and writes go through `mutate()`.
  - Listing them, and saying whether the `0007` key columns get `*_keep_identity` and `*_no_delete` triggers, settles the row layout before apply. `slot_export_targets` in `0006` set a precedent of having none, so either choice is defensible.
- **S-8 (wording; new).**
  - The Game size requirement says "for a candidate or all compared candidates" (delta `:92`). Neither the design nor the spec says whether the segment and G are available in the artwork-only viewer reached by made-from links (D19), which has no slot footprint.
  - The note's Keyboard table limits G to "review, compare" (`design-note.md:593`), so the intent is already settled.
  - Add "In artwork-only scope the Game size segment is disabled and G does nothing" to D8 or Flow 4, and add an AND line to delta `:103-105`.

## Verdict

There are no Critical or Moderate findings.

- **Ownership:** Game-link ownership is unchanged under ADR-030. Sizing writes stay outside the ADR-031 lease and registry-revision paths.
- **Guards:** Compare reuses the existing decision and export guards without bypassing them.
- **Round 6:** All three Moderate findings are fixed as required.
- **Owner choices:** All four are kept, and no `Chosen by: user` decision is contradicted by the specs, the note or the in-force ADRs.

How the findings divide:
- **Compare/UI decisions the design does not settle:** none remain. S-8's behavior is already settled by the note's Keyboard table. S-3 becomes an owner decision only if the matching semantics change.
- **Wording-only corrections:**
  - S-2, S-4, S-5, S-6 and S-8 (contract or documentation wording)
  - S-7 (documentation)
  - S-1 (contract coverage for codes D2 already defines)
  - S-3 (mechanism wording)
- **Scope:** no finding changes it.

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

<!-- Author: fixed (cite) or rebutted (reason) per finding. A Critical/Moderate rebuttal counts only once marked "accepted by reviewer". -->

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Nywic2NvcGVfcm91bmQiOjcsImV4dGVuZGVkIjp0cnVlLCJsb2ciOlt7InJvdW5kIjoyLCJyZXBhaXJzIjoiUmVjb3JkZWQgYWxsIGVpZ2h0IGV4cGxpY2l0IG93bmVyIGNob2ljZXMuIFVuaWZpZWQgY29tcGFyZSBpZGVudGl0eSB3aXRoIHRoZSBleGlzdGluZyByZXZpZXcgZ3VhcmQsIGZpeGVkIHN0aWxsIGFuZCB0cmFuc2Zvcm0gcnVsZXMsIHNwZWNpZmllZCBzY29wZWQgYXVkaXRlZCB3cml0ZXMgYW5kIHJldmlzaW9uLXplcm8gcmFjZXMsIGRvY3VtZW50ZWQgdGhlIHVuYXZhaWxhYmxlLXBpbiBmaXh0dXJlIGFuZCBsYWJlbCwgYWRkZWQgc2NlbmFyaW9zLCBjaXRlZCBleGlzdGluZyBiZWhhdmlvciwgYW5kIGNvbW1pdHRlZCB0aGUgY2xhcmlmaWVkIGFwcHJvdmVkIGRlc2lnbiBub3RlIGF0IDk3YzVlMmFkLiBSdW4gdGhlIGZ1bGwgY2hlY2tsaXN0IGFmdGVyIFJFVklTRS4ifSx7InJvdW5kIjozLCJyZXBhaXJzIjoiUmVjb3JkZWQgYWxsIHJvdW5kLXR3byBvd25lciBjaG9pY2VzIGluIEQzIGFuZCBEMTEtRDE0IHdpdGggc2NlbmFyaW9zLCBjbGFyaWZpZWQgd3JpdGUgZmVlZGJhY2sgYW5kIG1pc21hdGNoIHJldGVudGlvbiwgYWRkZWQgcmVhZCBmYWlsdXJlIGFuZCBzaG9ydGN1dCBpc29sYXRpb24gY292ZXJhZ2UsIGtlcHQgdGhlIHNsb3QgcmV2aXNpb24gc3RhYmxlLCBjb3JyZWN0ZWQgQzUsIGFuZCBhcHBsaWVkIHdvcmRpbmcgYW5kIEFEUiBzdWdnZXN0aW9ucy4gQXBwcm92ZWQgZGVzaWduIG5vdGUgY29tbWl0dGVkIGFzIDRmMmU0MmE1LiBGdWxsIGNoZWNrbGlzdCBhZnRlciBSRVZJU0UuIn0seyJyb3VuZCI6MywiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJJbXBsZW1lbnQgYXBwcm92ZWQgY29tcGFyZSBrZXlib2FyZCBwYW4sIEdhbWUgc2l6ZSBvdmVyZmxvdywgYW5kIG91dC1vZi1zY29wZSBtYXJrIGJlaGF2aW9yOyBiaW5kIGNvbmZsaWN0IHJldHJpZXMgdG8gdGhlIGFjdGl2ZSBjYW5kaWRhdGUsIGtlZXAgZm9vdHByaW50IGRyYWZ0cyB0aHJvdWdoIHJlZnJlc2gsIGFuZCBjb3ZlciB0aGUgZXhpc3RpbmcgcmVmZXJlbmNlIGxhYmVsIHJ1bGUuIn0seyJyb3VuZCI6NCwicmVwYWlycyI6Ik93bmVyLWF1dGhvcml6ZWQgc2NvcGVkIHJlcGFpcnM6IEQxNS1EMTcgYW5kIHNjZW5hcmlvcyBzZXR0bGUgY29tcGFyZSBrZXlzLCB0cnVlLXNjYWxlIHBhbiwgYW5kIG1hcmtzIG91dHNpZGUgdGhlIGFjdGl2ZSBmaWx0ZXIuIFNjb3BlIHJldHJpZXMgdG8gdGhlaXIgb3JpZ2luYWwgY2FuZGlkYXRlLCByZXRhaW4gZm9vdHByaW50IGRyYWZ0cyB0aHJvdWdoIHJlZnJlc2gsIGFuZCBjb3ZlciB0aGUgYXBwcm92ZWQgcmVmZXJlbmNlIGxhYmVsIHBsYWNlbWVudC4gRnVsbCBDbGF1ZGUgcmV2aWV3IG9mIGFsbCBjdXJyZW50IGFydGlmYWN0cywgaW5jbHVkaW5nIHJlbWFpbmluZyByb3VuZC10aHJlZSBmaW5kaW5ncy4ifSx7InJvdW5kIjo0LCJjaG9pY2UiOiJzY29wZWQtcGFzcyIsImRldGFpbCI6IkltcGxlbWVudCBvd25lci1hcHByb3ZlZCBmaWxtc3RyaXAgZW50cnkgYW5kIG1hcmtpbmcsIG1hZGUtZnJvbSByZXR1cm4gdG8gQ29tcGFyZSwgYW5kIHJldmlldy1vbmx5IGtleXM7IGVuZm9yY2UgYW5kIHRlc3QgdGhlIGFjdGl2ZS1jb2x1bW4gaW52YXJpYW50LiJ9LHsicm91bmQiOjUsInJlcGFpcnMiOiJPd25lci1hdXRob3JpemVkIHNjb3BlZCByZXBhaXJzOiBEMTgtRDIwIGFuZCBzY2VuYXJpb3Mgc2V0dGxlIGZpbG1zdHJpcCBhY3RpdmF0aW9uL21hcmtzLCBtYWRlLWZyb20gcmV0dXJuIHRvIENvbXBhcmUsIGFuZCByZXZpZXctb25seSBrZXlzOyBEMSwgQzkgYW5kIEZsb3cgMiBlbmZvcmNlIHRoZSBhY3RpdmUtY29sdW1uIGludmFyaWFudC4gRnVsbCBDbGF1ZGUgcmV2aWV3IG9mIGFsbCBjdXJyZW50IGFydGlmYWN0cywgaW5jbHVkaW5nIHJlbWFpbmluZyByb3VuZC1mb3VyIGZpbmRpbmdzLiJ9LHsicm91bmQiOjUsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiSW1wbGVtZW50IG93bmVyLWFwcHJvdmVkIGFjdGl2ZS1jb2x1bW4gcmVtb3ZhbCBiZWhhdmlvciBhbmQgU2hpZnQrYXJyb3cgbGlua2VkIHBhbiwgd2l0aCB0ZXN0cyBmb3IgYm90aC4ifSx7InJvdW5kIjo2LCJyZXBhaXJzIjoiT3duZXItYXV0aG9yaXplZCBzY29wZWQgcmVwYWlyczogRDIxIHByZXZlbnRzIGFjdGl2ZSBjb2x1bW4gcmVtb3ZhbCBkdXJpbmcgYSBwZW5kaW5nIGRlY2lzaW9uIG9yIGV4cG9ydCBhbmQgc2VsZWN0cyB0aGUgYWRqYWNlbnQgY29sdW1uIG90aGVyd2lzZSB3aXRob3V0IHJlc2V0dGluZyB6b29tIG9yIHBhbi4gRDE1IHByZXNlcnZlcyBTaGlmdCthcnJvdyBwYW4gYXQgMTYwIGxvZ2ljYWwgcHggcGVyIHByZXNzLCBpbmNsdWRpbmcgaG9yaXpvbnRhbCBvdmVyZmxvdywgd2hpbGUgcGxhaW4gTGVmdC9SaWdodCBhY3RpdmF0ZSBjb2x1bW5zLiBBZGRlZCBib3RoIHRlc3Qgc2NlbmFyaW9zLiBGdWxsIHJldmlldyBvZiBhbGwgY3VycmVudCBhcnRpZmFjdHMuIn0seyJyb3VuZCI6NiwiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJTdGFuZGluZyBvd25lciBhcHByb3ZhbCBmb3Igd29yZGluZyBhbmQgYm9va2tlZXBpbmcgb25seTogZGlzdGluZ3Vpc2ggaW4tZmxpZ2h0IGNvbW1hbmRzIGZyb20gdGhlIGV4aXN0aW5nIEV4cG9ydCBwZW5kaW5nIGxhYmVsOyBzdGF0ZSB0aGUgYXBwcm92ZWQgcmVmZXJlbmNlIGNvbnRhaW4gc2NhbGU7IGNhcnJ5IHRoZSBleGlzdGluZyBwZW5kaW5nLXdyaXRlIGludmFyaWFudC4gTm8gYmVoYXZpb3IsIGNvbnRyYWN0LCBvciBzY29wZSBjaGFuZ2UuIn0seyJyb3VuZCI6NywicmVwYWlycyI6IkFwcGxpZWQgdGhlIHRocmVlIHJlcXVpcmVkIHdvcmRpbmcvYm9va2tlZXBpbmcgY2xhcmlmaWNhdGlvbnM6IGRpc3Rpbmd1aXNoIGluLWZsaWdodCBjb21tYW5kcyBmcm9tIGEgcGVyc2lzdGVudCBFeHBvcnQgcGVuZGluZyBzdGF0dXMsIHN0YXRlIHRoZSBhcHByb3ZlZCByZWZlcmVuY2UncyBleGFjdCBjb250YWluIHNjYWxlIHdpdGggYSB0ZXN0IGV4YW1wbGUsIGFuZCBjYXJyeSB0aGUgYWN0aXZlLXRhcmdldCBpbnZhcmlhbnQgYXMgQzEwLiBUaGlzIHNjb3BlZCByZXBhaXIgdXNlcyB0aGUgc3RhbmRpbmcgb3duZXIgYXBwcm92YWwgYW5kIGRvZXMgbm90IGNoYW5nZSBhbnkgZGVjaXNpb24gY2hvaWNlLiBGdWxsIHJldmlldyBvZiBhbGwgY3VycmVudCBhcnRpZmFjdHM7IGlmIHRoZSB0aHJlZSByZXF1aXJlZCBjaGFuZ2VzIHBhc3MsIHJlY29yZCB0aGUgY29ycmVzcG9uZGluZyBwYXNzaW5nIHZlcmRpY3QuIn1dfQ== -->

## Review progress

- Validated round: 7 (scope round 7)
- Repairs before round 2: "Recorded all eight explicit owner choices. Unified compare identity with the existing review guard, fixed still and transform rules, specified scoped audited writes and revision-zero races, documented the unavailable-pin fixture and label, added scenarios, cited existing behavior, and committed the clarified approved design note at 97c5e2ad. Run the full checklist after REVISE."
- Repairs before round 3: "Recorded all round-two owner choices in D3 and D11-D14 with scenarios, clarified write feedback and mismatch retention, added read failure and shortcut isolation coverage, kept the slot revision stable, corrected C5, and applied wording and ADR suggestions. Approved design note committed as 4f2e42a5. Full checklist after REVISE."
- Owner round 3: `scoped-pass` — "Implement approved compare keyboard pan, Game size overflow, and out-of-scope mark behavior; bind conflict retries to the active candidate, keep footprint drafts through refresh, and cover the existing reference label rule."
- Repairs before round 4: "Owner-authorized scoped repairs: D15-D17 and scenarios settle compare keys, true-scale pan, and marks outside the active filter. Scope retries to their original candidate, retain footprint drafts through refresh, and cover the approved reference label placement. Full Claude review of all current artifacts, including remaining round-three findings."
- Owner round 4: `scoped-pass` — "Implement owner-approved filmstrip entry and marking, made-from return to Compare, and review-only keys; enforce and test the active-column invariant."
- Repairs before round 5: "Owner-authorized scoped repairs: D18-D20 and scenarios settle filmstrip activation/marks, made-from return to Compare, and review-only keys; D1, C9 and Flow 2 enforce the active-column invariant. Full Claude review of all current artifacts, including remaining round-four findings."
- Owner round 5: `scoped-pass` — "Implement owner-approved active-column removal behavior and Shift+arrow linked pan, with tests for both."
- Repairs before round 6: "Owner-authorized scoped repairs: D21 prevents active column removal during a pending decision or export and selects the adjacent column otherwise without resetting zoom or pan. D15 preserves Shift+arrow pan at 160 logical px per press, including horizontal overflow, while plain Left/Right activate columns. Added both test scenarios. Full review of all current artifacts."
- Owner round 6: `scoped-pass` — "Standing owner approval for wording and bookkeeping only: distinguish in-flight commands from the existing Export pending label; state the approved reference contain scale; carry the existing pending-write invariant. No behavior, contract, or scope change."
- Repairs before round 7: "Applied the three required wording/bookkeeping clarifications: distinguish in-flight commands from a persistent Export pending status, state the approved reference's exact contain scale with a test example, and carry the active-target invariant as C10. This scoped repair uses the standing owner approval and does not change any decision choice. Full review of all current artifacts; if the three required changes pass, record the corresponding passing verdict."
