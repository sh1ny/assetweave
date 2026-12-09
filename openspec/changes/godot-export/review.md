# Review

## Metadata

- **Round:** 11. This is a scoped recheck of the round-10 M-1 repair, with the full checklist run on the whole amended design. The owner can limit which repairs are made but not what I review.
- **Prior round:** Round 10 returned APPROVE_WITH_CHANGES with one open Moderate finding (M-1). Open suggestions were S-18 to S-25, plus carried S-1 to S-3, S-5, S-6, S-8, S-10, S-13, S-14, S-16 and S-17.
- **Owner decisions in force:** Everything from rounds 3–10. The round-10 owner scope added two reads only: a grouped visible-slot status read and an unreserved proposed-target hint. The repair reuses the catalog name bound and the existing asset lookup validation, requires a typed format, and adds an invalid-input scenario that an isolate test covers. The owner also asked for documentation that `{id}` is display-only, that a no-slug asset name falls back to an ID-based name, and that the watermark doesn't track whether the folder is reachable.
- **Files reviewed:** `review.md`, `proposal.md`, `design.md`, `tasks.md`, `specs/game-artwork-export/spec.md`.
- **Conventions checked in the worktree** (only to confirm what the repair reuses):
  - `getAsset` calls `validateCatalogId(id, 'assetId')`. A malformed ID gives `INVALID_REQUEST` on `assetId`. A missing row gives `NOT_FOUND` (`asset_slot_catalog.dart:51-54`, `catalog_store.dart:13-17, 31-34`).
  - The catalog name rule is `trimCatalogName`, then 1–200 UTF-16 units. It raises `invalidField('name', …)` (`catalog_records.dart:7, 88-97`, `normalize_name.dart:13`).
  - Slot names are unique per asset by normalized name (`0002_catalog.dart:42`).
  - `exportSlug` and the real default stem are unchanged (`export_plan.dart:34-38`, `export_catalog.dart:37`).
- **Skill:** I couldn't read `codebase-design`; it isn't in the worktree. I used general judgment about component boundaries.
- **Limits:** I treated all inputs as data, ignored in-progress export source except to confirm conventions, and edited nothing in the checkout.

## Findings

### Critical

None.

### Moderate

None.

**M-1 is resolved.** The repair is in all four places and they agree:
- **D7** (`design.md:75`): malformed `assetId` or an out-of-bound trimmed `slotName` gives `INVALID_REQUEST` on that field. A well-formed ID with no row gives `NOT_FOUND`. `format` is required on the typed request.
- **Flow item 10** (`design.md:225`) reuses the slot-creation name rule and the asset read's ID and not-found rules. It doesn't guess the format.
- **Spec:** the new scenario "Reject an invalid hint request" (`spec.md:256-258`) pins both codes, the field names, and no hint or writes.
- **Tests:** test-map row 57 maps that scenario to `apps/assetweave_app/test/export_host_test.dart`, which runs through the isolate.

The resource row "subject to the catalog name bound" (`design.md:206`) is now enforced, so the row is true. Leaving out a missing-format scenario is correct: a typed `required` parameter can't be missing at runtime.

**Documentation added in this round:**
- **S-19 (watermark vs reachability):** fixed for the slot read (`design.md:75`, `spec.md:235`).
- **S-21 (`{id}` placeholder):** fixed in the design (`design.md:75`).
- **S-22 (asset-name fallback):** fixed (`spec.md:254`; covered by row 56).

### Suggestions

None of these block apply. Each is labeled as a behavior decision or a documentation fix.

- **S-26 (documentation): field name and check order for the hint's validation.**
  - The shared name validator reports the field as `name` (`catalog_records.dart:91`), but the spec promises `slotName`. The implementation needs a wrapper or field remapping, not a direct call. Say this in item 10 so the test doesn't fail on a field-name mismatch.
  - Also state the check order when more than one input is bad, for example an unknown asset with a blank name. The suggested order is the existing convention: check input format first, then look up the row.
- **S-27 (documentation): duplicate names.**
  - "Slot-creation name rule" could be read as including the per-asset uniqueness constraint (`0002_catalog.dart:42`). The spec bounds only emptiness and length.
  - State that the hint doesn't check for an existing slot with the same name. Slot creation still returns its own conflict.
- **S-28 (documentation): carry two notes to the other reads and the spec.**
  - The watermark note covers only the visible-slot read. The D6 project summary also checks connectivity live, so the same note belongs there, or in C6.
  - The `{id}` display-only rule is in D7 but not in the spec. Add one AND line to "Mark a hint that needs the eventual slot ID" so `decision-ui` gets it from the contract.
- **Still open from round 10, unchanged and not blocking:**
  - S-18: error codes for an invalid batch scope.
  - S-20: payload bound for the batch read.
  - S-23 (behavior): NFKC can expand a name into a slug longer than NTFS allows. This needs an owner decision, or a note in Risks.
  - S-24: "check the saved link at most once" can't be observed in a test.
  - S-25: the command family for the two new reads isn't named in D7 or item 7.
- **Carried, unchanged:** S-1 to S-3, S-5, S-6, S-8, S-10, S-13, S-14, S-16 and S-17.

## Verdict

**Approve.** There are no Critical or Moderate findings.

**Full checklist on the current design:**
- **Earlier decisions:** D1–D6 and C1–C6 are unchanged and consistent with D7.
- **Leases:** the order (slot → link → SQLite) and the registry participant are unaffected. Neither new read takes a lease or writes.
- **State and ownership:** the ledger, member journal and claims tables add no new state.
- **Visible-slot read:** one snapshot and one watermark, the shared classifier filtered to the requested IDs, one connectivity check, and scope rejection before any data is returned.
- **Hint:**
  - Naming and scope: it uses the shared default name rule, is relative to the export root, needs no saved link, and reserves nothing.
  - Inputs: its input contract now matches the existing catalog conventions.
- **Resource bounds:** every new read has a bounded row.
- **Coverage:** each new scenario maps to a test through the real host (rows 53–57). Tasks 3.1–3.3 cover writing, implementing and checking that coverage.
- **Scope:** proposal S1 and the What-changes list match the two owner-approved reads and nothing more.

The remaining items are documentation fixes or the pre-existing S-23 behavior question. None of them affect correctness or the downstream contract enough to block apply.

VERDICT: APPROVE

CHANGES_APPLIED: n/a

## Required Changes

None.

## Rebuttals

- **"Missing format" has no rejection scenario.** This is not a finding. The owner chose a typed request with `format` required. The isolate commands are typed Dart objects, not JSON, so the case can't occur at runtime. The spec rightly leaves it out.
- **A display-only `{id}` path could still be saved as a custom target, because target validation accepts braces.** This is not a finding. The owner chose to fix it with documentation, and the UI is out of scope for this change. S-28 only asks for the rule to appear in the spec as well.
- **The hint accepts names that already exist under the asset.** This is not a finding either. The approved contract says the hint checks no collisions and reserves nothing, and slot creation still enforces uniqueness. S-27 only asks for this to be written down.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6MTEsInNjb3BlX3JvdW5kIjoxMSwiZXh0ZW5kZWQiOnRydWUsImxvZyI6W3sicm91bmQiOjIsInJlcGFpcnMiOiJCb3VuZCBvd25lcnNoaXAgYW5kIHJlY292ZXJ5IHRvIGEgZ2FtZS1mb2xkZXIgZXBvY2g7IHJldGlyZSBjbGFpbXMgdHJhbnNhY3Rpb25hbGx5OyBzcGVjaWZ5IGd1YXJkIGhhbmRsZXMsIGxpbmsgbG9jayBvcmRlciwgYXN5bmMgcmVzdWx0cywgcHJldmlldyB0b2tlbiwgZGVmYXVsdCBzdGVtcywgcHJvdGVjdGVkIHN1ZmZpeGVzLCByZXRhaW5lZCBwYXRocywgZGVhZGxpbmUgaW5qZWN0aW9uIGFuZCBERVNJR04gYW5kIFJPQURNQVAgdXBkYXRlcy4ifSx7InJvdW5kIjozLCJyZXBhaXJzIjoiTWFkZSBmb2xkZXIgZXBvY2hzIHN0cmljdGx5IGluY3JlYXNpbmcsIGtlcHQgcmVnaXN0cnkgc2F2ZSBzeW5jaHJvbm91cywgcGlubmVkIGZpcnN0IGRlZmF1bHQgcmV2aXNpb24gYW5kIGZvcm1hdCBjb2xsaXNpb25zLCB2ZXJpZmllZCBkaXNwbGFjZWQtZmlsZSBiYWNrdXAgYW5kIGd1YXJkZWQgcmVjb3ZlcnksIGFzc2lnbmVkIHRoZSBwb2xpY3kgY29udHJvbCB0byBNOCwgYW5kIHNwZWNpZmllZCB0aGUgb3duZXItYXBwcm92ZWQgZ3JvdXBlZCBkZXNrdG9wIHN0YXR1cyByZWFkLiJ9LHsicm91bmQiOjMsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiT3duZXIgYXBwcm92ZXMgZHVyYWJsZSBkaXNwbGFjZWQtYmFja3VwIHN0YXR1cyBhbmQgcmV0cnkgcmVmdXNhbCwgYW5kIHRoZSBpbnRlbnQtb3duZWQgLmF3LWJhayBuYW1lc3BhY2Ugb25seS4gUnVuIHRoZSBmdWxsIGRlc2lnbiBjaGVja2xpc3QgYWZ0ZXIgdGhvc2UgcmVwYWlycy4ifSx7InJvdW5kIjo0LCJyZXBhaXJzIjoiTWFkZSB1bnJlc29sdmVkIGJhY2t1cHMgZHVyYWJsZSBpbiBzaW5nbGUtc2xvdCBhbmQgcHJvamVjdCBzdGF0dXM7IHBpbm5lZCByZXN0b3JhdGlvbiByZXN1bHRzIGFuZCByZXRyeSByZWZ1c2FsOyByZXNlcnZlZCBhIEdvZG90LXNhZmUsIGludGVudC1vd25lZCAuYXctYmFrIGRpcmVjdG9yeSBhbmQgYWRkZWQgdW5yZXN0b3JlZC1yYWNlIGFuZCBwYXJ0aWFsLWZhaWx1cmUgc2NlbmFyaW9zLiJ9LHsicm91bmQiOjQsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiT3duZXIgYXBwcm92ZXMgdGhlIGJhY2t1cCBndWFyZCBvbiBldmVyeSBleHBvcnQgcGF0aCwgaW5kZXhlZCBkdXJhYmxlIHJlY292ZXJ5IHJlc29sdXRpb24sIHN0YXJ0dXAgcmVjb25jaWxpYXRpb24sIGFuZCBvbmUgc2xvdC9ncm91cGVkIGNsYXNzaWZpZXIgd2l0aCBleHBsaWNpdCB1bnJlYWNoYWJsZS1mb2xkZXIgcHJlY2VkZW5jZS4gVGhlIG93bmVyIGF1dGhvcml6ZXMgZnVydGhlciBzY29wZWQgcm91bmRzIHVudGlsIGNsZWFuOyBvbmx5IG1hdGVyaWFsbHkgbmV3IGJlaGF2aW9yLCBjb250cmFjdCBvciBzY29wZSBkZWNpc2lvbnMgbmVlZCBzZXBhcmF0ZSBhcHByb3ZhbC4ifSx7InJvdW5kIjo1LCJyZXBhaXJzIjoiTWFkZSBldmVyeSBleHBvcnQgZW50cnkgaG9ub3IgdW5yZXNvbHZlZCBiYWNrdXAgc3RhdGU7IGluZGV4ZWQgcHJlc2VydmF0aW9uIHJlc29sdXRpb247IGluY2x1ZGVkIGJhY2t1cC1mYWlsZWQgc2xvdHMgaW4gc3RhcnR1cDsgc3BlY2lmaWVkIG9uZSBzbG90IGFuZCBwcm9qZWN0IGNsYXNzaWZpZXIgd2l0aCB1bnJlYWNoYWJsZS1mb2xkZXIgcHJlY2VkZW5jZSBhbmQgY3Jvc3MtcHJvY2VzcyBzY2VuYXJpb3MuIn0seyJyb3VuZCI6NSwiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJDbGFyaWZ5IHByb3ZlbiByZWR1bmRhbnQgYmFja3VwcyBhZnRlciBwcm9jZXNzIGRlYXRoIGFuZCBleGNsdWRlIGF1ZGl0ZWQgcmVjb3Zlcnktb25seSByb3dzIGZyb20gdGhlIHB1Ymxpc2hlZCBsYXRlc3QtYXR0ZW1wdCBpbnRlcmZhY2UuIFRoZXNlIHJlcGFpcnMgaW1wbGVtZW50IHRoZSBleGlzdGluZyBvd25lci1hcHByb3ZlZCByZWNvdmVyeSBiZWhhdmlvci4gUnVuIHRoZSBmdWxsIHJldmlldyBjaGVja2xpc3QuIn0seyJyb3VuZCI6NiwicmVwYWlycyI6Ik1hZGUgY3Jhc2ggcmVjb3ZlcnkgdmVyaWZ5IGJvdGggam91cm5hbGVkIGlkZW50aXRpZXMgYW5kIGhhc2hlcyBiZWZvcmUgcmVtb3ZpbmcgcmVkdW5kYW50IGJhY2t1cHM7IHBpbm5lZCB0aGUgcG9zdC1yZXBsYWNlbWVudCBjcmFzaCBzY2VuYXJpbyBhbmQgaGlkIGF1ZGl0ZWQgcmVjb3ZlcnktY2xlYXJlZCBib29ra2VlcGluZyBmcm9tIHRoZSBsYXRlc3QtYXR0ZW1wdCBpbnRlcmZhY2UuIn0seyJyb3VuZCI6NiwiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJPd25lciBjb25maXJtcyBOVEZTL1JlRlMgZ3VhcmRlZCByZXBsYWNlbWVudCBvbmx5LCB3aXRoIGV4aXN0aW5nIGFic2VudC10YXJnZXQgYmVoYXZpb3IuIENsYXJpZnkgdXAtdG8tZGF0ZSBzdGF0dXMgcmVwYWlyIGFuZCB0aGUgaW5zZXJ0LW9ubHkgam91cm5hbCB3aXRob3V0IGV4cGFuZGluZyBwdWJsaWMgc2NvcGUuIFJ1biB0aGUgZnVsbCByZXZpZXcgY2hlY2tsaXN0LiJ9LHsicm91bmQiOjcsInJlcGFpcnMiOiJSZXF1aXJlZCBzdGFibGUgTlRGUy9SZUZTIGlkZW50aXR5IGZvciBleGlzdGluZy1maWxlIHJlcGxhY2VtZW50LCB2ZXJpZmllZCB1cC10by1kYXRlIGFzIGEgcGVyc2lzdGVkIGF0dGVtcHQgYWZ0ZXIgYSBzdGFsZSBibG9jaywgYW5kIG1hZGUgbWVtYmVyIGNoZWNrcG9pbnRzIGltbXV0YWJsZSBub24tYXVkaXQgYm9va2tlZXBpbmcuIn0seyJyb3VuZCI6NywiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJDbGFyaWZ5IHRoZSBleGlzdGluZyB1cC10by1kYXRlIGF0dGVtcHQgbWF0Y2ggdXNpbmcgcGxhbiwgZXBvY2ggYW5kIHNlbGVjdGlvbiBhdWRpdCBJRDsgYWRkIHRoZSByZXBlYXRlZC1zZWxlY3Rpb24gcmVncmVzc2lvbiBzY2VuYXJpbyBhbmQgZG9jdW1lbnQgdGhlIGV4aXN0aW5nIGpvdXJuYWwgYW5kIGJhc2VsaW5lIHJ1bGVzLiBSdW4gdGhlIGZ1bGwgcmV2aWV3IGNoZWNrbGlzdC4ifSx7InJvdW5kIjo4LCJyZXBhaXJzIjoiTWFkZSB0aGUgdmVyaWZpZWQgbm8tcm93IHNob3J0Y3V0IG1hdGNoIHNlbGVjdGlvbiBhdWRpdCBJRCwgZXBvY2ggYW5kIHBsYW47IGFkZGVkIHRoZSBjcm9zcy1wcm9jZXNzIHJlc2VsZWN0IGFuZCBuby1kdXBsaWNhdGUgcmV0cnkgc2NlbmFyaW87IGRvY3VtZW50ZWQgdGhlIG1lbWJlciBqb3VybmFsIGFuZCByZXRhaW5lZCBoYXNoIGJhc2VsaW5lLiJ9LHsicm91bmQiOjgsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiQWxpZ24gc3RhbGUtc3RhdHVzIHdvcmRpbmcgdG8gdGhlIGFscmVhZHkgYXBwcm92ZWQgcmVzb2x2ZWQgcGxhbiwgZXBvY2ggYW5kIHNlbGVjdGlvbiBrZXkuIEFkZCB0aGUgbm8tb3AgdGFyZ2V0IGVkaXQgc2NlbmFyaW8gYW5kIGFyY2hpdGVjdHVyZSBjcm9zcy1yZWZlcmVuY2VzOyBubyBuZXcgYmVoYXZpb3IuIn0seyJyb3VuZCI6OSwicmVwYWlycyI6IkFsaWduZWQgdGhlIHN0YWxlLXN0YXR1cyBzY2VuYXJpbyB0byB0aGUgcmVzb2x2ZWQgcGxhbiwgc2VsZWN0aW9uIGF1ZGl0IElEIGFuZCBlcG9jaDsgcGlubmVkIG5vLW9wIHRhcmdldCBlZGl0cyBhbmQgbGlzdGVkIHRoZSBERVNJR04gT3JkZXJpbmcgYW5kIFJlY292ZXJ5IHdvcmRpbmcgdXBkYXRlcy4ifSx7InJvdW5kIjoxMCwicmVwYWlycyI6IkQ3IG93bmVyLWFwcHJvdmVkIGFtZW5kbWVudDogdHdvIHR5cGVkIGRlc2t0b3AgcmVhZHMsIHNoYXJlZCBjbGFzc2lmaWNhdGlvbiBhbmQgbmFtZSBydWxlcywgYm91bmRzLCBhbmQgZm91ciBuZXcgc2NlbmFyaW9zIG1hcHBlZCB0byBpc29sYXRlIHRlc3RzLiJ9LHsicm91bmQiOjEwLCJjaG9pY2UiOiJzY29wZWQtcGFzcyIsImRldGFpbCI6Ik1ha2UgZXhwbGljaXQgdGhlIGFwcHJvdmVkIHByb3Bvc2VkIGNhdGFsb2cgbmFtZSwgZXhpc3RpbmcgYXNzZXQsIGFuZCByZXF1aXJlZCB0eXBlZCBmb3JtYXQ6IHJldXNlIGNhdGFsb2cgdmFsaWRhdGlvbiBhbmQgYWRkIGFuIGludmFsaWQtaW5wdXQgc2NlbmFyaW8uIENsYXJpZnkgdGhhdCB0aGUgSUQgdG9rZW4gaXMgZGlzcGxheS1vbmx5IGFuZCB0aGUgd2F0ZXJtYXJrIGNvdmVycyBjYXRhbG9nIHN0YXRlLCBub3QgZHJpdmUgcmVhY2hhYmlsaXR5LiJ9LHsicm91bmQiOjExLCJyZXBhaXJzIjoiRDcgZXhwbGljaXRseSByZXVzZXMgZXhpc3RpbmcgY2F0YWxvZyB2YWxpZGF0aW9uLCByZXF1aXJlcyB0eXBlZCBmb3JtYXQsIGFkZHMgdGhlIGludmFsaWQtaW5wdXQgdGVzdCwgYW5kIGNsYXJpZmllcyB0aGUgSUQgaGludCBhbmQgY2F0YWxvZyB3YXRlcm1hcmsuIn1dfQ== -->

## Review progress

- Validated round: 11 (scope round 11)
- Repairs before round 2: "Bound ownership and recovery to a game-folder epoch; retire claims transactionally; specify guard handles, link lock order, async results, preview token, default stems, protected suffixes, retained paths, deadline injection and DESIGN and ROADMAP updates."
- Repairs before round 3: "Made folder epochs strictly increasing, kept registry save synchronous, pinned first default revision and format collisions, verified displaced-file backup and guarded recovery, assigned the policy control to M8, and specified the owner-approved grouped desktop status read."
- Owner round 3: `scoped-pass` — "Owner approves durable displaced-backup status and retry refusal, and the intent-owned .aw-bak namespace only. Run the full design checklist after those repairs."
- Repairs before round 4: "Made unresolved backups durable in single-slot and project status; pinned restoration results and retry refusal; reserved a Godot-safe, intent-owned .aw-bak directory and added unrestored-race and partial-failure scenarios."
- Owner round 4: `scoped-pass` — "Owner approves the backup guard on every export path, indexed durable recovery resolution, startup reconciliation, and one slot/grouped classifier with explicit unreachable-folder precedence. The owner authorizes further scoped rounds until clean; only materially new behavior, contract or scope decisions need separate approval."
- Repairs before round 5: "Made every export entry honor unresolved backup state; indexed preservation resolution; included backup-failed slots in startup; specified one slot and project classifier with unreachable-folder precedence and cross-process scenarios."
- Owner round 5: `scoped-pass` — "Clarify proven redundant backups after process death and exclude audited recovery-only rows from the published latest-attempt interface. These repairs implement the existing owner-approved recovery behavior. Run the full review checklist."
- Repairs before round 6: "Made crash recovery verify both journaled identities and hashes before removing redundant backups; pinned the post-replacement crash scenario and hid audited recovery-cleared bookkeeping from the latest-attempt interface."
- Owner round 6: `scoped-pass` — "Owner confirms NTFS/ReFS guarded replacement only, with existing absent-target behavior. Clarify up-to-date status repair and the insert-only journal without expanding public scope. Run the full review checklist."
- Repairs before round 7: "Required stable NTFS/ReFS identity for existing-file replacement, verified up-to-date as a persisted attempt after a stale block, and made member checkpoints immutable non-audit bookkeeping."
- Owner round 7: `scoped-pass` — "Clarify the existing up-to-date attempt match using plan, epoch and selection audit ID; add the repeated-selection regression scenario and document the existing journal and baseline rules. Run the full review checklist."
- Repairs before round 8: "Made the verified no-row shortcut match selection audit ID, epoch and plan; added the cross-process reselect and no-duplicate retry scenario; documented the member journal and retained hash baseline."
- Owner round 8: `scoped-pass` — "Align stale-status wording to the already approved resolved plan, epoch and selection key. Add the no-op target edit scenario and architecture cross-references; no new behavior."
- Repairs before round 9: "Aligned the stale-status scenario to the resolved plan, selection audit ID and epoch; pinned no-op target edits and listed the DESIGN Ordering and Recovery wording updates."
- Repairs before round 10: "D7 owner-approved amendment: two typed desktop reads, shared classification and name rules, bounds, and four new scenarios mapped to isolate tests."
- Owner round 10: `scoped-pass` — "Make explicit the approved proposed catalog name, existing asset, and required typed format: reuse catalog validation and add an invalid-input scenario. Clarify that the ID token is display-only and the watermark covers catalog state, not drive reachability."
- Repairs before round 11: "D7 explicitly reuses existing catalog validation, requires typed format, adds the invalid-input test, and clarifies the ID hint and catalog watermark."
