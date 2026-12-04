# Review

## Metadata

- **Round:** 5. This is the owner-checkpoint scoped pass after round 4. I ran the full checklist on every current artifact.
- **Prior round:** Round 4 returned APPROVE_WITH_CHANGES with one Required Change (M1: the injected manual scheduler and explicit ticks in design.md "Test seams") and CHANGES_APPLIED: no. Item 314's standing authorization covers this documentation-only fix.
- **Reviewer:** fresh-context subagent (Claude Agent SDK, claude-opus-5-5)
- **Reviewed:**
  - **Change artifacts:** `openspec/changes/app-shell-skeleton/review.md` (round 4), `proposal.md`, `design.md`
  - **Spec deltas:** there are four, not three. All four were reviewed: `specs/desktop-workbench/spec.md`, `specs/project-catalog/spec.md`, `specs/mcp-stdio/spec.md` and `specs/library-storage/spec.md`. `proposal.md:19-22` lists all four capabilities.
  - **Template:** `openspec/schemas/specwright/templates/review.md`
  - **Live spec:** `openspec/specs/library-storage/spec.md:24-50`
  - **Approved design note:** `docs/design/app-shell/design-note.md:145-166`
  - **DESIGN.md:** line 301, the watcher cadence
  - **Core sources:** `packages/assetweave_core/lib/src/asset_weave.dart:11-21` (the injected `Clock`), `library.dart:134-220`, `errors.dart:78-84`
  - I relied on the round-4 evidence for the other ROADMAP, ADR and source citations, and re-checked the claims that could have drifted.
  - I did not read the authorship transcript.

## Findings

**Round-4 Required Change 1 (M1): applied and verified, word for word.**

- Required: "Watcher cadence, busy-open retries, status times and arrival hold and fade use that scheduler, which is a constructor input. Widget and integration tests inject a manual scheduler that never fires on its own, and trigger each poll, busy-open retry and arrival timeout with an explicit tick, including inside `tester.runAsync`. No test waits for the 500 ms or 5 s cadence."
- design.md:196 now has exactly this text. It replaces the old sentence and changes no other wording.
- The surrounding sentences still agree with it:
  - "The host starts no timers; it polls only on a `Poll` request" (:196).
  - The cross-process test still says "invoke a poll directly" (:198).
- Real-time timers can no longer drive poll, retry or arrival tests, including when a widget test opens the in-isolate host inside `runAsync`.

**Full checklist: nothing needs a change.**

- **Ownership.**
  - The State & Ownership table (:153-160) agrees with D4 and D5.
  - The host owns the watcher, its baseline and both connections.
  - The session owns the loaded window, generation, visible and local-create IDs, and selection.
  - Preferences have a single owner that writes them one at a time.
  - A local-create ID is retired only after the first successful refresh issued after the reply. Because the FIFO (:188) never runs a refresh at the same time as a write, the app's own create cannot be announced as an arrival.
- **Failures.**
  - Every row in the Failure table maps to a spec scenario: unreadable library ≠ empty, invalid cursor triggers a reload, the draft is kept, the unknown-outcome copy (D6), and refresh recovery.
  - None of these failures retries a write automatically (C3, C7).
- **Bounds.**
  - Every host request is capped at 50 rows or IDs.
  - At most one poll, one list or write operation, and one detail request run at a time. Preference writes are coalesced.
  - A refresh costs the loaded depth plus one detail, and grows with the pages the user loaded, not with catalog size (:178).
- **Write and refresh ordering.**
  - The baseline is taken before the initial page (:187).
  - Only the first-page watermark is published (:189), and a row already visible is never announced again. Together these make "Detect a commit between refreshed pages" (desktop-workbench :91-93) hold whether the commit sorts onto page 1 or a later page.
  - A rename never counts as an arrival, because revision-1 audit IDs are immutable.
- **Cursor compatibility.**
  - The changed query identity makes old binary-order cursors fail with `Invalid continuation cursor.`, while `v:2` stays.
  - `[name, id]` key validation is unchanged.
  - The `Éz`/`éA`/`éa` order is correct under ASCII-only `lower()` with UTF-8 byte order.
  - The app handles `INVALID_REQUEST` by reloading from the first page (desktop-workbench :53-55; design :169).
- **Library-storage delta.**
  - The requirement body and the unchanged scenarios match the live spec (`library-storage/spec.md:24-50`) word for word. The only new parts are the `lower()` AND line (:15) and the refusal scenario (:17-19).
  - The check sits before any filesystem probe, which matches the `_checkCompileOptions` position (`library.dart:134-135`).
- **Carried constraints C1–C8.** Each one is present at its stated destination. C8 is a doc comment on `AssetWeave.projectsCreatedAfter`, to be written during apply.
- **Assigned Windows test rules.**
  - **Tests wait on events:** host replies, preference writes and child exit are awaited (:198).
  - **One clock throughout:** the UI clock is injected, and the in-isolate host gets that same clock through `AssetWeave.open` (`asset_weave.dart:14`). Integration tests make no cross-clock comparisons (:196).
  - **No retries** (:198).
  - **Real time only as a hang guard** (:198).
  - **Poll tests tick explicitly:** this now covers widget and integration tests (:196), plus the direct poll in the cross-process test (:198).

### Critical (blocking)

None.

### Moderate

None. Round-4 M1 is resolved (see above).

### Suggestions

- **S1 (carried).** Two refinements to the engine check:
  - Map any exception from the in-memory `lower()` probe to `_unsupportedEngine`, not `internalStorageError` (`library.dart:177-185`).
  - Open the probe through the injected `engine`, so that `loadSqlite` test doubles can exercise the refusal.
- **S2 (carried).** During apply, optionally reword the live mcp-stdio self-test requirement to "the library's SQLite requirements". The behaviour already holds through `Library.open`.
- **S3 (carried).** Add an `EXPLAIN QUERY PLAN` test under `trusted_schema=OFF`. It should show the `(lower(name), name, id)` index serving both the boundary and `ORDER BY`, with no temp B-tree.
- **S4 (carried).** In the `0001_v1.dart` doc comment, note that a later migration must use `DROP INDEX IF EXISTS projects_name` and create the expression index with `IF NOT EXISTS`.
- **S5 (carried).** Several open failures share `SERVICE_UNAVAILABLE`, but only a busy open should retry at the watcher cadence (:166).
  - The host should classify busy with `identical(error, busyStorageError)` and send a typed busy reply.
  - Otherwise an unsupported engine or a newer catalog would be retried on every tick.
- **S6 (carried).** At :191, say "before the settings read for this open **completes**". This matches desktop-workbench :27.
- **S7 (carried).** Seed the integration host's fixed time from the fake UI clock at spawn, so that literally one injected source drives both.
- **S8 (new). Arrival fade.**
  - :196 puts the fade on the scheduler, but the explicit-tick list names only the "arrival timeout".
  - The approved note has a 1.6 s fade and a reduced-motion variant (design-note.md:155,164). Either name fade completion as a tick, or have tests assert the tint state right after the hold tick without pumping real frames for the fade.
- **S9 (new). Busy-open tests and the 5 s busy timeout.**
  - A busy-open test that holds a real SQLite lock waits about 5 s of real time inside `Library.open` (busy timeout 5000 ms) before the busy reply arrives.
  - This is still an awaited event, not a timing assertion. But either drive busy-open widget tests through a `CoreHost` test double that returns the typed busy reply, or set the hang guard well above the busy timeout.

## Verdict

VERDICT: APPROVE

## Required Changes

None. Round-4 Required Change 1 (M1) is applied and verified word for word at design.md:196.

CHANGES_APPLIED: n/a

## Rebuttals

- **Round-4 M1:** fixed (design.md:196). Verified by the reviewer in round 5.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6NSwic2NvcGVfcm91bmQiOjUsImV4dGVuZGVkIjp0cnVlLCJsb2ciOlt7InJvdW5kIjoyLCJyZXBhaXJzIjoiRGVmaW5lZCB3YXRjaGVyIGFuZCBhcnJpdmFsIGxvb2t1cCwgZmlyc3QtcGFnZSB3YXRlcm1hcmsgYW5kIHNlcmlhbGl6ZWQgcmVmcmVzaC9wYWdpbmc7IGtlcHQgbGlicmFyeSBzZXR0aW5nczsgaGFuZGxlZCB1bmtub3duIHNhdmVzOyBzcGVjaWZpZWQgQVNDSUkgaW5kZXgsIGNvbXBhcmlzb24gYW5kIHRlc3Qgc2VhbXMuIn0seyJyb3VuZCI6MywicmVwYWlycyI6IkFzc2lnbmVkIFVJIGNsb2NrIGFuZCBob3N0IHJlcXVlc3QgYm91bmRhcmllczsgc3BlY2lmaWVkIGFsbCBjb21wYXJhdG9yIGtleXM7IGFkZGVkIGFwcHJvdmVkIGVuZ2luZSByZWZ1c2FsIGFuZCBzZXR0aW5ncyBvcmRlcmluZyB0byB0aGUgc3BlYyBkZWx0YXMuIn0seyJyb3VuZCI6MywiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJTdGFuZGluZyBvd25lciBhdXRob3JpemF0aW9uLCBpdGVtIDMxNDogZG9jdW1lbnRhdGlvbi1vbmx5IHdvcmRpbmcgcmVxdWlyaW5nIGEgZml4ZWQgaW50ZWdyYXRpb24gaG9zdCBjbG9jayBhbmQgZXhjbHVkaW5nIGNyb3NzLWNsb2NrIGFuZCBNQ1AgZGF0ZSBjb21wYXJpc29ucy4gTm8gQ3JpdGljYWwgZmluZGluZ3Mgb3IgYmVoYXZpb3VyLCBjb250cmFjdCwgb3Igc2NvcGUgY2hhbmdlcy4ifSx7InJvdW5kIjo0LCJyZXBhaXJzIjoiTWFkZSB0aGUgZml4ZWQgaW50ZWdyYXRpb24gaG9zdCBjbG9jayBtYW5kYXRvcnksIGZvcmJhZGUgY3Jvc3MtY2xvY2sgY29tcGFyaXNvbnMsIGFuZCBzcGVjaWZpZWQgSUQvbmFtZS9vcmRlciBhc3NlcnRpb25zIGZvciBleHRlcm5hbCB3cml0ZXMuIn0seyJyb3VuZCI6NCwiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJTdGFuZGluZyBvd25lciBhdXRob3JpemF0aW9uLCBpdGVtIDMxNDogc3RhdGUgdGhhdCB0ZXN0IHNjaGVkdWxlcnMgYXJlIGluamVjdGVkIGFuZCBkcml2ZSBwb2xscywgcmV0cmllcyBhbmQgYXJyaXZhbCB0aW1pbmcgd2l0aCBleHBsaWNpdCB0aWNrcy4gVGhlIHByaW9yIHJldmlldyBjbGFzc2lmaWVkIHRoaXMgYXMgZG9jdW1lbnRhdGlvbi1vbmx5IHdpdGggbm8gQ3JpdGljYWwgZmluZGluZyBvciBiZWhhdmlvdXIsIGNvbnRyYWN0LCBvciBzY29wZSBjaGFuZ2UuIn0seyJyb3VuZCI6NSwicmVwYWlycyI6Ik1hZGUgdGhlIGNvbnN0cnVjdG9yLWluamVjdGVkIG1hbnVhbCBzY2hlZHVsZXIgYW5kIGV4cGxpY2l0IHRlc3QgdGlja3MgbWFuZGF0b3J5LCBpbmNsdWRpbmcgaW5zaWRlIHRlc3Rlci5ydW5Bc3luYy4ifV19 -->

## Review progress

- Validated round: 5 (scope round 5)
- Repairs before round 2: "Defined watcher and arrival lookup, first-page watermark and serialized refresh/paging; kept library settings; handled unknown saves; specified ASCII index, comparison and test seams."
- Repairs before round 3: "Assigned UI clock and host request boundaries; specified all comparator keys; added approved engine refusal and settings ordering to the spec deltas."
- Owner round 3: `scoped-pass` — "Standing owner authorization, item 314: documentation-only wording requiring a fixed integration host clock and excluding cross-clock and MCP date comparisons. No Critical findings or behaviour, contract, or scope changes."
- Repairs before round 4: "Made the fixed integration host clock mandatory, forbade cross-clock comparisons, and specified ID/name/order assertions for external writes."
- Owner round 4: `scoped-pass` — "Standing owner authorization, item 314: state that test schedulers are injected and drive polls, retries and arrival timing with explicit ticks. The prior review classified this as documentation-only with no Critical finding or behaviour, contract, or scope change."
- Repairs before round 5: "Made the constructor-injected manual scheduler and explicit test ticks mandatory, including inside tester.runAsync."
