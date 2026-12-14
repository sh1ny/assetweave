I've finished reading everything and am writing up the round-13 review now.

# Review

## Metadata

- **Round:** 13. This was a full FULL-tier checklist on the whole amended design, not just a check of the round-12 fixes.
- **Prior round:** Round 12 returned APPROVE_WITH_CHANGES with M-1 and M-2. Suggestions S-29 to S-32 were open, along with the carried suggestions.
- **What I read:**
  - Change files: `review.md`, `proposal.md`, `design.md`, `tasks.md`, and the delta specs `game-artwork-export`, `artwork-decisions` and `game-project-registry`.
  - DESIGN.md: ADR-031 (`DESIGN.md:928-950`), §9.6 (`DESIGN.md:1138-1145`), §18.2 (`DESIGN.md:1926-1932`) and §20.3 (`DESIGN.md:2109-2152`).
  - Conventions only: `game_project_registry.dart:157-288` and `export_migration_test.dart:153-211`.
- **Limits:** I edited nothing in the checkout. The policy code is still the old version (`setClearPolicy` takes no lease, `game_project_registry.dart:254-288`). That's expected, because task 4.1 comes after the gate.

## Round-12 findings

- **M-1: resolved.**
  - D5's Choice (`design.md:56`) now gives actual clear-policy changes the exclusive nonblocking link lease, with `SERVICE_UNAVAILABLE` and no writes when the lease is held. It also says an identical policy at the current revision takes no lease, and a stale revision is a conflict even for the same policy.
  - "Chosen by" (`:61`) records the owner's approval.
  - The D5 summary row (`:90`) now reads "Ordered link leases for destination and policy changes".
  - These agree with item 3 (`:214`), ADR-031 (`DESIGN.md:932-935, 941-943`) and §9.6 (`DESIGN.md:1142-1145`).
- **M-2: resolved.** "Refuse a stale policy edit" (`specs/game-project-registry/spec.md:15-17`) now covers a stale revision for either the current policy or a different one. The result is `CONFLICT` with no change to the link, its audit history or game files. An implementation that checks for a no-op first would now fail this scenario.
- **Process scenario: matches the owner's terms** (`spec.md:23-27`):
  - A clear in another process holds the shared lease and is paused before file removal.
  - A policy change returns `SERVICE_UNAVAILABLE` and changes no policy, audit history or files.
  - An identical save stays an audit-free no-op.
  - After the lease is released, a new policy can be saved without touching files.
  - Once resumed, the clear finishes under the policy it read.
- **Tables and task: all match.**
  - State & ownership (`design.md:172`) names the exclusive link lease for destination or policy changes.
  - Failure & visibility (`:188`) adds the busy-lease row.
  - Risks (`:246`) records the busy window and the M8 retry.
  - Item 8 (`:221`) specifies the separate paused process.
  - Task 4.1 (`tasks.md:88`) names the barrier, the stale-identical case and the ADR-031/§9.6 commit, and marks the scenario green.
- **S-29 to S-32:** all addressed.

## Full checklist

- **Leases and locks:**
  - The global order slot → link → SQLite is unchanged.
  - Policy saves reuse `game-<linkId>.lock` in exclusive nonblocking mode and never wait for a slot (C5), so there's no deadlock path.
  - The order is: check the revision, then test for a no-op, then take the lease, then recheck the revision in the transaction. No code takes a lease while a transaction is open.
  - The no-op read outside the lease is safe: the in-transaction revision recheck catches any write that slips in between.
- **SQLite during file I/O:**
  - A policy save does no game-file I/O.
  - A clear holds only the OS shared lease from reading the policy through its outcome.
  - SQLite still commits before file writes (ADR-031).
- **Earlier decisions:**
  - D1–D7 and C1–C6 are consistent with each other.
  - ADR-031 was amended on the unshipped branch, which is fine.
  - The proposal's registry capability line and S1 already cover the clear policy, so there's no scope drift.
- **The two approved typed decision-UI reads are still in place (owner check):**
  - D7 (`design.md:71-79`) and its summary row (`:92`).
  - Spec requirements "Read export status for visible slots" and "Preview a default target before creating a slot" (`specs/game-artwork-export/spec.md:227-258`).
  - Test-map rows 53–57 (`tasks.md:53-57`), all green.
  - Resource bounds (`design.md:206-207`).
  - DESIGN §18.2 (`DESIGN.md:1929-1932`).
  - Proposal "What changes" and S1.
- **State, bounds and coverage:**
  - There is no new persisted state and no unbounded work.
  - Every registry scenario maps to a test.
  - Row 62 is correctly red, pending task 4.1.
  - The Failure & visibility, state diagram and Resource bounds tables stay consistent.

## Findings

### Critical

None.

### Moderate

None.

### Suggestions

None of these block apply.

- **S-33 (tasks): row 61 says green, but its test doesn't cover the new stale-identical case.**
  - `tasks.md:61` marks row 61 green.
  - Its test (`export_migration_test.dart:189-211`) only submits a stale revision with a *different* policy (`removeUnmodified` against the default `keep`). The scenario now also covers the stale-identical case.
  - Task 4.1 already says to add that case, so this is only a bookkeeping gap.
  - When task 4.1 runs, either mark row 61 red until it's done or note it as "green (stale-identical case pending 4.1)".
- **S-34 (documentation):** D5's "Chosen by" (`design.md:61`) says the approval came "after KintsugiReview on PR #32", while the review log records the owner decision through Orca in round 12. Both may be true. If not, align the wording so the source of the approval is unambiguous.
- **S-35 (documentation):** the WHEN at `spec.md:24` could read "a clear running in another process holds the shared link lease and is paused before file removal". That ties the lease holder to the clear without having to infer it.
- **Still open from round 11:** S-26, S-27 and S-28.
- **Still open from round 10:** S-18, S-20, S-23, S-24 and S-25.
- **Carried, unchanged:** S-1 to S-3, S-5, S-6, S-8, S-10, S-13, S-14, S-16 and S-17.

## Verdict

The round-12 Moderate findings are resolved, the full checklist turns up no Critical or Moderate issues, and every still-open suggestion is documentation or test bookkeeping. Implementing the policy lease after the gate (task 4.1, row 62 red) is consistent with the owner's plan.

VERDICT: APPROVE
CHANGES_APPLIED: n/a

## Rebuttals

- **"Row 61 is green, so the stale-identical guard is already implemented."** This is not a blocker. `MutationEngine` probably runs `checkRevisions` before `unchanged`, which would make the current code pass. But the test doesn't exercise the case yet, so I've only recorded it as S-33.
- **"The policy implementation doesn't take a lease yet"** (`game_project_registry.dart:254-288`). This is not a finding at the design gate. Task 4.1 is open, and the owner put the code after the gate.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6MTMsInNjb3BlX3JvdW5kIjoxMywiZXh0ZW5kZWQiOnRydWUsImxvZyI6W3sicm91bmQiOjIsInJlcGFpcnMiOiJCb3VuZCBvd25lcnNoaXAgYW5kIHJlY292ZXJ5IHRvIGEgZ2FtZS1mb2xkZXIgZXBvY2g7IHJldGlyZSBjbGFpbXMgdHJhbnNhY3Rpb25hbGx5OyBzcGVjaWZ5IGd1YXJkIGhhbmRsZXMsIGxpbmsgbG9jayBvcmRlciwgYXN5bmMgcmVzdWx0cywgcHJldmlldyB0b2tlbiwgZGVmYXVsdCBzdGVtcywgcHJvdGVjdGVkIHN1ZmZpeGVzLCByZXRhaW5lZCBwYXRocywgZGVhZGxpbmUgaW5qZWN0aW9uIGFuZCBERVNJR04gYW5kIFJPQURNQVAgdXBkYXRlcy4ifSx7InJvdW5kIjozLCJyZXBhaXJzIjoiTWFkZSBmb2xkZXIgZXBvY2hzIHN0cmljdGx5IGluY3JlYXNpbmcsIGtlcHQgcmVnaXN0cnkgc2F2ZSBzeW5jaHJvbm91cywgcGlubmVkIGZpcnN0IGRlZmF1bHQgcmV2aXNpb24gYW5kIGZvcm1hdCBjb2xsaXNpb25zLCB2ZXJpZmllZCBkaXNwbGFjZWQtZmlsZSBiYWNrdXAgYW5kIGd1YXJkZWQgcmVjb3ZlcnksIGFzc2lnbmVkIHRoZSBwb2xpY3kgY29udHJvbCB0byBNOCwgYW5kIHNwZWNpZmllZCB0aGUgb3duZXItYXBwcm92ZWQgZ3JvdXBlZCBkZXNrdG9wIHN0YXR1cyByZWFkLiJ9LHsicm91bmQiOjMsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiT3duZXIgYXBwcm92ZXMgZHVyYWJsZSBkaXNwbGFjZWQtYmFja3VwIHN0YXR1cyBhbmQgcmV0cnkgcmVmdXNhbCwgYW5kIHRoZSBpbnRlbnQtb3duZWQgLmF3LWJhayBuYW1lc3BhY2Ugb25seS4gUnVuIHRoZSBmdWxsIGRlc2lnbiBjaGVja2xpc3QgYWZ0ZXIgdGhvc2UgcmVwYWlycy4ifSx7InJvdW5kIjo0LCJyZXBhaXJzIjoiTWFkZSB1bnJlc29sdmVkIGJhY2t1cHMgZHVyYWJsZSBpbiBzaW5nbGUtc2xvdCBhbmQgcHJvamVjdCBzdGF0dXM7IHBpbm5lZCByZXN0b3JhdGlvbiByZXN1bHRzIGFuZCByZXRyeSByZWZ1c2FsOyByZXNlcnZlZCBhIEdvZG90LXNhZmUsIGludGVudC1vd25lZCAuYXctYmFrIGRpcmVjdG9yeSBhbmQgYWRkZWQgdW5yZXN0b3JlZC1yYWNlIGFuZCBwYXJ0aWFsLWZhaWx1cmUgc2NlbmFyaW9zLiJ9LHsicm91bmQiOjQsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiT3duZXIgYXBwcm92ZXMgdGhlIGJhY2t1cCBndWFyZCBvbiBldmVyeSBleHBvcnQgcGF0aCwgaW5kZXhlZCBkdXJhYmxlIHJlY292ZXJ5IHJlc29sdXRpb24sIHN0YXJ0dXAgcmVjb25jaWxpYXRpb24sIGFuZCBvbmUgc2xvdC9ncm91cGVkIGNsYXNzaWZpZXIgd2l0aCBleHBsaWNpdCB1bnJlYWNoYWJsZS1mb2xkZXIgcHJlY2VkZW5jZS4gVGhlIG93bmVyIGF1dGhvcml6ZXMgZnVydGhlciBzY29wZWQgcm91bmRzIHVudGlsIGNsZWFuOyBvbmx5IG1hdGVyaWFsbHkgbmV3IGJlaGF2aW9yLCBjb250cmFjdCBvciBzY29wZSBkZWNpc2lvbnMgbmVlZCBzZXBhcmF0ZSBhcHByb3ZhbC4ifSx7InJvdW5kIjo1LCJyZXBhaXJzIjoiTWFkZSBldmVyeSBleHBvcnQgZW50cnkgaG9ub3IgdW5yZXNvbHZlZCBiYWNrdXAgc3RhdGU7IGluZGV4ZWQgcHJlc2VydmF0aW9uIHJlc29sdXRpb247IGluY2x1ZGVkIGJhY2t1cC1mYWlsZWQgc2xvdHMgaW4gc3RhcnR1cDsgc3BlY2lmaWVkIG9uZSBzbG90IGFuZCBwcm9qZWN0IGNsYXNzaWZpZXIgd2l0aCB1bnJlYWNoYWJsZS1mb2xkZXIgcHJlY2VkZW5jZSBhbmQgY3Jvc3MtcHJvY2VzcyBzY2VuYXJpb3MuIn0seyJyb3VuZCI6NSwiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJDbGFyaWZ5IHByb3ZlbiByZWR1bmRhbnQgYmFja3VwcyBhZnRlciBwcm9jZXNzIGRlYXRoIGFuZCBleGNsdWRlIGF1ZGl0ZWQgcmVjb3Zlcnktb25seSByb3dzIGZyb20gdGhlIHB1Ymxpc2hlZCBsYXRlc3QtYXR0ZW1wdCBpbnRlcmZhY2UuIFRoZXNlIHJlcGFpcnMgaW1wbGVtZW50IHRoZSBleGlzdGluZyBvd25lci1hcHByb3ZlZCByZWNvdmVyeSBiZWhhdmlvci4gUnVuIHRoZSBmdWxsIHJldmlldyBjaGVja2xpc3QuIn0seyJyb3VuZCI6NiwicmVwYWlycyI6Ik1hZGUgY3Jhc2ggcmVjb3ZlcnkgdmVyaWZ5IGJvdGggam91cm5hbGVkIGlkZW50aXRpZXMgYW5kIGhhc2hlcyBiZWZvcmUgcmVtb3ZpbmcgcmVkdW5kYW50IGJhY2t1cHM7IHBpbm5lZCB0aGUgcG9zdC1yZXBsYWNlbWVudCBjcmFzaCBzY2VuYXJpbyBhbmQgaGlkIGF1ZGl0ZWQgcmVjb3ZlcnktY2xlYXJlZCBib29ra2VlcGluZyBmcm9tIHRoZSBsYXRlc3QtYXR0ZW1wdCBpbnRlcmZhY2UuIn0seyJyb3VuZCI6NiwiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJPd25lciBjb25maXJtcyBOVEZTL1JlRlMgZ3VhcmRlZCByZXBsYWNlbWVudCBvbmx5LCB3aXRoIGV4aXN0aW5nIGFic2VudC10YXJnZXQgYmVoYXZpb3IuIENsYXJpZnkgdXAtdG8tZGF0ZSBzdGF0dXMgcmVwYWlyIGFuZCB0aGUgaW5zZXJ0LW9ubHkgam91cm5hbCB3aXRob3V0IGV4cGFuZGluZyBwdWJsaWMgc2NvcGUuIFJ1biB0aGUgZnVsbCByZXZpZXcgY2hlY2tsaXN0LiJ9LHsicm91bmQiOjcsInJlcGFpcnMiOiJSZXF1aXJlZCBzdGFibGUgTlRGUy9SZUZTIGlkZW50aXR5IGZvciBleGlzdGluZy1maWxlIHJlcGxhY2VtZW50LCB2ZXJpZmllZCB1cC10by1kYXRlIGFzIGEgcGVyc2lzdGVkIGF0dGVtcHQgYWZ0ZXIgYSBzdGFsZSBibG9jaywgYW5kIG1hZGUgbWVtYmVyIGNoZWNrcG9pbnRzIGltbXV0YWJsZSBub24tYXVkaXQgYm9va2tlZXBpbmcuIn0seyJyb3VuZCI6NywiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJDbGFyaWZ5IHRoZSBleGlzdGluZyB1cC10by1kYXRlIGF0dGVtcHQgbWF0Y2ggdXNpbmcgcGxhbiwgZXBvY2ggYW5kIHNlbGVjdGlvbiBhdWRpdCBJRDsgYWRkIHRoZSByZXBlYXRlZC1zZWxlY3Rpb24gcmVncmVzc2lvbiBzY2VuYXJpbyBhbmQgZG9jdW1lbnQgdGhlIGV4aXN0aW5nIGpvdXJuYWwgYW5kIGJhc2VsaW5lIHJ1bGVzLiBSdW4gdGhlIGZ1bGwgcmV2aWV3IGNoZWNrbGlzdC4ifSx7InJvdW5kIjo4LCJyZXBhaXJzIjoiTWFkZSB0aGUgdmVyaWZpZWQgbm8tcm93IHNob3J0Y3V0IG1hdGNoIHNlbGVjdGlvbiBhdWRpdCBJRCwgZXBvY2ggYW5kIHBsYW47IGFkZGVkIHRoZSBjcm9zcy1wcm9jZXNzIHJlc2VsZWN0IGFuZCBuby1kdXBsaWNhdGUgcmV0cnkgc2NlbmFyaW87IGRvY3VtZW50ZWQgdGhlIG1lbWJlciBqb3VybmFsIGFuZCByZXRhaW5lZCBoYXNoIGJhc2VsaW5lLiJ9LHsicm91bmQiOjgsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiQWxpZ24gc3RhbGUtc3RhdHVzIHdvcmRpbmcgdG8gdGhlIGFscmVhZHkgYXBwcm92ZWQgcmVzb2x2ZWQgcGxhbiwgZXBvY2ggYW5kIHNlbGVjdGlvbiBrZXkuIEFkZCB0aGUgbm8tb3AgdGFyZ2V0IGVkaXQgc2NlbmFyaW8gYW5kIGFyY2hpdGVjdHVyZSBjcm9zcy1yZWZlcmVuY2VzOyBubyBuZXcgYmVoYXZpb3IuIn0seyJyb3VuZCI6OSwicmVwYWlycyI6IkFsaWduZWQgdGhlIHN0YWxlLXN0YXR1cyBzY2VuYXJpbyB0byB0aGUgcmVzb2x2ZWQgcGxhbiwgc2VsZWN0aW9uIGF1ZGl0IElEIGFuZCBlcG9jaDsgcGlubmVkIG5vLW9wIHRhcmdldCBlZGl0cyBhbmQgbGlzdGVkIHRoZSBERVNJR04gT3JkZXJpbmcgYW5kIFJlY292ZXJ5IHdvcmRpbmcgdXBkYXRlcy4ifSx7InJvdW5kIjoxMCwicmVwYWlycyI6IkQ3IG93bmVyLWFwcHJvdmVkIGFtZW5kbWVudDogdHdvIHR5cGVkIGRlc2t0b3AgcmVhZHMsIHNoYXJlZCBjbGFzc2lmaWNhdGlvbiBhbmQgbmFtZSBydWxlcywgYm91bmRzLCBhbmQgZm91ciBuZXcgc2NlbmFyaW9zIG1hcHBlZCB0byBpc29sYXRlIHRlc3RzLiJ9LHsicm91bmQiOjEwLCJjaG9pY2UiOiJzY29wZWQtcGFzcyIsImRldGFpbCI6Ik1ha2UgZXhwbGljaXQgdGhlIGFwcHJvdmVkIHByb3Bvc2VkIGNhdGFsb2cgbmFtZSwgZXhpc3RpbmcgYXNzZXQsIGFuZCByZXF1aXJlZCB0eXBlZCBmb3JtYXQ6IHJldXNlIGNhdGFsb2cgdmFsaWRhdGlvbiBhbmQgYWRkIGFuIGludmFsaWQtaW5wdXQgc2NlbmFyaW8uIENsYXJpZnkgdGhhdCB0aGUgSUQgdG9rZW4gaXMgZGlzcGxheS1vbmx5IGFuZCB0aGUgd2F0ZXJtYXJrIGNvdmVycyBjYXRhbG9nIHN0YXRlLCBub3QgZHJpdmUgcmVhY2hhYmlsaXR5LiJ9LHsicm91bmQiOjExLCJyZXBhaXJzIjoiRDcgZXhwbGljaXRseSByZXVzZXMgZXhpc3RpbmcgY2F0YWxvZyB2YWxpZGF0aW9uLCByZXF1aXJlcyB0eXBlZCBmb3JtYXQsIGFkZHMgdGhlIGludmFsaWQtaW5wdXQgdGVzdCwgYW5kIGNsYXJpZmllcyB0aGUgSUQgaGludCBhbmQgY2F0YWxvZyB3YXRlcm1hcmsuIn0seyJyb3VuZCI6MTIsInJlcGFpcnMiOiJPd25lciBhcHByb3ZlZCBhY3R1YWwgcG9saWN5IHVwZGF0ZXMgdGFraW5nIHRoZSBleGlzdGluZyBleGNsdXNpdmUgbGluayBsZWFzZTsgY3VycmVudC1yZXZpc2lvbiBuby1vcCBzdGF5cyBsZWFzZS1mcmVlLiBBZGQgYSB0d28tcHJvY2VzcyBjbGVhciByYWNlIHJlZ3Jlc3Npb24uIn0seyJyb3VuZCI6MTIsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiQ2FycnkgdGhlIGFwcHJvdmVkIHBvbGljeS1sZWFzZSBiZWhhdmlvciBpbnRvIEQ1IGFuZCBpdHMgc3VtbWFyeSwgcGluIHRoZSBhcHByb3ZlZCBzdGFsZS1pZGVudGljYWwgZ3VhcmQgaW4gdGhlIGV4aXN0aW5nIHNjZW5hcmlvIGFuZCB0ZXN0IHBsYW4sIGFuZCBhbGlnbiB0aGUgcHJvY2VzcyBiYXJyaWVyLCB2aXNpYmlsaXR5LCBhbmQgcmV0cnkgZG9jdW1lbnRhdGlvbi4gTm8gbmV3IGJlaGF2aW9yIG9yIHNjb3BlLiJ9LHsicm91bmQiOjEzLCJyZXBhaXJzIjoiRDUgYW5kIGl0cyBzdW1tYXJ5IG5hbWUgdGhlIG93bmVyLWFwcHJvdmVkIHBvbGljeSBsZWFzZTsgdGhlIHN0YWxlLWlkZW50aWNhbCBndWFyZCwgcHJvY2VzcyBiYXJyaWVyLCB0YXNrLCBhbmQgYnVzeSB2aXNpYmlsaXR5IG5vdyBhZ3JlZS4ifV19 -->

## Review progress

- Validated round: 13 (scope round 13)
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
- Repairs before round 12: "Owner approved actual policy updates taking the existing exclusive link lease; current-revision no-op stays lease-free. Add a two-process clear race regression."
- Owner round 12: `scoped-pass` — "Carry the approved policy-lease behavior into D5 and its summary, pin the approved stale-identical guard in the existing scenario and test plan, and align the process barrier, visibility, and retry documentation. No new behavior or scope."
- Repairs before round 13: "D5 and its summary name the owner-approved policy lease; the stale-identical guard, process barrier, task, and busy visibility now agree."
