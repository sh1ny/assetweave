# Design review confirmation: `capture-sources` (round 2 Required Changes)

## Metadata

- **Change:** `openspec/changes/capture-sources`, branch `feat/capture-sources`. The change directory is untracked and sits on top of `4542d69`.
- **Scope:** This confirms the three sets of Required Changes from the round-2 `review.md`. It is not a new review. No files were edited.
- **Read:** `review.md` in full; `design.md` lines 55–99 and 195–244 (D5, D6, the decision summary, the Assumptions, the Failure & Visibility table, Resource Bounds, Flow & State Gaps and the Mechanism Ledger); `specs/mcp-stdio/spec.md` in full; `specs/artwork-capture/spec.md` lines 30–59; `specs/desktop-workbench/spec.md` lines 85–119.
- **Not re-checked:** Round-2 Suggestions 1–7, the code citations, the DESIGN.md text and the approved UI design note and mockup. These are outside the confirmation scope.

## Findings

### Critical

None.

### Moderate

None. All three Required Changes are present.

**RC1 (round-2 M1): exit after EOF with a still-closing reader.** Done.
- **D5** (`design.md:61`): after the library closes and stdout/stderr flush, the console now closes its "reader-supervision ports and call[s] `exit(exitCode)`". It states that a blocked, fenced native reader cannot keep the console alive.
- **Failure row** (`design.md:205`): "Stdio EOF with a still-closing reader" covers flushing the replies, closing the library and terminating the process. The agent sees a normal exit.
- **Flow gap 8** (`design.md:233`): adds a test that closes stdin while a reader is still held in a native call that has not settled.
- **Spec scenario** (`specs/mcp-stdio/spec.md:21–23`): "Exit while a source reader is still closing" matches the required WHEN/THEN text word for word.

**RC2 (round-2 M2): cloud availability on the same handle, plus a temporary sync-root fixture.** Done.
- **Flow gap 3** (`design.md:228`) defines the check:
  - Size, last-write time, attributes and the reparse tag are all read on the same no-follow handle.
  - The check runs at the start and at EOF of each pass.
  - A reparse entry must have an `IO_REPARSE_TAG_CLOUD*` tag, must not have `FILE_ATTRIBUTE_OFFLINE`, `FILE_ATTRIBUTE_RECALL_ON_OPEN` or `FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS`, and must have readable local data.
  - Drift in these facts is classified as `changed`. A cloud file that is no longer available is `unreadable`.
  - It also forbids reopening the file in a mode that follows the reparse point or recalls data.
- **A2** (`design.md:93`): verification uses a temporary root registered with `CfRegisterSyncRoot`. It covers fully hydrated, partial and dehydrated placeholders, includes unregister and cleanup steps, and explicitly excludes the owner's own sync roots.
- **Flow gap 8** (`design.md:233`): now says "Use A2 for cloud files". The phrase "without relying on the owner's synced folders" no longer appears anywhere in `design.md`.
- **Spec** (`specs/artwork-capture/spec.md:35, 50–52`):
  - The requirement now includes "other reparse tags SHALL be refused as `unreadable`".
  - The refusal scenario now covers "unrecognized reparse tag, or a partial or unavailable cloud placeholder". It keeps the "without … fetching remote bytes" clause.

**RC3 (round-2 M3): separate window-close and invalid batch-name scenarios.** Done.
- **Window close** (`specs/desktop-workbench/spec.md:92–102`): the old combined scenario is now two scenarios, "Close while reading" and "Close while copying". A third scenario, "Close during a separate-file batch", says the app waits for member 4's result and closes without starting or capturing members 5–9. That covers C10's "starts no further batch member" clause.
- **Batch names** (`specs/desktop-workbench/spec.md:108–110`): "Refuse a batch whose derived name is invalid" covers empty, overlong or otherwise invalid names. Nothing is submitted, the file is marked and the draft is unchanged. This matches flow gap 5 (`design.md:230`).

### Suggestions

1. **A2 fallback.** Round 2 asked that, if the `CfRegisterSyncRoot` fixture turns out to be infeasible, it be recorded as a manual verification gate with an owner. A2 has no such fallback. This is acceptable while the fixture is planned. If implementation finds the fixture can't be built, add the manual gate before closing the task rather than dropping the cloud scenarios.
2. **Repeat the availability check in the requirement.** The `IO_REPARSE_TAG_CLOUD*` and attribute predicate is only in design flow gap 3. The spec says "hydrated … when readable through the checked no-follow handle". That is enough for this confirmation. Repeating the attribute rule in the requirement would make the spec testable without reading the design.
3. **Unchanged round-2 suggestions.** Round-2 Suggestions 1–7, including absolute `capture_files` paths, the cap-refusal copy and lock-owner loss, were not re-checked. They remain open as non-blocking.

## Verdict

All three sets of round-2 Required Changes are in `design.md` and the three delta specs. They match the requested behavior and, in most places, the requested wording. No Critical or Moderate finding remains open.

VERDICT: APPROVE_WITH_CHANGES
CHANGES_APPLIED: yes

## Required Changes

None remaining. RC1, RC2 and RC3 are applied as described in Findings.

## Rebuttals

None received. The revised documents push back on none of the three Required Changes. Round-2 Suggestion 4 (absolute paths) is still neither applied nor rebutted. It stays a non-blocking suggestion.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Mywic2NvcGVfcm91bmQiOjMsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IlRyYWNrZWQgYXN5bmMgRU9GIGRyYWluLCBuby1mb2xsb3cgY2xvdWQgc291cmNlIHBvbGljeSwgdHlwZWQgbWVtYmVyIGVycm9ycywgaW5kZXhlZCBpc3N1ZSBwYXRocywgaW5kZXBlbmRlbnQgZGVza3RvcCBsZWFzZXMsIHR3byBNQ1AgcmVhZGVyIHNsb3RzLCBTdG9wIGFuZCB3aW5kb3cgY2xvc2UsIGRyYWZ0IGtleSBhbmQgYXJyaXZhbCBndWFyZHMuIn0seyJyb3VuZCI6MywicmVwYWlycyI6Ik1hZGUgY29uc29sZSB0ZXJtaW5hdGlvbiBleHBsaWNpdCBhZnRlciBFT0YsIGRlZmluZWQgdGhlIGNoZWNrZWQtaGFuZGxlIGNsb3VkIHByZWRpY2F0ZSBhbmQgc3luYy1yb290IGZpeHR1cmUsIGFuZCBhZGRlZCBhZHZlcnNhcmlhbCBjbG9zZSBhbmQgYmF0Y2gtbmFtZSBzY2VuYXJpb3MuIn1dfQ== -->

## Review progress

- Validated round: 3 (scope round 3)
- Repairs before round 2: "Tracked async EOF drain, no-follow cloud source policy, typed member errors, indexed issue paths, independent desktop leases, two MCP reader slots, Stop and window close, draft key and arrival guards."
- Repairs before round 3: "Made console termination explicit after EOF, defined the checked-handle cloud predicate and sync-root fixture, and added adversarial close and batch-name scenarios."
