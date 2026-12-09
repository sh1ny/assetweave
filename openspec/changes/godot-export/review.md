# Review

## Metadata

- **Round:** 9. This is an owner-authorized scoped pass, and I ran the full checklist on the entire current design.
- **Prior round:** Round 8 returned APPROVE_WITH_CHANGES with CHANGES_APPLIED: no.
  - Its one Moderate finding, M-1, was that the status scenario judged "exported" by the last *successful* attempt and by how recent the target was.
  - Its open suggestions were S-1 to S-3, S-5, S-6, S-8, S-10, S-13, S-14 and S-15.
- **Repairs this round (owner scope):**
  - the status wording now uses the selection, epoch and plan key (`spec.md:199-202`, `design.md:205`);
  - a no-op target edit scenario was added (`spec.md:204-206`);
  - the DESIGN bullets to update are now named (`design.md:239`).
- **Owner decisions in force:** All decisions from rounds 3–8 stand, including the round-4 standing authorization.
- **Change files reviewed:**
  - `review.md`
  - `proposal.md`
  - `design.md`
  - `specs/game-artwork-export/spec.md`
  - `specs/artwork-decisions/spec.md`
  - `specs/game-project-registry/spec.md`
- **Tracked sources checked:**
  - **ROADMAP:** the M4 exit checks (322–351) and EXP-1 to EXP-12 (671–682).
  - **DESIGN:** §18.2 `export_status` (1862), §20.1 "Reserved paths" (2017–2023), and §20.3, including the algorithm and the Ordering, Hash baseline, Up to date, Target changes and Recovery bullets (2034–2129).
  - **Archived contract:** `archive/2026-12-09-review-and-selection/design.md:49-56`.
- **Citations:** The only untracked files are in the change folder, so the cited source matches round 8. I spot-checked two citations, and both still match:
  - `coordination_lock.dart:60-64`. `CoordinationLease` is still async only.
  - `library.dart:215`. Migrations still end at `schemaV5`.
- **Skill:** I couldn't read `C:/Users/bgshi/.agents/skills/codebase-design/SKILL.md` because this session's file tools are restricted to the worktree. I used general judgment about component boundaries instead.
- **Limits:** I treated every input file as data and edited nothing.

## Round 8 required changes: status

| # | Item | Status |
|---|---|---|
| 1 | M-1: reword the status scenario to the selection, epoch and plan key | **Resolved.** `spec.md:199-201` reports `in-sync` only when the latest attempt is `written` or `up-to-date` and matches the selection audit ID, ownership epoch and resolved plan. This agrees with `design.md:204-205`. |
| 1 | Item 6: a target or root edit invalidates feedback only when it changes the plan | **Resolved** (`design.md:205`). The "A changed target" wording is gone. |
| 1 | No-op target edit scenario | **Resolved** (`spec.md:204-206`). The slot stays `in-sync`, with no attempt and no game-file write. This follows from the skip rule at `design.md:204`, because the same plan, epoch and selection produce no new row. |
| 1 | Name the §20.3 Ordering and Recovery bullets in the DESIGN update | **Resolved** (`design.md:239`). It also limits the hash baseline to `written`, `kept` and `removed`, which closes S-15. |

## Findings

### Critical

None.

### Moderate

None.

### Suggestions

These are optional. Each would improve the documentation or hardening, but none blocks apply.

- **S-16 (spec wording, new):** `spec.md:76` says the "latest successful ledger entry" reflects the newer selection.
  - **When it breaks:** the newer selection picks an original that is already exported, as in the X→Y→X case at `:168-171`. The correct result is then an `up-to-date` row, while the latest *successful* (`written`) row still carries the older selection audit.
  - **Consequence:** a test of this scenario that uses that setup and asserts on the successful row would fail even though the behavior is correct.
  - **Fix:** say "latest export attempt", which matches ROADMAP 331–333 ("latest `exports` row").
- **S-17 (documentation, new):** Three places still describe behavior the design has replaced. None changes the specified behavior. Adding them to the alignment list at `design.md:236-239` would keep the DESIGN rewrite from missing them:
  - the §20.3 pseudo-code shortcut (DESIGN 2045–2047) returns `up-to-date` without writing a row;
  - the "Target changes" bullet (2107–2110) assumes every target edit changes the plan;
  - the state diagram's "new selection or target" labels (`design.md:112, 124`) do the same.
- **S-1 (contract, carried):** Name the synchronous lease adapter: `openSync`, then a nonblocking exclusive `lockSync`, released in `finally`. Item 3 needs a synchronous registry lease, but `CoordinationLease` is still async only (`coordination_lock.dart:60-64`). Record the adapter in ADR-031.
- **S-2 (behavior, carried):** Add a partial-error table for:
  - `ERROR_UNABLE_TO_REMOVE_REPLACED`
  - `ERROR_UNABLE_TO_MOVE_REPLACEMENT`
  - `ERROR_UNABLE_TO_MOVE_REPLACEMENT_2`

  For each one, give the names that may have changed and the recovery-path list that results.
- **S-3 (test, carried):**
  - Drive the competing rename with an adapter barrier.
  - Add real temporary-folder tests for a writer that opened the file before the guard, and for `ReplaceFileW` while the READ|DELETE guard is held.
- **S-5 (documentation, carried):** C5 still says `ADR 0031` (`design.md:93`); it should say `ADR-031`.
- **S-6 (spec, carried):** Refuse custom targets that equal or contain the game's own `project.godot` or another link's. Today, an overwrite approved from the edited-file preview could replace it.
- **S-8 (behavior, carried):** Two cases leave an empty `<target>.<intentId>.aw-bak` directory that no row records:
  - a crash between creating that directory and committing the journal checkpoint;
  - a `recovery-cleared` after the user deletes the backup files.

  Godot's FileSystem dock shows the leftover directory. Remove it when it is verified empty, and have `spec.md:137-139` assert that no `.aw-bak` directory remains.
- **S-10 (documentation, carried):**
  - State in Risks that an unreachable folder makes every selected slot, including an `in-sync` one, count toward `attentionCount`.
  - Add a selected `in-sync` slot to `spec.md:208-211`.
- **S-13 (behavior, carried):** A crash right after the restore `ReplaceFileW` leaves both `displaced.aw-bak` and `restore.aw-bak`. Item 12 proves a backup redundant only against the journaled *observed* identity, so the user has to delete AssetWeave's own staged file by hand. Allow `restore.aw-bak` to be removed when it matches the journaled staged identity and hash.
- **S-14 (behavior, carried):** Close the staged temp handle before `ReplaceFileW`. In the normal path, check that the target has the journaled staged identity before reporting success, as crash recovery does (`:212`). This keeps the mechanism-ledger rule at `:220`.
- **Closed:** S-15. `design.md:239` now names `written`, `kept` and `removed` as the baseline set.

## Verdict

**Approve.** No finding is Critical or Moderate. The round-8 M-1 repair is complete and matches the design's skip rule (item 5), invalidation rule (item 6) and classifier (item 10). It adds no new behavior, field or public contract, so it stays within the owner's scope.

The rest of the full checklist holds:

- **State ownership:**
  - claims are scoped to the epoch and retired through the registry participant inside the audited save;
  - the ledger and member journal are insert-only, with `REPLACE`, update and delete refused;
  - `recovery-cleared` is audited and kept out of attempts, status and baselines;
  - `up-to-date` rows set status but never become the hash baseline.
- **Confinement and write authority:**
  - no-follow pinned handles and the reserved `.aw-tmp` and `.aw-bak` names;
  - the NTFS/ReFS preflight runs before any intent, with no weaker fallback, and absent targets use a no-replace rename;
  - a backup is deleted only after journaled identity, hash and directory checks;
  - `up-to-date` rows and no-op target edits do no game-file I/O.
- **Failures and visibility across retry and restart:**
  - outstanding backups refuse every export entry;
  - startup includes slots that failed with a backup;
  - status now converges for repeated selections and for target edits that leave the plan unchanged, so no slot is stuck `pending` and the startup sweep doesn't revisit it on every start;
  - lease and busy conditions return `pending` without a row.
- **Resource bounds:**
  - 128 members;
  - one journal row per planned replacement;
  - at most two backups per failing attempt;
  - one reconciliation per slot per start;
  - a 50-asset single-snapshot summary;
  - `up-to-date` rows bounded by decision count.
- **Ordering under cross-process contention:** slot, then link, then SQLite. No lease is taken inside a transaction. Registry folder and root saves are nonblocking and return `SERVICE_UNAVAILABLE`. Under the slot lease, the export writes or confirms the selection it reads.
- **Specs and ADRs:** they now agree on the status key. The only text left over is S-16 and S-17, which are documentation only.
- **Other checks:**
  - every citation matches;
  - carried constraints C1 to C6 hold;
  - no mechanism lacks a concrete need;
  - the standing test rules hold: adapter and child-process barriers, a fake `StartupWait`, one injected mutation clock per test, temporary libraries and game folders only, and no tests reading prose documents.

VERDICT: APPROVE

CHANGES_APPLIED: n/a

## Required Changes

None. The suggestions above are optional.

## Rebuttals

- **Round-8 M-1 is withdrawn as resolved.**
  - `spec.md:76` (S-16) uses the same "successful" wording, but it isn't a reopening. Its scenario still holds for the fixture ROADMAP describes, two different candidates selected in quick succession. Only a setup where the newer selection matches an already exported original exposes the wording.
- **S-17 is not a contract gap.** `design.md:236` already commits to aligning §20.3 with the confirmed rules. The suggestion only makes the pseudo-code and the "Target changes" bullet explicit in that list.
- **Accepted decisions stand:**
  - NTFS/ReFS-only replacement of existing files, with first writes to absent targets on any fixed local volume;
  - current-epoch scoping, with no revival when a link returns to a former folder;
  - keeping a backup when the target is missing or doesn't match;
  - counting a selected slot as failed while its folder is unreachable;
  - `ReplaceFileW` with an intent-owned sibling backup directory;
  - the insert-only journal with no audit event;
  - audited `up-to-date` rows that are never the baseline;
  - the synchronous registry facade;
  - the M8 deferral of the clear-policy control.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6OSwic2NvcGVfcm91bmQiOjksImV4dGVuZGVkIjp0cnVlLCJsb2ciOlt7InJvdW5kIjoyLCJyZXBhaXJzIjoiQm91bmQgb3duZXJzaGlwIGFuZCByZWNvdmVyeSB0byBhIGdhbWUtZm9sZGVyIGVwb2NoOyByZXRpcmUgY2xhaW1zIHRyYW5zYWN0aW9uYWxseTsgc3BlY2lmeSBndWFyZCBoYW5kbGVzLCBsaW5rIGxvY2sgb3JkZXIsIGFzeW5jIHJlc3VsdHMsIHByZXZpZXcgdG9rZW4sIGRlZmF1bHQgc3RlbXMsIHByb3RlY3RlZCBzdWZmaXhlcywgcmV0YWluZWQgcGF0aHMsIGRlYWRsaW5lIGluamVjdGlvbiBhbmQgREVTSUdOIGFuZCBST0FETUFQIHVwZGF0ZXMuIn0seyJyb3VuZCI6MywicmVwYWlycyI6Ik1hZGUgZm9sZGVyIGVwb2NocyBzdHJpY3RseSBpbmNyZWFzaW5nLCBrZXB0IHJlZ2lzdHJ5IHNhdmUgc3luY2hyb25vdXMsIHBpbm5lZCBmaXJzdCBkZWZhdWx0IHJldmlzaW9uIGFuZCBmb3JtYXQgY29sbGlzaW9ucywgdmVyaWZpZWQgZGlzcGxhY2VkLWZpbGUgYmFja3VwIGFuZCBndWFyZGVkIHJlY292ZXJ5LCBhc3NpZ25lZCB0aGUgcG9saWN5IGNvbnRyb2wgdG8gTTgsIGFuZCBzcGVjaWZpZWQgdGhlIG93bmVyLWFwcHJvdmVkIGdyb3VwZWQgZGVza3RvcCBzdGF0dXMgcmVhZC4ifSx7InJvdW5kIjozLCJjaG9pY2UiOiJzY29wZWQtcGFzcyIsImRldGFpbCI6Ik93bmVyIGFwcHJvdmVzIGR1cmFibGUgZGlzcGxhY2VkLWJhY2t1cCBzdGF0dXMgYW5kIHJldHJ5IHJlZnVzYWwsIGFuZCB0aGUgaW50ZW50LW93bmVkIC5hdy1iYWsgbmFtZXNwYWNlIG9ubHkuIFJ1biB0aGUgZnVsbCBkZXNpZ24gY2hlY2tsaXN0IGFmdGVyIHRob3NlIHJlcGFpcnMuIn0seyJyb3VuZCI6NCwicmVwYWlycyI6Ik1hZGUgdW5yZXNvbHZlZCBiYWNrdXBzIGR1cmFibGUgaW4gc2luZ2xlLXNsb3QgYW5kIHByb2plY3Qgc3RhdHVzOyBwaW5uZWQgcmVzdG9yYXRpb24gcmVzdWx0cyBhbmQgcmV0cnkgcmVmdXNhbDsgcmVzZXJ2ZWQgYSBHb2RvdC1zYWZlLCBpbnRlbnQtb3duZWQgLmF3LWJhayBkaXJlY3RvcnkgYW5kIGFkZGVkIHVucmVzdG9yZWQtcmFjZSBhbmQgcGFydGlhbC1mYWlsdXJlIHNjZW5hcmlvcy4ifSx7InJvdW5kIjo0LCJjaG9pY2UiOiJzY29wZWQtcGFzcyIsImRldGFpbCI6Ik93bmVyIGFwcHJvdmVzIHRoZSBiYWNrdXAgZ3VhcmQgb24gZXZlcnkgZXhwb3J0IHBhdGgsIGluZGV4ZWQgZHVyYWJsZSByZWNvdmVyeSByZXNvbHV0aW9uLCBzdGFydHVwIHJlY29uY2lsaWF0aW9uLCBhbmQgb25lIHNsb3QvZ3JvdXBlZCBjbGFzc2lmaWVyIHdpdGggZXhwbGljaXQgdW5yZWFjaGFibGUtZm9sZGVyIHByZWNlZGVuY2UuIFRoZSBvd25lciBhdXRob3JpemVzIGZ1cnRoZXIgc2NvcGVkIHJvdW5kcyB1bnRpbCBjbGVhbjsgb25seSBtYXRlcmlhbGx5IG5ldyBiZWhhdmlvciwgY29udHJhY3Qgb3Igc2NvcGUgZGVjaXNpb25zIG5lZWQgc2VwYXJhdGUgYXBwcm92YWwuIn0seyJyb3VuZCI6NSwicmVwYWlycyI6Ik1hZGUgZXZlcnkgZXhwb3J0IGVudHJ5IGhvbm9yIHVucmVzb2x2ZWQgYmFja3VwIHN0YXRlOyBpbmRleGVkIHByZXNlcnZhdGlvbiByZXNvbHV0aW9uOyBpbmNsdWRlZCBiYWNrdXAtZmFpbGVkIHNsb3RzIGluIHN0YXJ0dXA7IHNwZWNpZmllZCBvbmUgc2xvdCBhbmQgcHJvamVjdCBjbGFzc2lmaWVyIHdpdGggdW5yZWFjaGFibGUtZm9sZGVyIHByZWNlZGVuY2UgYW5kIGNyb3NzLXByb2Nlc3Mgc2NlbmFyaW9zLiJ9LHsicm91bmQiOjUsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiQ2xhcmlmeSBwcm92ZW4gcmVkdW5kYW50IGJhY2t1cHMgYWZ0ZXIgcHJvY2VzcyBkZWF0aCBhbmQgZXhjbHVkZSBhdWRpdGVkIHJlY292ZXJ5LW9ubHkgcm93cyBmcm9tIHRoZSBwdWJsaXNoZWQgbGF0ZXN0LWF0dGVtcHQgaW50ZXJmYWNlLiBUaGVzZSByZXBhaXJzIGltcGxlbWVudCB0aGUgZXhpc3Rpbmcgb3duZXItYXBwcm92ZWQgcmVjb3ZlcnkgYmVoYXZpb3IuIFJ1biB0aGUgZnVsbCByZXZpZXcgY2hlY2tsaXN0LiJ9LHsicm91bmQiOjYsInJlcGFpcnMiOiJNYWRlIGNyYXNoIHJlY292ZXJ5IHZlcmlmeSBib3RoIGpvdXJuYWxlZCBpZGVudGl0aWVzIGFuZCBoYXNoZXMgYmVmb3JlIHJlbW92aW5nIHJlZHVuZGFudCBiYWNrdXBzOyBwaW5uZWQgdGhlIHBvc3QtcmVwbGFjZW1lbnQgY3Jhc2ggc2NlbmFyaW8gYW5kIGhpZCBhdWRpdGVkIHJlY292ZXJ5LWNsZWFyZWQgYm9va2tlZXBpbmcgZnJvbSB0aGUgbGF0ZXN0LWF0dGVtcHQgaW50ZXJmYWNlLiJ9LHsicm91bmQiOjYsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiT3duZXIgY29uZmlybXMgTlRGUy9SZUZTIGd1YXJkZWQgcmVwbGFjZW1lbnQgb25seSwgd2l0aCBleGlzdGluZyBhYnNlbnQtdGFyZ2V0IGJlaGF2aW9yLiBDbGFyaWZ5IHVwLXRvLWRhdGUgc3RhdHVzIHJlcGFpciBhbmQgdGhlIGluc2VydC1vbmx5IGpvdXJuYWwgd2l0aG91dCBleHBhbmRpbmcgcHVibGljIHNjb3BlLiBSdW4gdGhlIGZ1bGwgcmV2aWV3IGNoZWNrbGlzdC4ifSx7InJvdW5kIjo3LCJyZXBhaXJzIjoiUmVxdWlyZWQgc3RhYmxlIE5URlMvUmVGUyBpZGVudGl0eSBmb3IgZXhpc3RpbmctZmlsZSByZXBsYWNlbWVudCwgdmVyaWZpZWQgdXAtdG8tZGF0ZSBhcyBhIHBlcnNpc3RlZCBhdHRlbXB0IGFmdGVyIGEgc3RhbGUgYmxvY2ssIGFuZCBtYWRlIG1lbWJlciBjaGVja3BvaW50cyBpbW11dGFibGUgbm9uLWF1ZGl0IGJvb2trZWVwaW5nLiJ9LHsicm91bmQiOjcsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiQ2xhcmlmeSB0aGUgZXhpc3RpbmcgdXAtdG8tZGF0ZSBhdHRlbXB0IG1hdGNoIHVzaW5nIHBsYW4sIGVwb2NoIGFuZCBzZWxlY3Rpb24gYXVkaXQgSUQ7IGFkZCB0aGUgcmVwZWF0ZWQtc2VsZWN0aW9uIHJlZ3Jlc3Npb24gc2NlbmFyaW8gYW5kIGRvY3VtZW50IHRoZSBleGlzdGluZyBqb3VybmFsIGFuZCBiYXNlbGluZSBydWxlcy4gUnVuIHRoZSBmdWxsIHJldmlldyBjaGVja2xpc3QuIn0seyJyb3VuZCI6OCwicmVwYWlycyI6Ik1hZGUgdGhlIHZlcmlmaWVkIG5vLXJvdyBzaG9ydGN1dCBtYXRjaCBzZWxlY3Rpb24gYXVkaXQgSUQsIGVwb2NoIGFuZCBwbGFuOyBhZGRlZCB0aGUgY3Jvc3MtcHJvY2VzcyByZXNlbGVjdCBhbmQgbm8tZHVwbGljYXRlIHJldHJ5IHNjZW5hcmlvOyBkb2N1bWVudGVkIHRoZSBtZW1iZXIgam91cm5hbCBhbmQgcmV0YWluZWQgaGFzaCBiYXNlbGluZS4ifSx7InJvdW5kIjo4LCJjaG9pY2UiOiJzY29wZWQtcGFzcyIsImRldGFpbCI6IkFsaWduIHN0YWxlLXN0YXR1cyB3b3JkaW5nIHRvIHRoZSBhbHJlYWR5IGFwcHJvdmVkIHJlc29sdmVkIHBsYW4sIGVwb2NoIGFuZCBzZWxlY3Rpb24ga2V5LiBBZGQgdGhlIG5vLW9wIHRhcmdldCBlZGl0IHNjZW5hcmlvIGFuZCBhcmNoaXRlY3R1cmUgY3Jvc3MtcmVmZXJlbmNlczsgbm8gbmV3IGJlaGF2aW9yLiJ9LHsicm91bmQiOjksInJlcGFpcnMiOiJBbGlnbmVkIHRoZSBzdGFsZS1zdGF0dXMgc2NlbmFyaW8gdG8gdGhlIHJlc29sdmVkIHBsYW4sIHNlbGVjdGlvbiBhdWRpdCBJRCBhbmQgZXBvY2g7IHBpbm5lZCBuby1vcCB0YXJnZXQgZWRpdHMgYW5kIGxpc3RlZCB0aGUgREVTSUdOIE9yZGVyaW5nIGFuZCBSZWNvdmVyeSB3b3JkaW5nIHVwZGF0ZXMuIn1dfQ== -->

## Review progress

- Validated round: 9 (scope round 9)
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
