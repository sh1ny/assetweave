# Review

## Metadata

- **Round:** 3. This round confirms the round 2 Required Changes. It is not a new full review.
- **Prior round:** 2 (VERDICT: APPROVE_WITH_CHANGES, 0 Critical, 4 Moderate, 7 Suggestions)
- **Reviewer:** Claude (claude-opus-5-5)
- **Reviewed:** 2026-12-05.
  - **Change files:** `openspec/changes/process-coordination/review.md`, `design.md`, `proposal.md`, and `specs/{library-storage,desktop-workbench,mcp-stdio}/spec.md`.
  - **mcp-stdio:** I read this spec only to check the destinations of C10 and C13.
  - **Cited ranges, reread:** `packages/assetweave_core/lib/src/library.dart:155-174,257-258`. I reread these to confirm the existing 5 s busy budget that the revised Resource Bounds cites. `_configureProbe` sets `PRAGMA busy_timeout=5000` (`library.dart:257-258`). The read-only probe calls it at `library.dart:160`, and the writable connection calls it at `library.dart:172`.
  - **Skills:** the restricted session denied the reads of `codebase-design` (`C:/Users/bgshi/.agents/skills/codebase-design/SKILL.md`), `unslop` (`C:/Users/bgshi/.codex/skills/unslop/SKILL.md`) and `ce-noslop` (`C:/Users/bgshi/.claude/skills/ce-noslop/SKILL.md`). All three paths are outside the worktree.
  - **Tests:** none were run. This round confirms the design only, and the tests it names are not implemented yet.

## Findings

**Status of the round 2 Required Changes:**

1. **Contender visibility (M-1): Complete.**
   - **The assumption:** A2 sits next to A1. It states that no frame is presented and nothing touches the implicit view before the decision. It also says why delaying `runApp` alone guarantees nothing: the runner calls `ForceRedraw`.
   - **The stop rule:** if the packaged exe shows a contender even once, remove the runner's first-frame show and let the existing window adapter show the window.
   - **The test:** the last Flow bullet arms a Win32 show-event observer before launch. It records top-level window show events by contender PID until the process exits. It covers both successful publication and a blocked request directory, so it maps to "Focus the workbench for the same library" and "Cannot deliver focus to a confirmed owner".
   - An event observer catches a flash, which a check after the process exits cannot. That makes it stronger than the oracle that was requested.

2. **Startup busy tolerance (M-2): Complete.**
   - Resource Bounds and Flow §7 now keep the existing 5 s SQLite startup busy budget. Startup makes non-blocking attempts that yield between probes and attachments whenever no active migration explains the busy state.
   - "Do not wait on unrelated SQLite contention" has been removed.
   - library-storage adds "Survive a transient SQLite startup conflict". In that scenario, a checkpoint or recovery that ends within the budget still lets the catalog open, with no refusal and no migration.

3. **Malformed `migrate.lock` for a same-schema reader (M-3): Complete.**
   - Flow §4 extends validation to an existing migration file used by a same-schema reader.
   - "Fail closed on unsupported platforms or invalid locks" adds "Refuse malformed migration state on a compatible catalog". A lock that is non-empty, not a regular file, or cannot be opened makes the open return path-free `SERVICE_UNAVAILABLE`. The open leaves that state unchanged and creates no normal connection.

4. **Carried constraints (M-4, S-1): Complete.**
   - Five new entries cover the missing rules, and each has one destination:

     | Entry | Rule | Destination |
     |---|---|---|
     | C11 | Neither the lock file nor the metadata confers ownership | ADR-028 |
     | C12 | Release the shared guard before taking the exclusive lock; close exclusive SQLite before releasing the file lock | ADR-028 |
     | C13 | MCP makes one open attempt per lifetime and stays failed until restart | mcp-stdio "Share the library without desktop ownership", which now states this |
     | C14 | Pre-claim refusals create no lock and can coexist as alert windows | desktop-workbench "Receive the core library location result" (scenario "Repeat an open that fails before ownership") |
     | C15 | A newer desktop only hands off focus to an older owner | desktop-workbench "Keep one desktop instance per library" (scenario "Defer a newer desktop launch to the existing owner") |

   - C1, C5, C6 and C8 now use `ADR-028`. No "ADR 0028" remains.

**Round 2 Suggestions:**
- **Resolved:**
  - S-1, as part of Required Change 4.
  - S-2: "Branch gate" is now its own section, outside `## Impact`.
  - S-3: the ADR list now includes DESIGN §9.1 and §18.1.
  - S-4: the diagnostic goes to stderr when a standard error handle is available.
  - S-5: after the transport drains, MCP awaits the pending open and closes it.
  - S-6: the Mechanism Ledger has a coordination-isolate row.
- **Still open:** S-7. See S-1 below.

### Critical (blocking)

None.

### Moderate

None.

### Suggestions

**S-1.** Round 2 S-7 is still open.
- **The gap:** No artifact says that an unexpected catalog-host loss during startup must not leave migration-lock or exclusive SQLite handles open in the process. The T2 transition `Ready --> OwnedAlert` and the Failure table's "Desktop catalog host" row cover keeping ownership, but not releasing these native handles.
- **The risk:** If the handles leak, the next Try again can report "close other AssetWeave processes" against its own process.

**S-2.** Three more desktop scenarios assert that a contender shows no window, but the visibility observer does not cover them:
- "Focus request comes before the first window";
- "The existing workbench cannot open its catalog";
- "Defer a newer desktop launch to the existing owner".

Required Change 1 named only two scenarios, so this does not block. Running the same observer on these launches would cover every "without showing a window" claim.

## Verdict

The design and spec deltas apply all four round 2 Required Changes. The changes add no Critical or Moderate issue. The remaining items are non-blocking Suggestions. Required Change 1 adds a real-process test that is not implemented yet, so it has not been run.

VERDICT: APPROVE_WITH_CHANGES
CHANGES_APPLIED: yes

## Required Changes

All applied; none are outstanding.

1. Assumption A2, its stop rule, and the Win32 show-event test for both contender scenarios: **applied**.
2. Bounded startup busy tolerance and the transient-busy scenario: **applied**.
3. Same-schema readers fail closed on a malformed `migrate.lock`, with a matching scenario: **applied**.
4. Carried constraints C11 to C15, and `ADR-028` in C1, C5, C6 and C8: **applied**.

## Rebuttals

The revised artifacts contain no new rebuttals. The withdrawn round 1 S-2 and the round 1 S-7 item that was not adopted still stand as recorded in round 2.

## Review progress

- Validated round: 2 (scope round 2)
- Confirmation round: 3. All four Required Changes are applied.
- Repairs before round 3: added A2 with a stop rule and a visibility test, restored the 5 s startup busy budget, made same-schema readers fail closed on a malformed `migrate.lock`, added C11 to C15 and fixed the ADR-028 references, and resolved round 2 Suggestions S-1 to S-6.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Mywic2NvcGVfcm91bmQiOjMsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IlJldGFpbmVkIGRlc2t0b3Agb3duZXJzaGlwIHRocm91Z2ggZXJyb3JzIGFuZCBob3N0IHJlc3RhcnRzOyBkZWxheWVkIGZyYW1lczsgZGVmaW5lZCB0YXJnZXRlZCBmb2N1cywgcHVibGljYXRpb24gZmFpbHVyZXMsIHN0YXJ0dXAgbG9jayBvcmRlciBhbmQgYm91bmRlZCB3YWl0czsgbGV0IE1DUCBkaXNjb3ZlciBkdXJpbmcgb3BlbjsgYWRkZWQgcmVmdXNhbCBhbmQgY29uY3VycmVuY3kgc2NlbmFyaW9zLiJ9LHsicm91bmQiOjMsInJlcGFpcnMiOiJNYWRlIG5hdGl2ZSB2aXNpYmlsaXR5IGFuIGV4cGxpY2l0IGFzc3VtcHRpb24gd2l0aCBhIHBhY2thZ2VkIHByb2Nlc3MgY2hlY2s7IHByZXNlcnZlZCB0aGUgZXhpc3RpbmcgU1FMaXRlIGJ1c3kgYnVkZ2V0OyBzcGVjaWZpZWQgbWFsZm9ybWVkIG1pZ3JhdGlvbiBsb2NrIHJlZnVzYWwgZm9yIHNhbWUtc2NoZW1hIHJlYWRlcnM7IGNvbXBsZXRlZCB0aGUgY2FycmllZCBjb25zdHJhaW50cy4ifV19 -->

## Review progress

- Validated round: 3 (scope round 3)
- Repairs before round 2: "Retained desktop ownership through errors and host restarts; delayed frames; defined targeted focus, publication failures, startup lock order and bounded waits; let MCP discover during open; added refusal and concurrency scenarios."
- Repairs before round 3: "Made native visibility an explicit assumption with a packaged process check; preserved the existing SQLite busy budget; specified malformed migration lock refusal for same-schema readers; completed the carried constraints."
