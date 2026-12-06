# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Capture coordinates the file store, catalog mutation, claims, and lineage. |
| T2 State | Yes | Artifacts, revision rows, receipts and five receipt states. |
| T3 Concurrency | Yes | A file copy spans asynchronous reads and an operation lock shared by processes. |
| T4 Boundaries | Yes | A numbered SQLite migration, manifest metadata, and typed core APIs. |
| T5 Volume | Yes | Artifacts, claims, edges and preserved directories accumulate. |
| T6 Risk | Yes | Interrupted capture can strand published files; incorrect replay can attach the wrong bytes to an operation. |

TIER: FULL

## Context

- `packages/assetweave_core/lib/src/library.dart:132,278–297` lists schema v1 and v2 and opens the catalog under the migration guard when there is a new schema. `packages/assetweave_core/lib/src/store/migrations/0002_catalog.dart:49–59` defines the candidate's foreign key to `artifacts`.
- `packages/assetweave_core/lib/src/candidates.dart:97–145` checks the slot and artifact and can insert a candidate and its first revision inside the caller's mutation. Its schema-existence check is only needed before the artifact table ships. `packages/assetweave_core/lib/src/mutation/mutation.dart:76–123` provides the write transaction, actor, watermark, clock and final audit insert.
- `packages/assetweave_core/lib/src/content/content_store.dart:60–105,134–155,170–185` stages and publishes without replacing the target and verifies originals. Its current member writer reads the source synchronously and checks only the per-member ceiling. `packages/assetweave_core/lib/src/content/content_manifest.dart:92–157` computes the canonical fingerprint during manifest encode and decode; it has no fingerprint-only API. `packages/assetweave_core/lib/src/content/content_store.dart:188–237,259–271` reconciles a map of artifact IDs to operation IDs and does not compare the registered fingerprint.
- `packages/assetweave_core/lib/src/coordination_lock.dart:78–134` opens empty library lock files, can avoid creating one, and distinguishes lock contention from other errors. `packages/assetweave_core/lib/src/catalog_store.dart:42–51,67–83` provides revision conflict and keyset snapshot helpers.
- `packages/assetweave_core/lib/src/asset_weave.dart:140–144` invokes reconciliation without registration facts today. `apps/assetweave_mcp/lib/src/server.dart:31,58–78` consumes that API on Windows and reports non-zero counts on stderr. `apps/assetweave_mcp/lib/src/transport.dart:62–67` registers only the catalog operations. This change leaves that registration unchanged.
- See [proposal.md](proposal.md) for the approved boundary with capture-sources and media-and-viewer.

## Decisions

### D1: Publish before one audited registration

- **Choice:** Keep the existing content store as the only publisher. Check stable catalog references before reading files for a new operation, then repeat those checks in the one audited mutation after publication. On orphan replay use the preserved manifest and flush the artwork parent before registration. No transaction spans file I/O. A receipt, not filesystem presence, proves registration.
- **Rejected:** Reserve catalog rows before staging or publish inside the transaction. The first would make partial content look registered; the second would hold the SQLite write lock across file I/O and still leave a filesystem commit boundary. Deferring all reference checks until registration would also strand content for a request that could never succeed.
- **Reversal cost:** high
- **Important:** yes, binds which copy is authoritative after a crash and which invalid references can leave an orphan.
- **Chosen by:** user

### D2: Use the operation lock across both file passes

- **Choice:** Reuse the coordination lock with a canonical `capture-<operationId>.lock` filename. A status read uses a shared probe without creating lock state; only a confirmed exclusive writer can produce `in-progress`. Shared probe contention has a fixed retry budget and returns retryable `SERVICE_UNAVAILABLE` at exhaustion. The durable receipt wins over either lock. A retry compares the submitted fingerprint against the receipt or matching orphan manifest before verifying members.
- **Rejected:** A database in-progress row or a process-local map. An abandoned row needs recovery and a map cannot report another process's work. Reporting `in-progress` when the retry budget expires would mistake a shared reader for a writer.
- **Reversal cost:** medium
- **Important:** yes, binds cross-process behavior and the error when a changed replay meets unavailable content.
- **Chosen by:** user

### D3: Build on the existing catalog transaction and page APIs

- **Choice:** Implement the capture coordinator separately from artifact, claim and input SQL. Reuse the candidate placement method in registration and the catalog revision and page helpers for reads. Keep shape validation and manifest metadata decoding together so a valid original submission can be replayed under the same rules.
- **Rejected:** Put copy, SQL, and adapter parceling into one command file. That would make the desktop and MCP code share capture orchestration instead of typed core operations, and tie catalog-only reads to the filesystem.
- **Reversal cost:** low
- **Important:** no; this is internal module organization under the approved adapter boundary.
- **Chosen by:** agent

### D4: Apply the manifest's number rules to claims

- **Choice:** Use the same binary64 canonicalization for typed claims, stored JSON and manifest fingerprints. Validate Unicode and finite numbers before staging. Limit nesting to 64 containers and canonical capture metadata and correction inputs to 256 KiB each.
- **Rejected:** Add a separate integer encoding so claim values exceed the precision the manifest uses, or allow unbounded corrections. The first would make numeric equality depend on which field held the number; the second would bypass the checks for capture metadata.
- **Reversal cost:** medium
- **Important:** yes, binds claim values, replay identity and input bounds.
- **Chosen by:** user

### D5: Fail closed when reading a plausible orphan

- **Choice:** Distinguish invalid or genuinely absent manifests from I/O failures. If an unregistered directory might contain this operation and its manifest cannot be inspected due to I/O, return a retryable `SERVICE_UNAVAILABLE` rather than stage another artifact.
- **Rejected:** Treat unreadable manifests as absent in receipt lookups. A transient access failure could hide the only preserved copy and leave two artifacts claiming the same operation.
- **Reversal cost:** low
- **Important:** yes, changes the result of a retry during an I/O failure.
- **Chosen by:** user

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Core copy and source stability | Core bounds and verifies copy; capture-sources adds handle stability and adapters | Move all copy to capture-sources | medium | yes | user |
| S2 | Requests, gaps, and clip pins | Requests and gaps in M6; clip pins in M5 | Move later records into M3 | high | yes | user |
| S3 | Claim operations | Core reads, history and correction now; adapters in media-and-viewer | Defer core operations with adapters | medium | yes | user |
| S4 | Startup reconciliation | Keep diagnostics without delaying tools | Gate first use on a library-wide scan | low | yes | user |
| D1 | Publish before registration | Check references twice; flush an orphan again before registration | Hold SQLite across file I/O or strand known-invalid requests | high | yes | user |
| D2 | Cross-process coordination and replay precedence | Exclusive writer, bounded shared contention, compare receipt or manifest before member reads | False writer state or verify members before checking identity | medium | yes | user |
| D3 | Core modules | Reuse store, catalog and mutation APIs with a capture coordinator | Put file, database and adapter logic together | low | no | agent |
| D4 | Claim values | Binary64 JSON with explicit bounds | Separate integer encoding or unbounded corrections | medium | yes | user |
| D5 | Orphan access | Refuse retry while a plausible orphan is unreadable | Treat an I/O failure as absence | low | yes | user |

## Assumptions

- **A1:** Dart's asynchronous file API cannot cancel a read already pending in the OS. The copy must stop forwarding data immediately and let the read settle before closing the source handle. The current synchronous writer does not establish how an outstanding Windows read behaves. Depends on it: the event-gated copy deadline test and source cleanup.

## Carried constraints

- **C1:** The receipt is the last domain row in the only registration mutation. `mutate()` inserts the audit event after the domain rows. Kind: invariant. Destination: spec: specs/artwork-capture/spec.md → Requirement: Publish artwork before atomically registering it.
- **C2:** Replaying an orphan compares the preserved fingerprint before verifying members, then flushes the artwork parent before registration. It uses the preserved artifact ID and manifest without copying bytes. Kind: invariant. Destination: spec: specs/artwork-capture/spec.md → Requirement: Replay captures without rewriting artwork.
- **C3:** Capture core proves the copied bytes match, but does not check the file identity or mtime across opens. Capture-sources owns that policy and does not replace the core's byte checks. Kind: deliberate gap. Destination: doc comment: packages/assetweave_core/lib/src/capture/capture_input.dart FileSource.
- **C4:** Artifact visibility is independent of candidate visibility and cannot remove bytes. Kind: invariant. Destination: spec: specs/artwork-capture/spec.md → Requirement: Hide and unhide artifacts without purging them.
- **C5:** Initial input edges refer only to artifacts. Clip pins and gap records are not accepted by the capture command. Kind: deliberate gap. Destination: doc comment: packages/assetweave_core/lib/src/capture/capture_input.dart CaptureInput.
- **C6:** Status probes cannot make a duplicate report `in-progress`; a replay compares its submitted fingerprint before checking preserved members. Kind: invariant. Destination: ADR 0029 (ADR-029 in DESIGN.md).
- **C7:** Claims share the manifest's binary64 rules rather than giving typed callers a separate number encoding. Kind: invariant. Destination: spec: specs/artifact-provenance/spec.md → Requirement: Record one sourced assertion per field.
- **C8:** Tool readiness does not depend on the result of Windows startup reconciliation. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Report content reconciliation on startup.

## Diagrams (FULL)

### Components (T1)

```mermaid
flowchart LR
  API[AssetWeave core API] --> Capture[Capture coordinator]
  Capture --> Lock[Operation lock]
  Capture --> Files[Immutable content store]
  Capture --> Catalog[Artifact catalog]
  Capture --> Mutation[Mutation engine]
  Mutation --> Catalog
  Mutation --> Claims[Claims and input edges]
  Mutation --> Candidates[Candidate placement]
  Catalog --> DB[(SQLite)]
  Claims --> DB
  Candidates --> DB
  API --> Catalog
  API --> Claims
```

### Receipt observations (T2)

```mermaid
stateDiagram-v2
  [*] --> absent
  absent --> in_progress: writer takes lock
  in_progress --> absent: no receipt and no published manifest
  in_progress --> orphan: writer exits after publication
  in_progress --> committed: receipt commits
  orphan --> committed: matching verified replay
  orphan --> unavailable: matching manifest has invalid members
  committed --> unavailable: preserved content fails verification
```

`in_progress` in the diagram is `in-progress` on the wire. Two matching orphans are a conflict, not a receipt state.

### Writer and concurrent caller (T3)

```mermaid
sequenceDiagram
  participant A as Capturing process
  participant L as Operation lock
  participant F as Content store
  participant D as SQLite
  participant B as Competing process
  A->>D: Read receipt
  A->>L: Acquire exclusive lock
  A->>D: Recheck receipt
  A->>A: Hash listed sources
  A->>F: Copy and verify, then publish
  B->>D: No receipt yet
  B->>L: Lock held
  B->>D: Recheck before returning in-progress
  A->>D: Commit registration and receipt
  B->>D: Read committed receipt even while A holds the lock
  A->>L: Close handle
```

### Data across the publication boundary (T4)

```mermaid
flowchart LR
  Input[Typed metadata and local files] -->|Normalize labels and hash bytes| Candidate[Path-free descriptor and member digests]
  Candidate -->|Compare while copying| Staging[Staging files]
  Staging -->|Flush and rename| Published[Published manifest and members]
  Published -->|Register once| DB[(Artifact and receipt)]
  DB -->|Verify stored identity| Original[Verified original bytes]
  Published --> Original
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Operation name and lock | Capture coordinator, kernel | Empty file remains; lock lasts for the handle | Closing or process death releases ownership | Kernel lock, not the file presence |
| Normalized metadata and first-pass counts and digests | Capturing call | Until it returns | Recompute on retry; never keep source paths in results or stored data | The normalized in-memory request for this call |
| Staging, reservations and published bytes | Content store | Kept on failure; immutable after publish | No automatic repair or deletion | Published manifest and members for preserved bytes |
| Artifact metadata and members | Artifact catalog via capture registration | Library lifetime | No rewrite; visibility is an independent revision | SQLite |
| Visibility history | Artifact catalog | Library lifetime | Append snapshots at matching revisions | SQLite joined to the audit event |
| Claims and input edges | Claim and lineage repositories in the mutation | Library lifetime | Claims advance to immutable revisions; input corrections and gap records are out of scope | SQLite identity and current-revision pointer |
| Receipt | Capture registration | Library lifetime | No rewrite; availability is checked separately | SQLite, cross-checked against the preserved manifest |
| Recovery report | Capture reads catalog and calls content store | One read | Rerun after writes for a fresh observation | The catalog registration snapshot and filesystem observations |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Metadata validation | No file or catalog changes | Correct the input | Yes | Caller receives `INVALID_REQUEST` with issue paths |
| Source pre-hash or copy | Source cannot be read, exceeds limits, stalls, or differs between passes | Fix or replace the source; staging, if any, remains | Yes; a new attempt gets its own artifact staging directory | Caller receives path-free `INCOMPLETE_CAPTURE`; recovery lists partial staging |
| Operation lock | Active writer, unreadable lock, or process exit | Retry when a writer is no longer active, or fix access; the kernel releases locks on exit | Yes | Caller gets `in-progress` for an exclusive writer or `SERVICE_UNAVAILABLE` for unusable coordination files |
| Unreadable orphan manifest | A genuine I/O failure prevents identifying an unregistered manifest | Restore access and retry. Recovery lists the directory name without inferring the operation ID. | Yes | Registered receipts still work; new captures are refused while any plausible orphan is unreadable |
| Content publication | Failed before rename, or interruption after rename | Keep the stage or published orphan; retry an intact orphan with the same operation | Yes; no automatic deletion or replacement | Caller receives an error; recovery distinguishes staging and orphans |
| Registration | Authoritative reference check or catalog write fails after publish | Roll back catalog writes and retain the orphan; replay is possible if the cause clears | Yes | Caller receives the domain or storage error; no audit event appears |
| Artifact or receipt verification | Published manifest or bytes fail a check | Read the retained catalog facts; no repair by capture | Read retry is safe; capture replay does not replace the old bytes | Detail or receipt reports `unavailable`; originals and matching committed retries return `CONTENT_UNAVAILABLE` |
| Reconciliation | Store root cannot be inspected or content is unavailable | The report does not repair contents; tools can respond while it runs or fails | Yes | Core caller receives the report or error; Windows MCP logs counts or a path-free startup diagnostic |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Capture source list and metadata | Limits in `artwork-capture`; claim bounds in `artifact-provenance` | Reject invalid or oversized metadata before opening a file; abort when a source chunk would cross a byte limit | Source-read deadline in `artwork-capture` | Two file passes for a new operation; only the first pass on the submitted files for a replay |
| Copy and verification buffers | One bounded chunk per active member; the requested original allocates only its verified member bytes | Read or write one chunk at a time; hash verification for other members retains no bytes | The copy checks the source read deadline, not the SQLite busy timeout | O(member bytes), not O(aggregate) memory per capture |
| Concurrent operations | One exclusive writer per operation ID; at most eight nonblocking exclusive attempts under shared-only contention | A duplicate writer does not read its sources; exhausted shared-only contention is retryable `SERVICE_UNAVAILABLE` | A live writer never causes a wait; a contender yields with the injected wait between attempts | Unrelated operations do not serialize file reads; SQLite serializes commits |
| Artifact, visibility and claim lists | Existing keyset limits; members and placements fetched for the returned page | Return continuation; do not touch files | Existing SQLite timeout | Indexed order and scope; a page does not load the full catalog |
| Orphan discovery | One streamed scan of published directory entries when there is no receipt | Skip registered IDs before opening manifests; keep at most two matches | No additional timeout | Linear directory enumeration and up to 384 KiB parsed and fingerprinted per unregistered manifest; retained orphans add to later scan cost |
| Reconciliation | One registered identity per artifact and one report entry per anomaly; one startup scan per Windows MCP process | No content hashes and no retries; the console never gates tool readiness on the scan | No additional timeout | Linear in catalog and directory contents; the filesystem walk runs off the tool isolate |
| Cycle check | One reachable set of currently effective edges per new input | Recursive query uses distinct reachable IDs, so converging paths are not expanded repeatedly | Existing SQLite timeout for lock contention | Work follows the reachable graph, not all artifacts; no traversal result stored |
| Receipt and detail verification | One validated manifest and up to one capture of member bytes | Stream and hash all members; a replay also hashes its submitted files once | No new verification deadline | Proportional to the requested artifact, not library size |
| Abandoned source reads | One in-flight read per stalled attempt | Do not accept late data; close the source handle when the OS read settles | The caller sees the source-read deadline without waiting for the OS read | Outstanding reads grow with concurrent attempts or retries against a source that never responds |
| Retained lock files | One empty file per attempted operation ID | The kernel releases the lock, but its file stays to preserve lock identity | None | Linear file count; a leftover empty file does not report `in-progress` |
| Incomplete file copies | Up to one bounded capture per failed staging attempt | Keep the partial directory; a new attempt gets another staging directory | Source-read deadline | Retained bytes can grow with repeated failures; the report lists incomplete stages and the core does not remove them |
| Leftover publish reservations | At most one directory per interrupted reservation | A successful orphan replay does not remove old reservation evidence | None | One entry per interrupted publication; recovery continues to report it separately from the artwork |

## Flow & State Gaps (FULL)

1. Normalize and validate `CaptureInput` and the ordered `FileSource` labels before inspecting any source bytes. `FileSource` gives the path only to the copy layer. Reject malformed labels, claims, input roles and member count before opening a file. Build the serialized capture metadata from the normalized values and exclude source paths.
2. Read the receipt before attempting a lock and recheck it after any asynchronous probe. A status query tries `FileLock.shared` on an existing file, releases the handle immediately, and does not hold a lock across the orphan scan. A capture tries `FileLock.exclusive`. If it fails, recheck the receipt and try a shared lock on the same range. Shared failure confirms an exclusive writer; recheck the receipt before returning `in-progress`. On shared success, unlock through a new `CoordinationLock.unlock` method and yield before retrying. Count up to eight exclusive attempts regardless of how many probes or competing writers intervened. On exhaustion, recheck the durable receipt and otherwise return retryable `SERVICE_UNAVAILABLE`; do not open sources. An event-gated shared-lock test holds the probe across the injected waits and confirms that releasing it permits a later retry.
3. If there is no receipt or writer, scan published directories for matching validated manifests. Ignore registered IDs, non-UUID directory names, links, missing manifests and invalid descriptors. File-not-found and path-not-found are absence. A format error or a structural store failure without an OS error, such as a non-regular file or a short read, is invalid content. Other filesystem errors fail closed: the operation ID of an unreadable manifest is unknown, so it can block any new operation, not just a known matching one. Two validated manifests naming the operation conflict, even if a member is unavailable. Recheck the receipt and writer after the scan before using its outcome, including an I/O error. Check the asset/project, slot and inputs for a new operation while holding the writer lock, before any source read or staging. The slot can belong to another asset; hidden artifacts remain valid inputs.
4. Pre-hash the explicit files in order using bounded asynchronous source reads. For staging, the content store consumes the same asynchronous source reader rather than opening a synchronous `File`. It checks the next chunk against the pre-hash count, per-member limit and remaining aggregate budget before writing it and verifies the final digest. On timeout, stop forwarding chunks, close the staging handle and abandon the pending read. Close the source handle when that read settles and discard its data. Tests inject one clock/wait fixture for the mutation time and event-gated read deadline. A replay uses the same hash pass but never stages; compare the fingerprint without writing or encoding a whole manifest.
5. Use `ContentStore` to stage, write the manifest, reserve and publish. Release a reservation after an ordinary pre-rename failure without deleting staging; if rename succeeded and the flush failed, retain the reservation and orphan as required by the content-store spec. After publish returns, compose registration through `MutationEngine`: repeat the catalog checks, insert artifact, members and its visibility revision, insert claims and inputs, perform optional placement, then insert the receipt as the last domain row. The receipt references any capture-created candidate; later independent placements do not change this link. No filesystem call runs inside this mutation. The internal `afterPublish` test checkpoint lets a child signal that publication returned and block before registration; the parent then terminates it and awaits exit.
   - In the rollback test, a temporary SQLite `BEFORE INSERT` trigger on `capture_receipts` raises an error at the `beforeReceipt` boundary after the other domain writes. This exercises the real transaction and requires no production fault hook or busy timeout.
   - On a matching orphan replay verify contents, then flush the artwork parent through the content store before starting registration. The earlier rename might have survived a process exit without a flush. If the flush fails, report the error and keep the orphan and its reservation unchanged. Do not copy, rename, or rewrite the preserved files.
6. Add migration `0003_capture.dart` after v2 and add its required tables to `_checkSchema` when `user_version` is at least 3. Use composite foreign keys for artifact ownership, receipt identity, and current revision pointers. Append visibility, claim and edge revisions using deferred audit FKs; guard history and immutable rows against update, delete and replacement. Guard the artifact row's immutable fields while permitting `hidden` and `revision` changes. Add a candidate index by artifact for summary counts. Remove the candidate query's schema fallback once every open library has `artifacts`.
7. Validate Unicode in all persisted metadata strings and normalize known claim JSON through the manifest's existing binary64 canonicalizer before registration or correction. Use the serialized JSON in the claim revision and the normalized value in the manifest; both use the same number rules. Distinguish known null from states that omit a value. The pre-staging and correction checks reject a value with more than 64 containers of nesting before handing it to SQLite. Canonical capture metadata, not the full descriptor including computed members and IDs, is the input to the metadata byte cap. The lineage repository checks self-edges and tests reachability on current effective revisions before adding each edge. A fresh capture only references existing vertices and cannot close a cycle. Prove the write guard by attempting a reverse edge between captured vertices in an internal mutation. Do not expose a new core operation that adds or corrects inputs.
   - The capture audit snapshot identifies the artifact, operation and fingerprint; the initial claim values are in the revision rows tied to that event. A correction's audit snapshot includes the canonicalized, re-decoded claim. Verify that the correction audit row for input `9007199254740993` contains `9007199254740992`, matching its revision.
8. For record detail and original reads, snapshot catalog facts before accessing files. Match registered identity, fingerprint and ordered members to the manifest. Add a store operation that verifies the entire artwork with a single validated manifest, retaining only the requested member's bytes for an original read. Expose a fingerprint-only operation from the existing manifest implementation and a published-directory scan that finds matching manifests for one operation. Derive artifact detail's capture candidate from the immutable receipt and summary counts from actual placements. Keep file I/O out of pages. Extend `reconcile` to accept a map from artifact ID to an operation ID and fingerprint. The store compares both against the decoded manifest before checking member sizes without hashing bytes. An active writer can advance after the report's catalog snapshot; the report is diagnostic, not a lock or authorization to mutate files.
9. After one successful MCP library open, let the existing `CoreReady` future resolve without awaiting the startup report. Run the filesystem walk in an isolate given the library path and captured catalog registration facts, not a second library open. Keep the stderr counts or failure diagnostic before the existing banner. The server owns the scan future and awaits it before closing on EOF. A gated test pauses the report and obtains a catalog response before releasing it.

| First applicable observation | Receipt lookup | Capture retry |
|---|---|---|
| Durable row | Verify cataloged content. Return `committed` or `unavailable`, regardless of the lock. | Hash submitted sources and compare the durable fingerprint. Return `CONFLICT` if different; otherwise verify and return the committed receipt or `CONTENT_UNAVAILABLE`. |
| Exclusive writer, no durable row | Return `in-progress` after a receipt recheck. | Return `in-progress` after a receipt recheck without reading sources. |
| Shared probe contention exhausts the exclusive attempts | No exclusive writer is reported from a shared probe. | Recheck the receipt, then return retryable `SERVICE_UNAVAILABLE` without opening a source if there is still no receipt. |
| No row or writer and two matching manifests | Return `CONFLICT`. | Return `CONFLICT` without staging. |
| No row or writer and one matching manifest | Verify the manifest and members; return `orphan` or `unavailable`. | Compare the fingerprint with the decoded manifest before verifying members. Return `CONFLICT` on a mismatch. Verify a match and flush the artwork parent before registering the preserved artifact ID. An unusable member returns `CONTENT_UNAVAILABLE`; a flush error leaves the orphan unregistered. |
| No row or writer and a plausible unregistered manifest cannot be read | Return retryable `SERVICE_UNAVAILABLE` if the scan cannot determine identity. | Return the same error without staging. |
| No row, writer or matching manifest after a complete scan | Return `absent`, regardless of leftover staging. | Start a new capture after preflight. |

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Exclusive per-operation lock | Yes | Duplicate writers may both publish before seeing a receipt; only one may consume sources. | A file publication and receipt primitive with a single atomic commit. |
| Digest comparison across two reads | Yes | A source can change between the read that defines the fingerprint and the write that preserves bytes. | A core-owned immutable source snapshot with equivalent overhead and guarantees. |
| Receipt and orphan re-verification | Yes | Retrying after a crash or file substitution must not register the wrong content. | None while preserved files remain externally accessible. |
| Deferred audit and pointer constraints with immutable revision rows | Yes | A single write records several revisions and later readers rely on that history. | None without replacing the audit and revision model. |
| Persistent orphan index or startup repair | No | The published manifest already identifies the operation after a crash; automatic repair would turn a read into an unaudited write. | Measurements showing orphan discovery materially delays real capture could justify a rebuildable index, not automatic repair. |
| Store-wide copy queue, heartbeat, or automatic retry | No | The operation lock and source deadline already cover the specified contention and failure cases. Automatic retries could read changed files. | Evidence of resource pressure from real concurrent captures. |
| Shared probe and exclusive retry | Yes | A status read must not impersonate a writer. | A Windows API that reports byte-range ownership without taking the lock. |
| Discard a read after its deadline | Yes | Waiting for the OS read before closing staging would turn a stalled read into an unbounded copy. | A cancellable asynchronous source API with the same buffering and file semantics. |
| Reconciliation isolate | Yes | Manifest validation and filesystem checks must not block tool handling. | An equally bounded asynchronous walk that keeps this CPU and native I/O work off the tool event loop. |
| Lineage reachability guard | Yes | The planned revision format must reject cycles at the write boundary, including the M3 automated cycle check. | If the lineage write boundary changes to make cycles structurally impossible even for future edits, the guard can go. |

## Risks / Trade-offs

- A process can die between publication and registration. The operation remains replayable under the preserved artifact ID rather than discarding bytes or inventing a receipt.
- File changes can occur between opens. Hash comparison proves the captured bytes; file-handle identity and timestamps arrive in `capture-sources` under S1.
- A receipt query can observe a commit while a caller is still unwinding filesystem and lock state. A rechecked receipt takes precedence over lock contention.
- Finding an orphan costs a directory walk for unregistered operations; it does not open every registered artifact's manifest or hash the library. Reconciliation is a separate explicit inspection.
- Windows durability and lock tests use ready/ack events, process exit and an injected deadline. A real timeout is only a generous hang guard.
- The AE18 composition tests retain the member, claims, input edges, slot and audit cases. Request, gap and clip-pin cases stay with their later changes. K1 covers two isolates and a separate child process. The crash test kills the child at `afterPublish`, then waits for child exit before inspecting and replaying its orphan.
- Create orphan fixtures with the real content store inside temporary libraries. Hold a no-sharing file handle on a plausible manifest to test the unreadable case.

## ADRs

- **In force, constraining this change:** ADR-003, ADR-004, ADR-010, ADR-011, ADR-012, ADR-017, ADR-018, ADR-023, ADR-024, ADR-025, ADR-026.
- **To record during apply:** ADR-029 records the approved capture preflight, receipt precedence, and independence of startup diagnostics from MCP tool readiness. Update DESIGN §§10, 13 and 18 and the affected ROADMAP capture, provenance, source-stability and reconciliation rows. Clarify that the internal lineage mutation test supplies the M3 cycle exit check.
