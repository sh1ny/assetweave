All seven round-2 Required Changes are in place, so the verdict is `APPROVE_WITH_CHANGES` with `CHANGES_APPLIED: yes`. I didn't edit any files.

# Review

## Metadata

- **Round:** 3
- **Prior round:** Round 2 returned `APPROVE_WITH_CHANGES` with `CHANGES_APPLIED: no`. It had no Critical findings and seven Moderate ones:
  - **M1:** a stalled source read can't be cancelled.
  - **M2:** the exclusive-retry loop has no limit.
  - **M3:** D5 doesn't say which errors count, or how far its effect reaches.
  - **M4:** changed replays against an orphan use a different order.
  - **M5:** an orphan's parent directory is never flushed before registration.
  - **M6:** audit rows don't use binary64 numbers.
  - **M7:** the rollback test and the paging requirements lack evidence.

  It also made Suggestions S-a to S-f.
- **Reviewer:** Claude CLI
- **Files read:**
  - `openspec/changes/capture-core/`: `review.md` (round 2), `proposal.md`, `design.md`, `specs/artwork-capture/spec.md`, `specs/artifact-provenance/spec.md`, `specs/content-store/spec.md`, `specs/mcp-stdio/spec.md`
  - `packages/assetweave_core/lib/src/coordination_lock.dart:70–140`: has `tryAcquire` and `close`, and no `unlock`.
  - `packages/assetweave_core/lib/src/content/content_store.dart:130–169`: `_flushArtwork` is private and only called inside `publish`.
  - `packages/assetweave_core/lib/src/content/windows_content_fs.dart`: the errors thrown at lines 94, 110, 117 and 153 have no `osError`. Line 191 does attach one.
  - `packages/assetweave_core/lib/src/content/canonical_json.dart:1–90`
  - `packages/assetweave_core/lib/src/mutation/mutation.dart:100–124`: the audit row is written with `jsonEncode(change.after)`.
  - `packages/assetweave_core/lib/src/library.dart`: `database` is public (line 137), and `_checkSchema` checks table names only (lines 517–560).

**Round 2 status:**

| Change | Disposition |
|---|---|
| M1 | **Resolved.** Flow step 4 now says to stop forwarding chunks, close the staging handle, abandon the pending read, close the source handle once the read finishes, and discard its data. Assumption A1 records that dart:io can't cancel a pending read. The new "Abandoned source reads" bounds row says how this grows with retries. The content-store stall scenario says late data never reaches staging. A ledger row was also added. |
| M2 | **Resolved against the owner's choice.** See the M2 check below. |
| M3 | **Resolved.** See the M3 check below. |
| M4 | **Resolved as the owner approved.** The single-orphan retry row compares the fingerprint with the decoded manifest before checking members, and returns `CONFLICT` on a mismatch. A matching retry still verifies, then returns `CONTENT_UNAVAILABLE` if a member is unusable. D2, C2 and C6 now say the same. The scenario "A preserved fingerprint wins over unavailable content" covers both committed and orphaned operations, and confirms that retrying with the original input still returns `CONTENT_UNAVAILABLE`. |
| M5 | **Resolved as the owner approved.** Flow step 5 now verifies the orphan, then flushes the `artwork/` parent through the content store before registration. If the flush fails, it reports the error and leaves the orphan and its reservation unchanged. D1, C2 and the replay requirement were updated, and a new scenario covers a failed flush: no receipt, no audit event, orphan unchanged. One point about the store API is open (S-a). |
| M6 | **Resolved.** See the M6 check below. |
| M7 | **Resolved.** See the M7 check below. |

**M2 check.** The design follows the owner's choice:

- **Bounded acquisition.** Flow step 2 allows at most eight exclusive attempts, however many probes or other writers get in the way. The bounds row and the precedence table say the same. This also bounds the round-2 case where two writers keep blocking each other.
- **Unlock.** Step 2 adds a new `CoordinationLock.unlock`. The source confirms it doesn't exist today.
- **Exhaustion.** After the last attempt the capture rechecks the durable receipt. If there's still none, it returns retryable `SERVICE_UNAVAILABLE` without opening a source.
- **`in-progress` stays reserved for a confirmed writer.** It is returned only when the shared attempt fails (which confirms an exclusive writer), and only after a receipt recheck. D2 records the round-2 `in-progress` suggestion as rejected.
- **Test.** An event-gated shared probe is held across the injected waits, and releasing it lets a later retry go ahead. The scenario "Distinguish an observation from a writer" asserts both halves.
- **Receipt precedence.** It's preserved. The durable row wins regardless of the lock (table row 1 and D2), and the receipt is rechecked after every probe and at exhaustion.

**M3 check.**

- **Classification.** In Flow step 3:
  - file-not-found and path-not-found mean the manifest is absent;
  - format errors, and store errors that carry no OS error (a non-regular file or a short read), mean the content is invalid;
  - every other filesystem error fails closed.

  This matches the source: the store's own structural refusals throw `FileSystemException`s with no `osError` (`windows_content_fs.dart:94,110,117,153`), while genuine OS failures carry one (line 191).
- **Effect on new operations.** Step 3 says an unreadable manifest's operation ID is unknown, so it can block any new operation. The new Failure & Visibility row says new captures are refused while any plausible orphan is unreadable, registered receipts still work, and recovery lists the directory name. The spec scenario now reads "inspecting any plausible unregistered published manifest".

**M6 check.**

- **Capture audit.** Flow step 7 limits the capture audit snapshot to the artifact, operation and fingerprint identifiers. Claim values stay in the revision rows.
- **Correction audit.** The correction snapshot uses the canonicalized, re-decoded claim, and the test asserts that input `9007199254740993` is audited as `9007199254740992`, matching its revision.
- **Feasibility.** The source supports this. `canonicalContentJson` writes the binary64 value without a trailing `.0` (`canonical_json.dart:55–64`). Decoding that text gives an `int` for integral values, which `jsonEncode` in `mutate()` (`mutation.dart:117`) prints identically.

**M7 check.**

- **(a) Rollback test.** The design uses a real SQLite fault rather than a production hook. A temporary `BEFORE INSERT` trigger on `capture_receipts` fails at the before-receipt boundary, after the other domain writes. This is feasible:
  - `Library.database` is public (`library.dart:137`);
  - a TEMP trigger only exists on that connection;
  - `_checkSchema` checks table names only, so the trigger doesn't trip it.
- **(b) Paging scenarios.** The new scenario "Count whole-artifact placements" covers zero, one and two placements, with an ID only when there is exactly one. "Continue claim and revision pages in order" covers continuing both kinds of page, and rejects a claims cursor reused for another artifact.

## Findings

### Critical (blocking)

None.

### Moderate

None. All seven round-2 Moderate findings are resolved, and I found no new issue that would block apply.

### Suggestions

- **S-a. Name the store operation for the orphan flush.** Step 5 says the artwork parent is flushed "through the content store". Today, though, `_flushArtwork` is private and only runs inside `publish` (`content_store.dart:58,156`). Step 8's list of new store operations doesn't mention a public parent flush. Add one to that list, and give the error code for a failed flush; the spec only says "returns an error". An existing storage error code would do.
- **S-b. Add a wrong-cursor case for revision pages.** The new paging scenario rejects a reused cursor for claims only. Consider also rejecting a revision cursor reused for a different assertion.
- **S-c. Carried over: S-d from round 2.** The design still waits for the reconciliation isolate on EOF. That's acceptable, and as round 2 noted, no worse than before.

## Verdict

All seven round-2 Required Changes are in the design and the delta specs:

- **M2, M4 and M5** follow the choices the owner actually made, not the alternatives suggested in round 2.
- **M1, M3, M6 and M7** take the specific forms requested. The source facts they rely on were checked against tracked code and hold.
- **Open issues:** no Critical or Moderate finding is open.

## Required Changes

None remain. S-a and S-b are optional; they can be handled during apply.

## Rebuttals

- **Round 2 S-f (`ADR-029` vs `ADR 0029`): the rebuttal is accepted.** `ADR 0029` is Specwright's format for carried-constraint destinations, and C6 also gives `ADR-029 in DESIGN.md` in brackets. No change is needed.
- **Round 2 M2 (`in-progress` on exhaustion): superseded by the owner's decision.** The owner chose `SERVICE_UNAVAILABLE` after eight attempts and keeps `in-progress` for a confirmed exclusive writer. D2 records this, and the change was checked against that choice.
- **Round 2 M7(a) (an internal `beforeReceipt` checkpoint): the alternative is accepted.** A temporary SQLite trigger produces the same rollback evidence in one process, with no timeout, and needs no production fault hook.

VERDICT: APPROVE_WITH_CHANGES
CHANGES_APPLIED: yes

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Mywic2NvcGVfcm91bmQiOjMsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IkFkZGVkIGNvcHkgYW5kIHJlY29uY2lsaWF0aW9uIGRlbHRhczsgb3duZXIgYXBwcm92ZWQgcHJlZmxpZ2h0LCByZWNlaXB0IHByZWNlZGVuY2UsIHVucmVhZGFibGUtb3JwaGFuIHJlZnVzYWwsIG5vbi1nYXRpbmcgTUNQIGRpYWdub3N0aWNzLCBhbmQgYm91bmRlZCBiaW5hcnk2NCBjbGFpbSB2YWx1ZXM7IHJlc29sdmVkIHJldmlldyBjaXRhdGlvbnMsIHRlc3Qgc2VhbXMsIGFuZCByZXRhaW5lZCBkaXNrIGJvdW5kcy4ifSx7InJvdW5kIjozLCJyZXBhaXJzIjoiQm91bmRlZCBzaGFyZWQgY29udGVudGlvbiB3aXRoIHRoZSBvd25lci1zZWxlY3RlZCBlcnJvciwgY29tcGFyZWQgb3JwaGFuIGZpbmdlcnByaW50cyBiZWZvcmUgbWVtYmVyIHJlYWRzLCByZXF1aXJlZCBhIGZyZXNoIHBhcmVudCBmbHVzaCBiZWZvcmUgcmVnaXN0cmF0aW9uLCBhbmQgYWRkcmVzc2VkIHJlYWQgY2xlYW51cCwgb3JwaGFuIGVycm9ycywgYXVkaXQgY2Fub25pY2FsaXphdGlvbiBhbmQgdGVzdCBldmlkZW5jZS4ifV19 -->

## Review progress

- Validated round: 3 (scope round 3)
- Repairs before round 2: "Added copy and reconciliation deltas; owner approved preflight, receipt precedence, unreadable-orphan refusal, non-gating MCP diagnostics, and bounded binary64 claim values; resolved review citations, test seams, and retained disk bounds."
- Repairs before round 3: "Bounded shared contention with the owner-selected error, compared orphan fingerprints before member reads, required a fresh parent flush before registration, and addressed read cleanup, orphan errors, audit canonicalization and test evidence."
