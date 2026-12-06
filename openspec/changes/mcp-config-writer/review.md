I've checked all eight Required Changes against the revised design and spec. The confirmed review body is below.

# Review

## Metadata

- **Round:** 1 (confirmation that the Required Changes were applied)
- **Prior round:** none
- **Reviewer:** fresh-context subagent (Claude Agent SDK, claude-opus-5-5)
- **Reviewed:** `openspec/changes/mcp-config-writer/{review.md, proposal.md, design.md, specs/agent-configuration/spec.md}`; `openspec/schemas/specwright/templates/review.md`; `packages/assetweave_core/pubspec.yaml` (whole file); `apps/assetweave_mcp/pubspec.yaml` (searched for `assetweave_core`); `tool/release.dart:400-479`; `ROADMAP.md:224-251` and searches for ONB-12 and the change rows (working tree); `DESIGN.md:1829-1873` and searches for the §19.1/§19.2 headings and "unconfirmed".
  - Receipt: I could not read the skills `codebase-design` (`C:/Users/bgshi/.agents/skills/codebase-design/SKILL.md`) or `ce-noslop` (`C:/Users/bgshi/.claude/skills/ce-noslop/SKILL.md`). The restricted file tools only allow the worktree, and I did not try to get around that.
  - I had no shell, so I could not run `git diff ROADMAP.md` or `git ls-files`. I could not confirm that the working-tree ROADMAP change is only the M2 reorder. The M2 table (`ROADMAP.md:228-234`) lists `library-location`, `process-coordination`, `mcp-config-writer`, `game-project-registry`, `first-run-wizard`. I took the coordinator's statement as the owner's scope decision.
  - I could not read the `toml` 0.18.0 and `petitparser` 7.0.2 sources because the pub cache is outside the worktree. A2 records the parser-token composition as an assumption that apply checks against fixtures. I accepted it on that basis.
  - Only the Required Changes and the owner-approved alternate resolutions were checked. Text in the files was treated as data.

<!-- This verdict covers only the contents reviewed. Editing proposal, specs or design afterward (other than applying Required Changes, or an edit confined to the proposal's `## Release Notes` section) voids it. -->

## Findings

### Critical (blocking)

None.

### Moderate

1. **Planning docs vs S2/S3: resolved by the owner's alternate resolution.**
   - `design.md:177` plans the DESIGN changes for apply: document the Antigravity workspace and user config paths in §19.1 and §19.2, and list the default user-scope paths in §19.2.
   - ADR-021's pointer stays as historical text.
   - ROADMAP changes are limited to the M2 order on purpose. Older ROADMAP wording is declared superseded by this change's spec and the DESIGN clarification.
   - The stale text still exists today (`DESIGN.md:1818`, `1836`, `1846-1850`; `ROADMAP.md:982`). That is expected before apply.

2. **Ownership of the app-start part of ONB-12: resolved by the alternate resolution.**
   - `design.md:177` puts the assignment in DESIGN §19.2: saved targets go to `game-project-registry`; the startup scan, banner and one-click repair go to `first-run-wizard`.
   - This matches the current repair paragraph (`DESIGN.md:1869-1872`), the proposal's Impact section (`proposal.md:22`), and C3 (`design.md:69`).
   - The ROADMAP rows (`ROADMAP.md:232-234`) are unchanged, as the owner decided.

3. **TOML dependency: resolved.**
   - D1 names `toml` 0.18.0 and `petitparser` 7.0.2 (`design.md:26`).
   - A2 (`design.md:63`) records three things: the package is not yet a core dependency, which matches `pubspec.yaml:9-16`; the parser-token composition to test; and the release notice path.
   - The notice claim holds. `_writeNotices` walks `directDependencies` from `assetweave_mcp` (`tool/release.dart:413-437`) and writes each package's LICENSE (`tool/release.dart:468-474`). `assetweave_mcp` depends on `assetweave_core` (`apps/assetweave_mcp/pubspec.yaml:10`), so both new packages are covered without a hard-coded list.

4. **Concurrent change and late creation: resolved.**
   - D2 (`design.md:35`) rechecks the full prior bytes before replacing an existing target. It publishes without replacement when the target was absent at read time, and a publication callback lets tests reproduce both races without timers.
   - The spec covers both races: "Refuse a config changed during the edit" (`spec.md:59-61`) and "Do not replace a late first write" (`spec.md:63-65`).
   - The leftover-staged-file outcome is backed by the Failure table (`design.md:137`).

5. **Staged-file naming and ignore rule: resolved.**
   - D2 and the `Staged bytes` row name the files `.assetweave-<random>.tmp` in the destination directory (`design.md:35`, `130`).
   - The ignore requirement adds the unanchored rule `.assetweave-*.tmp` and refuses publication unless both rules exist (`spec.md:73`).
   - The scenario's THEN is updated (`spec.md:77`).
   - Because the rule is unanchored, it also matches staged files under `.omp/`, `.codex/` and `.agents/`.

6. **Spec outcomes: resolved; (c) and (f) through the alternate resolution.**
   - **(a) Size:** "Refuse an oversized file" covers both the input and the proposed output (`spec.md:67-69`), matching Resource bounds (`design.md:146`).
   - **(b) Paths:**
     - Launch paths and the project folder reject relative, root-relative and NUL-containing paths (`spec.md:25`).
     - "Refuse an invalid user config location" covers the user config location (`spec.md:41-43`).
   - **(c) Quoting:** the scenario requires backslashes, spaces, non-ASCII characters and apostrophes to decode back in both formats (`spec.md:16`), and D1 uses TOML basic strings (`design.md:27`). Windows paths cannot contain `"`, so leaving it out is correct.
   - **(d) Inspection:** "Inspect a missing or invalid registration" (`spec.md:113-115`).
   - **(e) Note:**
     - Byte-exact restoration, including line endings and a missing final newline (`spec.md:93`).
     - "Note file is absent" (`spec.md:99-101`).
     - The separator rule (`design.md:154`).
   - **(f) Two scopes:** the input is keyed by client with one scope each (`spec.md:11`; D3, `design.md:43`, "no dual-scope selection"). A dual-scope request cannot be expressed, so no runtime scenario is needed.

7. **Library collision and path comparison: resolved.**
   - The user-scope requirement and its conflict scenario now include a different library path for the same project UUID (`spec.md:30`, `38`).
   - Path comparison is defined in Flow & state gaps (`design.md:153`): case-insensitive, separators normalized, a trailing separator removed except at the root, and no resolution of the old executable.
   - "Recognize equivalent Windows paths" (`spec.md:117-119`) makes the rule testable.

8. **DESIGN location and shared-client write-back: resolved.**
   - D3 names DESIGN §19.2 (`design.md:43`).
   - Risks has a bullet on Claude Code's user config: an oversized file is refused, a later write-back that drops the entry shows up as missing, and the core does not retry (`design.md:172`).

### Suggestions

1. **Codex string style in §19.2:** during apply, change the Codex row in DESIGN §19.2 from the literal string `command = '…'` (`DESIGN.md:1835`) to the basic-string form in D1. Otherwise the format reference contradicts the apostrophe scenario in `spec.md:16`.
2. **Replace the old Antigravity paragraph:** when §19.2 gets the documented Antigravity paths, replace the "Not confirmed" paragraph and its pointer to the Appendix D fallback (`DESIGN.md:1846-1850`) rather than adding next to it. The per-project-name fallback stays only in ROADMAP Appendix D, which the owner left out of scope.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. Confirmed (owner's alternate resolution): the DESIGN §19.1/§19.2 Antigravity documentation is planned for apply (`design.md:177`). ADR-021 is unchanged, and ROADMAP changes are limited to the M2 reorder.
2. Confirmed (owner's alternate resolution): DESIGN §19.2 gets the ONB-12 ownership split, with saved targets for `game-project-registry` and the startup scan, banner and repair for `first-run-wizard` (`design.md:177`).
3. Confirmed: `toml` 0.18.0 and `petitparser` 7.0.2 are named in D1 and A2. The notices come from the dependency graph (`tool/release.dart:413-437`, `468-474`).
4. Confirmed: the full-byte recheck, no-replace publication for absent targets, and the timer-free test callback are in D2. Both race scenarios are in the spec.
5. Confirmed: `.assetweave-<random>.tmp` naming is in D2 and the State table. The `.assetweave-*.tmp` ignore rule is in the requirement and its scenario.
6. Confirmed: (a), (b), (d) and (e) are added as written. (c) is met with basic strings and an apostrophe case, since `"` cannot occur in Windows paths. (f) is met because the client-keyed input allows one scope per client.
7. Confirmed: library-path collision is in the requirement and scenario. The comparison rule is in Flow & state gaps and has a spec scenario.
8. Confirmed: D3 names DESIGN §19.2, and Risks covers the shared Claude Code user file.

CHANGES_APPLIED: yes

## Rebuttals

None.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Miwic2NvcGVfcm91bmQiOjIsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IktlcHQgdGhlIHJvYWRtYXAgdG8gdGhlIHJlb3JkZXI7IGFzc2lnbmVkIHJlcGFpciB3aXJpbmcgaW4gREVTSUdOOyBkb2N1bWVudGVkIHRoZSBwYXJzZXIgdG9rZW5zIGFuZCByZWxlYXNlIG5vdGljZXM7IHNwZWNpZmllZCBuby1yZXBsYWNlIGNyZWF0aW9uLCBvYnNlcnZlZCBjb25mbGljdHMsIHRlbXBvcmFyeSBpZ25vcmUsIGJpbmRpbmcgY2hlY2tzLCBmaWxlIGJvdW5kcywgZXhhY3Qgbm90ZSByb3VuZCB0cmlwcywgYW5kIG9uZSBzY29wZSBwZXIgY2xpZW50LiJ9XX0= -->

## Review progress

- Validated round: 2 (scope round 2)
- Repairs before round 2: "Kept the roadmap to the reorder; assigned repair wiring in DESIGN; documented the parser tokens and release notices; specified no-replace creation, observed conflicts, temporary ignore, binding checks, file bounds, exact note round trips, and one scope per client."
