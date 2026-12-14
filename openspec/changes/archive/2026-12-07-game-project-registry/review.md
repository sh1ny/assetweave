# Review

## Metadata

- **Round:** 5. Round 4 returned REVISE, and the owner then authorized a scoped pass.
- **Prior round:** Round 4 returned REVISE with M1 (cloud placeholder at the selected folder, an owner decision), M2 (no claimant on a duplicate-folder conflict), M3 (no audit or watermark checks in the scenarios) and suggestions S1–S7. The owner then approved three things: refuse any reparse point at the selected game folder, including cloud placeholders, while allowing plain folders under sync roots and resolving linked parents; identify the claiming project ID without its path; and keep and revalidate an omitted export root on relink.
- **Reviewer:** fresh-context subagent (Claude Agent SDK, claude-opus-5-5)
- **Reviewed:**
  - **Change artifacts:** `openspec/changes/game-project-registry/{proposal.md, design.md, specs/game-project-registry/spec.md, specs/mcp-stdio/spec.md, review.md}`
  - **Template:** `openspec/schemas/specwright/templates/review.md`
  - **Existing specs:** `openspec/specs/mcp-stdio/spec.md` (whole file, including the requirements merged from capture-sources), plus a search of `openspec/specs/**` for game project, registry and `workspace_info`
  - **DESIGN.md:** lines 1305-1364, 1790-1834 and 1926-1937; ADR headings (ADR-029 is the latest, so ADR-030 is free); §3 component row at line 177
  - **ROADMAP.md (working tree):** lines 226-251, plus searches for `godot-export`, `overlap`, `workspace_info` and `first-run-wizard`
  - **Source:**
    - `library.dart:120-144, 270-419`
    - `mutation/mutation.dart` (whole file)
    - `catalog_store.dart:60-89`
    - `windows_library_probe.dart` (whole file)
    - `library_security.dart:20-94`
    - `agent_config/agent_config.dart:1-240`
    - `lib/assetweave_core.dart` exports
    - `apps/assetweave_mcp/bin/assetweave_mcp.dart` (whole file)
    - `apps/assetweave_mcp/lib/src/transport.dart:1-140`
  - **Installed project skills for the reviewed code:** none

<!-- This verdict covers only the contents reviewed. Editing proposal, specs or design afterward (other than applying Required Changes, or an edit confined to the proposal's `## Release Notes` section) voids it. -->

## Findings

### Critical (blocking)

None.

### Moderate

None.

### Suggestions

**S1. The status-read rule for a non-link reparse point in a parent folder isn't stated.**

- **Save time:** A new link checks only the selected folder itself, then resolves its parents (`spec.md:44`, `design.md:168`). `resolveSymbolicLinksSync` (`windows_library_probe.dart:54`) removes junctions and symlinks from the path. It leaves cloud-placeholder or ProjFS folder reparse points in the saved canonical path.
- **Status read:** A status read "walk[s] the saved canonical path without following a reparse point" (`design.md:169`). The only existing probe primitive is `isReparsePoint`, which tests for any reparse tag (`windows_library_probe.dart:35-36`).
- **Consequence:** Take a plain game folder whose parent folder is a cloud placeholder. The owner's rule ("allow ordinary folders under sync roots") accepts it at save time. An implementation that disconnects on any reparse component would then report it disconnected on every read. The spec has no scenario that settles this.
- **Fix (author-fixable, no change to approved behavior):** In `design.md:169`, state that a parent folder below the drive root reports disconnected only when it is a junction, symbolic link or mount point. Keep the any-reparse-point rule for the saved folder itself (`spec.md:116`). Add a scenario to "Report a disconnected saved path without changing it" for a plain folder under a placeholder parent that stays connected.

**S2. Check the drive type before any attribute query on a status read.**

- **The gap:** `spec.md:101` treats an "unsafe" saved folder as disconnected, but nothing orders the checks. `design.md:156` refuses non-local paths before probing only for *selected* paths.
- **Consequence:** Suppose the saved drive letter is later mapped to a network share whose server is offline. A component walk that starts with `GetFileAttributes` can then wait for the SMB timeout. That walk runs synchronously in the MCP isolate, inside `operation.invoke` (`transport.dart:122`).
- **Fix:** In `design.md:169` or Resource Bounds, state that a status read calls `GetDriveType` on the saved drive first, and reports disconnected without any further filesystem call if the drive isn't fixed.

**S3. Make sure the placeholder refusal works as the owner approved.** This rests on an OS behavior I didn't verify.

- **The risk:** Windows can hide cloud placeholders from a process (placeholder compatibility mode), so that they look like ordinary folders. If that happens to the registry's process, the specific reason that `spec.md:44, 50-52` requires never fires. The marker read of `project.godot` could then hydrate a cloud file, which `spec.md:44` forbids.
- **Fix:** Add a `tasks.md` item to test against a real Cloud Files placeholder, not only a fake `WindowsLocationProbe`. If placeholders are hidden, the implementation should expose them or read the reparse tag directly.

**S4. Tie a target batch to the writer request that produced it.** This is still open from round 4 (S4).

- **The gap:** The batch still takes only the scopes map and the results map (`design.md:166`). Nothing checks that the request's `projectId` and `projectFolder` (`agent_config.dart:67-82`) match the link.
- **Consequence:** A wizard bug could save targets that later inspect as `failed` or `missing` at every startup.
- **Fix:** Accept the `AgentConfigRequest`. Reject the batch with `INVALID_REQUEST` if its project differs from the link's, or if its folder doesn't resolve to the link's canonical root.

**S5. Saved targets are never removed, and that gap has no destination.** This is still open from round 4 (S5).

- **The gap:** The State table only ever replaces a target (`design.md:138`). Since targets follow a relink (`spec.md:128`), there are two ways to end up with a stale target:
  - a client is deselected in a wizard re-run, or
  - the project is relinked to a checkout that has no project-scope config.
- **Consequence:** The stale target reports `missing` at every startup check, permanently.
- **Fix:** Add a deliberate-gap carried constraint, "no target removal in M2; `missing` is informational", with one destination. The `first-run-wizard` ROADMAP row is a good choice.

**S6. Say whether a drive root such as `E:\` is accepted as a game folder.** This is still open from round 4 (S6).

- **The ambiguity:** `library_security.dart:40` refuses drive roots for the library. `design.md:20` says the registry skips "the library's other location rules".
- **Consequence:** If drive roots are allowed, project-scope configs land at `E:\.mcp.json`. Different implementations of this spec could accept or refuse it.
- **Fix:** Add a scenario either way.

**S7. Fix two traceability mismatches before ADR-030 is written.**

- **C12's scenario is under a different requirement:**
  - C12 (`design.md:85`) points to "Confine the export root to the game folder", which holds the SHALL at `spec.md:56`.
  - Its only scenario, "Preserve and revalidate an omitted export root on relink" (`spec.md:108-111`), sits under "Report a disconnected saved path without changing it".
  - Move the scenario under the Confine requirement so the SHALL and its test trace together.
- **D3's rejected options differ:**
  - The D3 body rejects "Save attempted registrations or resolve a user profile again at repair time" (`design.md:45`).
  - The summary row rejects "Save clients separately or record failed attempts" (`design.md:65`).
  - Make them match so ADR-030 records one rejected alternative.

## Verdict

**Why APPROVE:** There are no open Critical or Moderate findings. Every suggestion above is author-fixable and changes no approved behavior, public contract or scope.

**Prior findings:**
- **Round-4 M1 (reparse points and cloud placeholders):** Resolved as the owner decided, by `spec.md:44, 50-52`, D1 (`design.md:28`) and C8. The remaining edge cases are S1 and S3.
- **Round-4 M2 (duplicate-folder claimant):** Resolved by `spec.md:84, 96` and D2. The stale-revision conflict (`current.projectId` is the caller's own project) and the duplicate-folder conflict (another project's ID) can now be told apart.
- **Round-4 M3 (audit and watermark checks):** Resolved by `spec.md:78, 106`.
- **Round-4 suggestions:**
  - S1 is addressed by the no-follow status walk (`design.md:169`); the remaining network wait is new S2.
  - S2 is resolved (`spec.md:56, 68`).
  - S3 is resolved (`spec.md:56, 108-111`, C12).
  - S7 is resolved (`spec.md:145-147`).
  - S4, S5 and S6 remain open as suggestions S4–S6 above.

**capture-sources compatibility:** The added workspace tool doesn't overwrite that change's MCP requirements.
- The mcp-stdio delta only adds requirements. Its single requirement name doesn't clash with any of the 14 existing ones.
- `workspace_info` carries the untrusted-evidence suffix. That complies with `openspec/specs/mcp-stdio/spec.md:83`, which exempts only `capture_files` and `capture_operation`.
- As a read tool, it uses no capture reader slot (`openspec/specs/mcp-stdio/spec.md:232`).
- The apply list keeps the capture description exceptions in DESIGN §18.2 (`DESIGN.md:1808-1809`).
- `_call` waits for the library to open before invoking the operation (`transport.dart:121-122`). That supports the scenario at `spec.md:28-30`: `SERVICE_UNAVAILABLE` after a failed open, `INVALID_REQUEST` for an extra argument once the library is open.

**Citations:** Every claim about existing behavior holds at its cited range:
- `library.dart:133, 279-298, 396-416` (three migrations registered; attach after the exclusive migration connection closes)
- `mutation.dart:75-84, 102-124` (revision check before the watermark increment; the audit row is written in the same transaction)
- `catalog_store.dart:68-81`
- `windows_library_probe.dart:29-72, 196-259`
- `library_security.dart:32-84` (fixed-drive check at 42, leaf reparse check at 46 before resolving the parent at 53)
- `agent_config.dart:40-75, 125-172, 174-234`
- `assetweave_mcp.dart:60-81` (validates `--project`, then drops it at 81)
- `transport.dart:85-101, 115-126`
- `DESIGN.md:1317-1325, 1344-1354, 1816-1820`

The user-scope accessor stays internal, because the barrel exports `agent_config.dart` through a `show` list that omits it.

**Carried constraints:** C1–C12 each have exactly one destination, and each destination exists or is scheduled:
- C4 goes to the existing requirement at `openspec/specs/mcp-stdio/spec.md:58-60`.
- C5 goes to a doc comment in a file the change creates.
- C9 goes only to ADR-030. ROADMAP keeps the M4 overlap check, and the apply list says not to copy it.

**Mechanics:**
- **Ordering:** The revision check comes before the duplicate-folder check, both inside `BEGIN IMMEDIATE`. The no-change callback runs before the watermark update, which matches `mutation.dart:77-80`. When a relink omits the export root, the revision is checked again under the write lock.
- **Partial failure:** If the wizard stops after writing a config, it re-registers and saves the `alreadyPresent` result. A batch submitted after a relink conflicts and saves nothing.
- **Bounds:** The marker read, display name, path length, target count and paging are all bounded. The duplicate-folder scan uses constant memory.
- **Scenarios:** Every requirement has an assertable happy scenario and failure scenario.

**Wizard scope:** The Flutter header, the startup registration check and repair are all left to `first-run-wizard`. This is stated in the proposal (`proposal.md:12, 26`, S1), D3, the Mechanism Ledger (`design.md:182`), `ROADMAP.md:235` and `DESIGN.md:1934-1936`. The change doesn't require any Flutter UI or app startup repair.

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6NSwic2NvcGVfcm91bmQiOjUsImV4dGVuZGVkIjp0cnVlLCJsb2ciOlt7InJvdW5kIjoyLCJyZXBhaXJzIjoiU2F2ZSBzdWNjZXNzZnVsIHRhcmdldHMgYXMgb25lIHJldmlzaW9uLWNoZWNrZWQgYmF0Y2g7IHJlamVjdCBsaWJyYXJ5IG92ZXJsYXAgaW4gZWl0aGVyIGRpcmVjdGlvbiBhbmQgYSBsaW5rZWQgbGVhZiB3aGlsZSBhbGxvd2luZyBjYW5vbmljYWwgcGFyZW50czsgcmV0YWluIGV4YWN0IGdhbWUtZm9sZGVyIHVuaXF1ZW5lc3MgYW5kIGxlYXZlIGV4cG9ydCBvdmVybGFwIHRvIE00OyB1c2UgdGhlIHVudHJ1c3RlZC1ldmlkZW5jZSBzdWZmaXggYW5kIGJvdW5kIG5hbWVzOyBzcGVjaWZ5IG1hcmtlciBib3VuZHMsIHNjaGVtYSBndWFyZHMsIGtleXNldCBwYWdpbmcgYW5kIGVkZ2Ugc2NlbmFyaW9zLiJ9LHsicm91bmQiOjMsInJlcGFpcnMiOiJEMiBub3cgcmVjb3JkcyB0aGUgYWN0dWFsIG93bmVyIGNob2ljZSwgb3B0aW9uIDJBLCBhbmQgUk9BRE1BUCBnb2RvdC1leHBvcnQgY2FycmllcyBjcm9zcy1wcm9qZWN0IG92ZXJsYXAuIE5hbWUgdGhlIG5vLW9wIGNhbGxiYWNrIGFuZCBzY29wZS9yZXN1bHQgaW5wdXRzLCBzcGVjaWZ5IHRoZSByZXZpc2lvbiByZXR1cm5lZCBmcm9tIGEgdGFyZ2V0IGJhdGNoLCByZWNvcmQgdGhlIHdvcmtzcGFjZV9pbmZvLW9ubHkgZXZpZGVuY2Ugc3VmZml4IGFuZCBleGFjdCByb290IGZvcm1hdCBmb3IgREVTSUdOIMKnMTguMiwgYW5kIGFsaWduIHRoZSBNMiBvdmVydmlldy4ifSx7InJvdW5kIjozLCJjaG9pY2UiOiJzY29wZWQtcGFzcyIsImRldGFpbCI6Ik93bmVyIGF1dGhvcml6ZWQgb25lIG1vcmUgcGFzcyBmb3IgZml4ZWQgbG9jYWwgV2luZG93cyBwYXRocyBhbmQgbm8gdW5saW5rIGluIE0yLCBwbHVzIHRoZSByZW1haW5pbmcgZG9jdW1lbnQgYW5kIHRlc3QgY292ZXJhZ2UgZmluZGluZ3MuIn0seyJyb3VuZCI6NCwicmVwYWlycyI6IkRvY3VtZW50IHRoZSBsb2NhbCBmaXhlZC12b2x1bWUgcGF0aCBydWxlcyBhbmQgbGltaXQsIGFuZCBubyB1bmxpbmsgaW4gTTIuIEFkZCBzY2VuYXJpb3MgZm9yIHJlYXNzaWduaW5nIGFmdGVyIHJlbGluaywgcmVqZWN0aW5nIHZvbHVtZSBmb3JtcywgY2Fub25pY2FsIHBhcmVudCByZWRpcmVjdGlvbiwgYW5kIGFic29sdXRlIGV4cG9ydCBwaWNrcy4gUmVjb3JkIHRoZSBwbGFubmVkIGFyY2hpdGVjdHVyZSBvd25lcnNoaXAgY29ycmVjdGlvbiBhbmQgZ2l2ZSBlYWNoIGNhcnJpZWQgY29uc3RyYWludCBvbmUgaG9tZS4ifSx7InJvdW5kIjo0LCJjaG9pY2UiOiJzY29wZWQtcGFzcyIsImRldGFpbCI6Ik93bmVyIGF1dGhvcml6ZWQgb25lIG1vcmUgcGFzcyBmb3IgdGhlIHJlcGFyc2UtcG9pbnQgbGVhZiBydWxlLCBjbGFpbWFudCBJRCwgcHJlc2VydmVkIGV4cG9ydCByb290LCBhdWRpdCBhc3NlcnRpb25zLCBhbmQgY2FwdHVyZS1zb3VyY2VzIE1DUCBjb21wYXRpYmlsaXR5LiJ9LHsicm91bmQiOjUsInJlcGFpcnMiOiJOYW1lIHRoZSBhcHByb3ZlZCBjbG91ZC1wbGFjZWhvbGRlciBydWxlLCBjbGFpbWluZyBwcm9qZWN0IGlkLCBhbmQgb21pdHRlZCBleHBvcnQtcm9vdCBiZWhhdmlvci4gQXNzZXJ0IGF1ZGl0cyBhbmQgdGFyZ2V0IHBhZ2luZy4gUHJvYmUgc2F2ZWQgY29tcG9uZW50cyB3aXRob3V0IGZvbGxvd2luZyBhIHJlZGlyZWN0ZWQgcGFyZW50LiBSZWJhc2UgdG8gY3VycmVudCBtYWluIGFuZCBtYWtlIHdvcmtzcGFjZV9pbmZvIGFuIGFkZGl0aXZlIHJlcXVpcmVtZW50LCBsZWF2aW5nIHRoZSBtZXJnZWQgY2FwdHVyZSBleGNlcHRpb25zIGFuZCBhc3luYyBoYW5kbGluZyBpbnRhY3QuIn1dfQ== -->

## Review progress

- Validated round: 5 (scope round 5)
- Repairs before round 2: "Save successful targets as one revision-checked batch; reject library overlap in either direction and a linked leaf while allowing canonical parents; retain exact game-folder uniqueness and leave export overlap to M4; use the untrusted-evidence suffix and bound names; specify marker bounds, schema guards, keyset paging and edge scenarios."
- Repairs before round 3: "D2 now records the actual owner choice, option 2A, and ROADMAP godot-export carries cross-project overlap. Name the no-op callback and scope/result inputs, specify the revision returned from a target batch, record the workspace_info-only evidence suffix and exact root format for DESIGN §18.2, and align the M2 overview."
- Owner round 3: `scoped-pass` — "Owner authorized one more pass for fixed local Windows paths and no unlink in M2, plus the remaining document and test coverage findings."
- Repairs before round 4: "Document the local fixed-volume path rules and limit, and no unlink in M2. Add scenarios for reassigning after relink, rejecting volume forms, canonical parent redirection, and absolute export picks. Record the planned architecture ownership correction and give each carried constraint one home."
- Owner round 4: `scoped-pass` — "Owner authorized one more pass for the reparse-point leaf rule, claimant ID, preserved export root, audit assertions, and capture-sources MCP compatibility."
- Repairs before round 5: "Name the approved cloud-placeholder rule, claiming project id, and omitted export-root behavior. Assert audits and target paging. Probe saved components without following a redirected parent. Rebase to current main and make workspace_info an additive requirement, leaving the merged capture exceptions and async handling intact."
