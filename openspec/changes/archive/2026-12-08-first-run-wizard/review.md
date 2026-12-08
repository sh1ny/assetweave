# Review

## Metadata

- **Round:** 8 (full review at the owner checkpoint after the round 7 copy-only `scoped-pass`)
- **Prior round:** Round 7 returned APPROVE_WITH_CHANGES with one finding, M1: the Discard scenario did not forbid the misleading copy. It listed three Required Changes and left suggestions S1–S3. `CHANGES_APPLIED: no`.
- **Reviewer:** fresh-context subagent (Claude Agent SDK, claude-opus-5-5)
- **Reviewed:**
  - **Change artifacts:**
    - `proposal.md`, `design.md`, `tasks.md`, `review.md`
    - `specs/desktop-setup/spec.md`, `specs/desktop-workbench/spec.md`, `specs/library-storage/spec.md`, `specs/mcp-stdio/spec.md`, `specs/project-catalog/spec.md`
  - **Source re-read against the cited ranges and claims:**
    - `apps/assetweave_app/lib/main.dart:1-75`
    - `apps/assetweave_app/lib/src/preferences.dart:19-97`
    - `apps/assetweave_app/lib/src/catalog_session.dart:100-149`
    - `apps/assetweave_app/lib/src/setup_wizard.dart:382-440`
    - `apps/assetweave_app/lib/src/setup_startup.dart:304-335`
    - `apps/assetweave_app/lib/src/setup_finish.dart:110-139`
    - `packages/assetweave_core/lib/src/desktop_ownership.dart:20-104`
    - `packages/assetweave_core/lib/src/library.dart:85-204,360-424`
    - `packages/assetweave_core/lib/src/asset_weave.dart:38-155`
    - `packages/assetweave_core/lib/src/agent_config/agent_config.dart:95-237`
    - `packages/assetweave_core/lib/src/projects.dart:200-247`
    - `packages/assetweave_core/lib/src/mutation/mutation.dart:75-129`
    - `packages/assetweave_core/lib/src/game_project_registry.dart:135-180`
    - `packages/assetweave_core/lib/src/store/migrations/0004_game_projects.dart:1-20`
    - `apps/assetweave_mcp/bin/assetweave_mcp.dart:1-85`
    - `apps/assetweave_mcp/lib/src/server.dart:1-25`
    - `tool/release.dart:134-141`
    - The app test tree, searched for the Discard copy (no matches; the tests for group 5 are not written yet)
  - **Carried forward from round 6:**
    - `library_security.dart:32-84,90-152,199-239` and `capture_channel.cpp:135-171,291-297` were not re-read in this round.
    - The session git status shows changes only under `openspec/`, so this code has not changed since those ranges were verified.
  - **Limitation:** this harness has no shell, so `git ls-files` could not be run.
    - Every path I opened is a source path inside the worktree that design.md cites or that the previous rounds read.
    - The git status snapshot lists no untracked files.
    - I did not check mechanically whether any path is ignored or is a symlink.
  - **Project skills:** none.

## Findings

Status of the round 7 Required Changes:

1. **RC1, the Discard scenario:** Resolved. It now reads "**AND** the Discard confirmation explains that previously saved work stays in place and does not say that nothing was applied or that the setup is unchanged" (`specs/desktop-setup/spec.md:108`).
2. **RC2, task 5.3:** Resolved. It now reads "Change the Discard confirmation after Start over to say that previously saved work stays, without saying that nothing was applied or that the setup is unchanged" (`tasks.md:106`).
3. **RC3, the test map row:** Resolved. The test name in `tasks.md:25` now ends with "and does not say nothing was applied".

Round 7 M1 is closed.
- The planned Discard text is "Unapplied choices will be discarded. Previously saved work stays in place."
  - It states that saved work stays, and it makes neither forbidden claim.
  - It is also accurate for a rerun that never reached Finish, so one string can serve both rerun paths.
- Today's string, "Nothing you changed here has been applied. Your current setup stays as it was." (`setup_wizard.dart:401`), violates both prohibitions. A test that checks the THEN therefore turns red against the current code.

Full checklist on the rest of the design:

- **Citations:** The re-read ranges support their claims.
  - Deferred first frame (`main.dart:19-57`)
  - Coordination checks the path, honors a held lock, prepares the catalog and claims ownership (`desktop_ownership.dart:31-85`)
  - Launch resolution, and creation kept separate from existing-only opens (`library.dart:89-156,370-418`)
  - Both flags passed to the core open (`asset_weave.dart:49-53`)
  - Host open and settings read (`catalog_session.dart:106-138`)
  - Malformed settings rejected, and a flushed temp file replaces the settings file (`preferences.dart:27-33,82-95`)
  - Game and export inspection, revision-checked link and target writes, and paged targets (`asset_weave.dart:114-151`)
  - Folder, root, revision and claim checks (`game_project_registry.dart:143-173`)
  - Clear policy defaults to `keep` (`0004_game_projects.dart:12`)
  - Reserved-ID creation (`projects.dart:205-239`)
  - An unchanged record returns before the watermark advance or audit row (`mutation.dart:78-81`)
  - The writer returns status only, inspects without writing, and repair rechecks the binding (`agent_config.dart:98-107,176-235`)
  - Both launch arguments (`agent_config.dart:131-136`)
  - Bundled executable path (`release.dart:138`)
  - Bound MCP launch requires an existing catalog (`assetweave_mcp.dart:40`, `server.dart:15-20`)

  `## Assumptions` is `None`. No claim about existing behaviour lacks a citation, and no cited range contradicts a decision or task.
- **D2 against the code:** `startOver()` does not write a completion marker yet (`setup_startup.dart:306-310`), and `discard()` writes nothing (`setup_startup.dart:330-335`).
  - This matches the group 5 status: task 5.3 is still open, and the row at `tasks.md:25` is red. It is planned work, not a contradicted claim.
- **Carried constraints:** C1–C13 each have exactly one destination, and each destination requirement exists. No new rejected alternative, invariant or deliberate gap was added in this pass.
- **Ownership, failure, bounds, ordering, over-engineering and decisions:** No change since round 7 apart from the copy. No new findings.
- **Specs and test map:** The amended THEN can be checked by a widget test. It maps to an automated test, not to a user task.

### Critical (blocking)

None.

### Moderate

None.

### Suggestions

- **S1 (carried from round 6):** Cover a failed completion-marker write on Start over. Following D2's order, the wizard should stay on Finish rather than offer a Discard that later resumes the discarded rerun.
- **S2 (carried from round 4):**
  - At startup, a missing override catalog shows the core reason "Choose a library in setup" (`library.dart:113,193-195`).
  - The override alert must instead say to clear or change the override (`specs/desktop-workbench/spec.md:36`).
  - State which text wins.
- **S3 (carried from round 3):**
  - At `design.md:235`, "include every successful client" would be stricter as "equal the recorded batch".
  - The THEN of "Check a switched library" (`specs/desktop-workbench/spec.md:54`) could add "not suppressed by an earlier dismissal".
- **S4 (new):** The test name in `tasks.md:25` mentions only "does not say nothing was applied". The THEN and task 5.3 forbid both claims.
  - Add "or that the setup is unchanged" to the name, so that the map shows the planned assertion on both claims.
  - Task 5.3 and the spec already require both, so this is bookkeeping only.

## Verdict

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6OCwic2NvcGVfcm91bmQiOjgsImV4dGVuZGVkIjp0cnVlLCJsb2ciOlt7InJvdW5kIjoyLCJyZXBhaXJzIjoiUmVxdWlyZWQgZXhpc3RpbmcgY2F0YWxvZ3Mgb24gYm91bmQgc3RhcnR1cDsgZGVmaW5lZCBwcmV2aWV3LCBzZXR0aW5ncyByb3V0aW5nLCBzd2l0Y2ggb3duZXJzaGlwLCByZXBsYXkgYW5kIHJlcnVuIGNvbnRyYWN0czsgYWRkZWQgZXhlY3V0YWJsZSBjaGVja3MgYW5kIGNvbnRyYWN0IHNjZW5hcmlvcy4ifSx7InJvdW5kIjozLCJyZXBhaXJzIjoiUmVjb3JkZWQgc3VjY2Vzc2Z1bCBvdXRjb21lcyBiZWZvcmUgdGFyZ2V0IHNhdmUgYW5kIGRlZmluZWQgaXRzIHJlcGxheSwgYWRkZWQgcmVzdGFydCBiYXJyaWVyIGFuZCBzY2VuYXJpbywgYW5kIGFsaWduZWQgdGhlIGV4aXN0aW5nIHJlYWQtb25seSBjaGVjayByZXF1aXJlbWVudCB3aXRoIGEgbGlicmFyeSBzd2l0Y2guIn0seyJyb3VuZCI6NCwicmVwYWlycyI6Ik93bmVyLWFwcHJvdmVkIG92ZXJyaWRlIHByZWNlZGVuY2UsIGV4cGxpY2l0IGNyZWF0aW9uIGF0IHRoZSBzYW1lIHBhdGgsIHVuYXZhaWxhYmxlIGFsZXJ0IGd1aWRhbmNlLCBhbmQgc2FtZS1sZWFzZSByZWNvdmVyeS4ifSx7InJvdW5kIjo0LCJjaG9pY2UiOiJzY29wZWQtcGFzcyIsImRldGFpbCI6Ik93bmVyLWFwcHJvdmVkIGV4aXN0aW5nLCBlbXB0eSBvdmVycmlkZSBmb2xkZXIgb25seTsgYWRkIHRlc3QgdGFza3MgYW5kIG1hcCBlbnRyaWVzLCBzcGVjaWZ5IHNhbWUtbGVhc2UgcmVjb3ZlcnkgYW5kIHBvaW50ZXIgcHJlc2VydmF0aW9uLCByZXBhaXIgc3RhbGUgY2l0YXRpb25zLCBhbmQgYWxpZ24gcmVsYXRlZCBwbGFubmluZyBwcm9zZS4ifSx7InJvdW5kIjo1LCJyZXBhaXJzIjoiTWFwcGVkIHRoZSBuZXcgc2NlbmFyaW9zIHRvIG9wZW4gdGFza3MsIHNwZWNpZmllZCBleGlzdGluZy1lbXB0eSBvdmVycmlkZSBjcmVhdGlvbiBhbmQgaGVsZC1sZWFzZSByZWNvdmVyeSwgY2FycmllZCBwb2ludGVyIHByZXNlcnZhdGlvbiBpbnRvIHRoZSBzcGVjcywgYW5kIHJlcGFpcmVkIHByb3Bvc2FsLCBkaWFncmFtLCBhbmQgZXZpZGVuY2UgY2l0YXRpb25zLiJ9LHsicm91bmQiOjUsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiU3RhbmRpbmcgb3duZXIgYXBwcm92YWwgZm9yIG5vbmNyaXRpY2FsIGJvb2trZWVwaW5nLW9ubHkgY2hlY2twb2ludHM6IHN0YXRlIHRoZSBhbHJlYWR5LWFwcHJvdmVkIGNvcmUgZXhpc3RpbmctZGlyZWN0b3J5IGVuZm9yY2VtZW50LCB0ZXN0IGl0cyByZW1vdmFsIHJhY2UsIGFzc2lnbiB0aGUgREVTSUdOIHVwZGF0ZSwgYW5kIGRvY3VtZW50IHRoZSBhcHByb3ZlZCBkaXNjYXJkIHJlY292ZXJ5IHdpdGhvdXQgaW50cm9kdWNpbmcgd3JpdGVzIG9uIERpc2NhcmQuIn0seyJyb3VuZCI6NiwicmVwYWlycyI6IlJlcXVpcmVkIGNvcmUgZW5mb3JjZW1lbnQgZm9yIG1pc3Npbmcgb3ZlcnJpZGUgZGlyZWN0b3JpZXMsIG1hcHBlZCB0aGUgZGVsZXRpb24gcmFjZSBhbmQgREVTSUdOIHVwZGF0ZSwgYW5kIHJlc29sdmVkIHJlcnVuIHJlY292ZXJ5IHdoaWxlIGtlZXBpbmcgRGlzY2FyZCB3cml0ZS1mcmVlLiJ9LHsicm91bmQiOjYsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiU3RhbmRpbmcgb3duZXIgYXBwcm92YWwgZm9yIGEgbm9uY3JpdGljYWwsIGNvcHktb25seSBjaGVja3BvaW50OiBzYXkgdGhhdCBhbHJlYWR5IGNvbXBsZXRlZCB3b3JrIGlzIGtlcHQgYW5kIG1hcCB0aGUgZXhpc3RpbmcgRGlzY2FyZCBkaWFsb2cgYXNzZXJ0aW9uLiBObyBiZWhhdmlvciBjaGFuZ2VzLiJ9LHsicm91bmQiOjcsInJlcGFpcnMiOiJDbGFyaWZpZWQgdGhhdCBEaXNjYXJkIGRvZXMgbm90IGFwcGx5IGl0cyBkcmFmdCBhbmQga2VlcHMgY29tcGxldGVkIHdvcmssIGFuZCBtYXBwZWQgdGhlIGNvbmZpcm1hdGlvbiBjb3B5IHRvIGEgd2lkZ2V0IHRlc3QuIn0seyJyb3VuZCI6NywiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJTdGFuZGluZyBvd25lciBhcHByb3ZhbCBmb3IgdGhlIHJlbWFpbmluZyBub25jcml0aWNhbCBjb3B5IGJvb2trZWVwaW5nOiBleHBsaWNpdGx5IHByb2hpYml0IGJvdGggbWlzbGVhZGluZyBwaHJhc2VzIGluIHRoZSBzY2VuYXJpbywgdGFzaywgYW5kIHdpZGdldCBhc3NlcnRpb24uIn0seyJyb3VuZCI6OCwicmVwYWlycyI6IlJlcXVpcmVkIHRoYXQgRGlzY2FyZCBzdGF0ZSB0aGF0IHNhdmVkIHdvcmsgc3RheXMgYW5kIG9taXQgYm90aCBtaXNsZWFkaW5nIGNsYWltcyBpbiB0aGUgc2NlbmFyaW8sIHRhc2ssIGFuZCB0ZXN0IG1hcC4ifV19 -->

## Review progress

- Validated round: 8 (scope round 8)
- Repairs before round 2: "Required existing catalogs on bound startup; defined preview, settings routing, switch ownership, replay and rerun contracts; added executable checks and contract scenarios."
- Repairs before round 3: "Recorded successful outcomes before target save and defined its replay, added restart barrier and scenario, and aligned the existing read-only check requirement with a library switch."
- Repairs before round 4: "Owner-approved override precedence, explicit creation at the same path, unavailable alert guidance, and same-lease recovery."
- Owner round 4: `scoped-pass` — "Owner-approved existing, empty override folder only; add test tasks and map entries, specify same-lease recovery and pointer preservation, repair stale citations, and align related planning prose."
- Repairs before round 5: "Mapped the new scenarios to open tasks, specified existing-empty override creation and held-lease recovery, carried pointer preservation into the specs, and repaired proposal, diagram, and evidence citations."
- Owner round 5: `scoped-pass` — "Standing owner approval for noncritical bookkeeping-only checkpoints: state the already-approved core existing-directory enforcement, test its removal race, assign the DESIGN update, and document the approved discard recovery without introducing writes on Discard."
- Repairs before round 6: "Required core enforcement for missing override directories, mapped the deletion race and DESIGN update, and resolved rerun recovery while keeping Discard write-free."
- Owner round 6: `scoped-pass` — "Standing owner approval for a noncritical, copy-only checkpoint: say that already completed work is kept and map the existing Discard dialog assertion. No behavior changes."
- Repairs before round 7: "Clarified that Discard does not apply its draft and keeps completed work, and mapped the confirmation copy to a widget test."
- Owner round 7: `scoped-pass` — "Standing owner approval for the remaining noncritical copy bookkeeping: explicitly prohibit both misleading phrases in the scenario, task, and widget assertion."
- Repairs before round 8: "Required that Discard state that saved work stays and omit both misleading claims in the scenario, task, and test map."
