# Tasks

## Test map

Core test paths in this table are relative to `packages/assetweave_core`; MCP paths are relative to `apps/assetweave_mcp`.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Validate source labels and capture metadata | Capture a named sequence in the supplied order | Core `test/capture_test.dart` | preserves members in submission order | green |
| Validate source labels and capture metadata | Capture a single file with a free-form kind | Core `test/capture_test.dart` | preserves bytes and labels but not the source path | green |
| Validate source labels and capture metadata | Reject invalid metadata before any source read | Core `test/capture_test.dart` | rejects malformed capture metadata before opening files | green |
| Validate source labels and capture metadata | Reject unsafe member names or invalid media types | Core `test/capture_test.dart` | rejects malformed capture metadata before opening files | green |
| Bound and verify the file copy | Preserve exact bytes at an allowed size | Core `test/capture_test.dart` | enforces the inclusive member and aggregate byte limits | green |
| Bound and verify the file copy | Refuse oversized metadata | Core `test/capture_test.dart` | refuses oversized combined metadata without opening files | green |
| Bound and verify the file copy | Refuse a missing, empty, non-file, oversized or stalled source | Core `test/capture_test.dart` | refuses invalid files and abandons a stalled source | green |
| Bound and verify the file copy | Detect a change between passes | Core `test/capture_test.dart` | rejects a same-size edit between the two file passes | green |
| Publish artwork before atomically registering it | Capture claims and inputs and place a candidate | Core `test/capture_test.dart` | commits artifact, claims, inputs, and foreign placement in one event | green |
| Publish artwork before atomically registering it | Refuse invalid catalog references before reading a source | Core `test/capture_test.dart` | rejects bad catalog references without reading files | green |
| Publish artwork before atomically registering it | Roll back failed registration without erasing the orphan | Core `test/capture_recovery_test.dart` | rolls back at receipt insertion and keeps the published orphan | green |
| Resolve operation receipts across processes | Inspect an unknown, interrupted or committed operation | Core `test/capture_recovery_test.dart` | killed publisher leaves an orphan that replays under its original ID | green |
| Resolve operation receipts across processes | Observe another process without consuming the sources | Core `test/capture_recovery_test.dart` | killed publisher leaves an orphan that replays under its original ID; concurrent process and isolate claims do not read duplicate sources | green |
| Resolve operation receipts across processes | Distinguish an observation from a writer | Core `test/capture_recovery_test.dart` | shared observation exhausts the bound without reporting a writer | green |
| Resolve operation receipts across processes | Report preserved content that no longer verifies | Core `test/capture_recovery_test.dart` | compares committed and orphan fingerprints before verifying bytes | green |
| Resolve operation receipts across processes | Refuse to choose between two orphans | Core `test/capture_recovery_test.dart` | refuses two published owners of one operation | green |
| Resolve operation receipts across processes | Refuse to overlook an unreadable potential orphan | Core `test/capture_recovery_test.dart` | refuses an unreadable manifest without opening sources | green |
| Replay captures without rewriting artwork | Replay a committed capture or a published orphan | Core `test/capture_recovery_test.dart` | killed publisher leaves an orphan that replays under its original ID | green |
| Replay captures without rewriting artwork | Do not register an orphan if the parent flush fails | Core `test/capture_recovery_test.dart` | failed orphan flush leaves evidence but no receipt | green |
| Replay captures without rewriting artwork | Reject a changed replay | Core `test/capture_recovery_test.dart` | refuses changed file bytes and a different member order on replay | green |
| Replay captures without rewriting artwork | A preserved fingerprint wins over unavailable content | Core `test/capture_recovery_test.dart` | compares committed and orphan fingerprints before verifying bytes | green |
| Replay captures without rewriting artwork | Keep separate operations separate | Core `test/capture_test.dart` | equal bytes under distinct operations remain separate | green |
| Read cataloged artwork without trusting external bytes | Read a captured member after the source is gone | Core `test/capture_test.dart` | preserves bytes and labels but not the source path | green |
| Read cataloged artwork without trusting external bytes | Preserve facts when the stored content is missing or changed | Core `test/capture_test.dart` | keeps catalog facts after manifest or member corruption | green |
| Read cataloged artwork without trusting external bytes | Refuse a missing artifact or ordinal | Core `test/capture_test.dart` | refuses missing artifact and member IDs | green |
| Page artifacts without reading content files | Continue across a tied timestamp and a reopen | Core `test/capture_test.dart` | pages a timestamp tie by ID after reopen without reading bytes | green |
| Page artifacts without reading content files | Count whole-artifact placements | Core `test/capture_test.dart` | counts zero, one and two placements | green |
| Page artifacts without reading content files | Refuse a page for another asset or visibility filter | Core `test/capture_test.dart` | binds artifact cursors to asset and visibility | green |
| Hide and unhide artifacts without purging them | Hide again and then unhide an artifact | Core `test/capture_test.dart` | audits every artifact visibility command without changing placement | green |
| Hide and unhide artifacts without purging them | Refuse a stale or missing artifact visibility update | Core `test/capture_test.dart` | stale or missing artifact revisions write nothing | green |
| Report capture recovery without repairing the library | Reconcile a mixed library after an interruption | Core `test/capture_recovery_test.dart` | reconciles the catalog and store without repairs | green |
| Report capture recovery without repairing the library | An unreadable manifest does not supply an operation ID | Core `test/capture_recovery_test.dart` | refuses an unreadable manifest without opening sources | green |
| Record artifact-level inputs with the capture | Keep two uses of the same input separate | Core `test/capture_test.dart` | commits artifact, claims, inputs, and foreign placement in one event | green |
| Record artifact-level inputs with the capture | Reject self-edges and cycles at the lineage write boundary | Core `test/capture_test.dart` | rejects a self-edge and reverse edge inside the lineage mutation | green |
| Record one sourced assertion per field | Preserve the supplied claim and its source | Core `test/provenance_test.dart` | reads the initial claim with its source and capture actor | green |
| Record one sourced assertion per field | Reject invalid or repeated claims without a partial batch | Core `test/capture_test.dart` | rejects malformed capture metadata before opening files | green |
| Record one sourced assertion per field | Use the manifest's binary64 number rules | Core `test/provenance_test.dart` | uses binary64 numbers for replay, claim history and correction audit | green |
| Read current claims and immutable history | Distinguish known null, unknown, absent and not recorded | Core `test/provenance_test.dart` | distinguishes four claim states without adding a row | green |
| Read current claims and immutable history | Read provenance after content loss | Core `test/provenance_test.dart` | reads claims, pages and revisions without artwork bytes | green |
| Read current claims and immutable history | Refuse an unknown artifact or assertion | Core `test/provenance_test.dart` | refuses unknown artifact and assertion reads | green |
| Read current claims and immutable history | Continue claim and revision pages in order | Core `test/provenance_test.dart` | reads claims, pages and revisions without artwork bytes | green |
| Correct a claim without rewriting its prior revisions | Correct a state and its evidence | Core `test/provenance_test.dart` | corrects claims without rewriting their history or artifact | green |
| Correct a claim without rewriting its prior revisions | Refuse stale revisions and field renames | Core `test/provenance_test.dart` | rejects stale, missing, renamed and malformed corrections | green |
| Correct a claim without rewriting its prior revisions | Refuse a correction for a missing assertion | Core `test/provenance_test.dart` | rejects stale, missing, renamed and malformed corrections | green |
| Correct a claim without rewriting its prior revisions | Refuse an invalid correction before checking the revision | Core `test/provenance_test.dart` | rejects stale, missing, renamed and malformed corrections | green |
| Stage a member against pre-hashed bytes | Write and flush a matching member | Core `test/content_store_test.dart` | stages equal bytes separately and records ordered digests | green |
| Stage a member against pre-hashed bytes | Refuse the first chunk that crosses a budget | Core `test/content_store_test.dart` | refuses a copy chunk past each byte budget | green |
| Stage a member against pre-hashed bytes | Retain staging when a copy read stalls | Core `test/content_store_test.dart` | stops a staged copy at the injected deadline | green |
| Reconcile without repairing | Report a mix of healthy and unavailable content | Core `test/content_store_test.dart` | reconciles the supplied registration set without writing | green |
| Reconcile without repairing | An orphan and its leftover reservation | Core `test/content_store_test.dart` | reports a moved orphan and its leftover reservation in separate categories | green |
| Reconcile without repairing | Keep names for unreadable or unknown entries | Core `test/content_store_test.dart` | keeps unknown artwork names without trusting links or stray markers | green |
| Reconcile without repairing | A same-size edit needs a digest check | Core `test/content_store_test.dart` | leaves same-size edits to explicit verification and original reads | green |
| Reconcile without repairing | Refuse a valid manifest that differs from the receipt | Core `test/content_store_test.dart` | refuses registered content under a different valid fingerprint | green |
| Report content reconciliation on startup | Report preserved evidence before the ready banner | MCP `test/stdio_test.dart` | reports content counts before ready without paths or IDs | green |
| Report content reconciliation on startup | Clean or refused library | MCP `test/stdio_test.dart` | omits content counts for a clean or refused library | green |
| Report content reconciliation on startup | Start on non-Windows | MCP `test/stdio_test.dart` | omits content counts for a clean or refused library (non-Windows) | green |
| Report content reconciliation on startup | The library opens but the scan fails | MCP `test/stdio_test.dart` | keeps catalog tools available after a failed startup scan | green |
| Report content reconciliation on startup | A tool response does not wait for reconciliation | MCP `test/stdio_test.dart` | returns catalog data while startup reconciliation is gated | green |

## 1. Add the capture schema

- [x] 1.1 Add `capture_schema_test.dart` for a v2 upgrade, preserved existing catalog and audit rows, and refusal of a v3 catalog without its tables. Run it before adding v3.
- [x] 1.2 Record ADR-029 and C6 in `DESIGN.md`. Align the capture references, receipt ordering, provenance numbers and duplicate behavior, M3 exit test, and MCP startup wording in `DESIGN.md` and `ROADMAP.md`. Run `openspec validate capture-core --strict`.
- [x] 1.3 Add and guard v3 tables; update schema recognition and candidate placement. Update older fixture inserts and version checks. Verify `capture_schema_test.dart`, `library_test.dart`, `candidates_test.dart`, changed coordination cases, and the MCP placement test.

## 2. Bound staging and verify the store

- [x] 2.1 Verify A1 against the pinned Dart SDK file stream and random-access dispatch, and add an event-gated late-read test. Add first failing staging-budget and registration-fingerprint cases to `content_store_test.dart`.
- [x] 2.2 Implement async staged writes, fingerprint-only calculation, full-artwork verification, precise orphan discovery, the orphan parent flush, and registered fingerprint reconciliation. Verify all content-store test rows and mark the changed rows green.

## 3. Capture, replay, and manage artifacts

- [x] 3.1 Add failing cases in `capture_test.dart` and `capture_recovery_test.dart` for capture, artifact operations, recovery, reverse edges, and the two-process and two-isolate lock boundaries. Confirm the new scenarios fail before implementation.
- [x] 3.2 Implement typed inputs, async pre-hash and timeout, operation locks, receipt lookup and replay, catalog preflight, and audited capture composition with initial claims and edges. Keep C3 and C5 at the typed boundary and C1 and C2 in the capture delta. Verify the capture and replay rows.
- [x] 3.3 Add artifact detail, original reads, visibility, pages and histories, input reads, and core reconciliation registration facts. Keep C4 in the capture delta. Run both capture test files and mark their rows green.

## 4. Read and correct provenance

- [x] 4.1 Add and run failing cases in `provenance_test.dart` for current claims, paging, an audited correction, invalid and stale inputs, and binary64 numbers.
- [x] 4.2 Implement typed provenance reads, history and correction using the same normalized values as capture. Keep C7 in the provenance delta. Verify `provenance_test.dart` and its capture callers, and mark the provenance rows green.

## 5. Keep MCP tools available during startup recovery

- [x] 5.1 Add a failing gated stdio case and extend startup diagnostics coverage to a genuinely registered unavailable artifact.
- [x] 5.2 Keep MCP tool readiness separate from Windows startup reconciliation and preserve stderr counts and failure notices. Keep C8 in the MCP delta. Verify the scoped stdio cases and mark them green.
- [x] 5.3 Run strict OpenSpec validation, formatting and analysis for changed code, and the affected test files. Leave Explorer and end-to-end agent capture to the M3 milestone checks.

## Workflow follow-up

- Run Claude pre-ship review. Open the PR as KintsugiBot, request Codex and KintsugiReview as sh1ny, and watch Windows CI and both GitHub reviews.
- Check fetched main for migration conflicts, archive on the same PR branch once the code head is ready, and leave the merge to the owner.
