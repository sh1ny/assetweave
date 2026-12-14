# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Windows runner, Flutter workbench, core host, core capture and MCP transport extend one flow. |
| T2 State | Yes | In-memory destination drafts, progress phases and an unconfirmed operation ID. No new durable state. |
| T3 Concurrency | Yes | Native reads, capture control, catalog polling, agent writes and reconciliation can overlap. |
| T4 Boundaries | Yes | Source handles, isolate messages and five new stdio operations. |
| T5 Volume | Yes | Project, asset and artifact pages and the startup scan grow with the library. |
| T6 Risk | Yes | Source replacement can carry the wrong bytes into the library; replay after a lost reply can duplicate an artwork. |

TIER: FULL

## Context

- The capture coordinator already checks references, pre-hashes every source, then stages and compares the copy before publishing (`packages/assetweave_core/lib/src/capture/capture_service.dart:218–259`). Its default source reads use a type probe followed by a separate `openRead`, with no native handle facts (`packages/assetweave_core/lib/src/capture/capture_service.dart:426–432`). The hash loop already abandons delivery after the per-read deadline (`packages/assetweave_core/lib/src/content/member_transfer.dart:23–50`). The content store reads Win32 file attributes and lengths through the same handle it reads (`packages/assetweave_core/lib/src/content/windows_content_fs.dart:75–117`).
- Capture retains a committed receipt and verifies it on status and replay; competing writers can return an in-progress receipt before a read (`packages/assetweave_core/lib/src/capture/capture_service.dart:108–138,262–294`). The core exposes capture, status, detail, pages and reconciliation (`packages/assetweave_core/lib/src/asset_weave.dart:149–165,205–206`). Artifact detail verifies stored content (`packages/assetweave_core/lib/src/capture/artifact_catalog.dart:267–282`), whereas the summary type always declares `not-checked` (`packages/assetweave_core/lib/src/capture/artifact_catalog.dart:123–136`).
- The stdio registration consumes the shared operation catalogue, but its handler currently receives synchronous results (`apps/assetweave_mcp/lib/src/transport.dart:62–73,88–101`). The core has typed capture input and reusable claim and input decoders for preserved metadata (`packages/assetweave_core/lib/src/capture/capture_input.dart:35–59,272–305,425–456`). The transport stays responsible for JSON-RPC envelopes, not capture validity.
- The workbench uses the existing pane layout and switches its content between project details and create project (`apps/assetweave_app/lib/src/workbench.dart:357–405`). Its session owns selection and poll refresh (`apps/assetweave_app/lib/src/catalog_session.dart:156–229,306–313`). The host routes typed requests serially and reports loss separately (`apps/assetweave_app/lib/src/core_host.dart:169–192,235–275`).
- The Windows runner owns the Flutter child HWND (`apps/assetweave_app/windows/runner/flutter_window.cpp:21–28`). Startup reconciliation snapshots registered facts and runs the disk walk in an isolate (`packages/assetweave_core/lib/src/capture/artifact_catalog.dart:252–265,467–470`). The approved capture design note governs copy, interaction and states where the mockup uses simulated data. See [proposal.md](proposal.md) for scope.
- Stdio EOF currently yields one event-loop turn after startup, on the assumption that tool calls are synchronous (`apps/assetweave_mcp/lib/src/transport.dart:177–181`). The console closes SQLite after serving and startup diagnostics finish (`apps/assetweave_mcp/lib/src/server.dart:46–63`). The window listener intercepts native close, drains the session, hides the window and releases desktop ownership (`apps/assetweave_app/lib/src/windows_window.dart:62–81`).

## Decisions

### D1. Read and check each source through one native handle per pass

- Choice: Keep typed capture as the only orchestrator. On Windows, use a per-operation reader isolate and a bounded request/reply protocol. Check volume serial, file identity, size and last-write time before and after each pass on the opened handle. Compare the copy's opening facts with the pre-hash facts. Read through the no-follow handle, including for hydrated cloud files. The size and digest checks remain in the core.
- Rejected: Probe a path independently of `File.openRead` or transfer a whole source per isolate call. The former can inspect a different object from the one read; the latter allocates the member before the consumer can reject it.
- Reversal cost: medium.
- Important: yes, CAP-27 and SEC-5 bind the integrity guarantee across both entry points.
- Chosen by: user. The private IO protocol implements that guarantee.

### D2. Use the existing host and a capture-only control channel

- Choice: The core supplies optional progress snapshots and a stop signal. The host tracks one app capture independently of its ordinary queue. A pre-hash stop produces a typed `CaptureStopped` result after the operation lock closes; the app retains the draft and reports Stopped. At the copy boundary capture becomes non-cancellable. The existing native close handler stops before that boundary or shows Finishing capture and waits for the current result. It starts no later batch member.
- Rejected: Perform capture on the UI isolate or queue stop behind the capture future. The former would let native work block the UI; the latter could not interrupt a waiting read.
- Reversal cost: low.
- Important: yes, closing the window and stopping a capture are visible behaviors.
- Chosen by: user (item 339). The capture-only channel implements those choices.

### D3. Keep the Windows picker and Explorer drag in the runner

- Choice: Use an app-local Windows channel for the native multi-file dialog and OLE drop target. The runner decides the clipboard effect synchronously using the current Flutter hit regions. Flutter owns destination selection, focus, form state and copy; the runner sends only coordinates or ordered paths.
- Rejected: Accept every HDROP and discard rejected drops later, or put draft logic in C++. The first shows the wrong Explorer cursor; the second splits draft ownership.
- Reversal cost: low.
- Important: no, private adapter for the approved native interaction with no new dependency or public contract.
- Chosen by: agent.

### D4. Reuse shared validation and result handling in both adapters

- Choice: Extend the shared tool catalogue to return synchronous or asynchronous results with annotation and suffix flags. Build strict capture schemas and decode into the same validated core types; reuse nested decoders with indexed issue paths such as `claims.1.source.kind` and `inputs.0.role`. Source errors carry reason and ordinal. Staging-side write failures carry neither.
- Rejected: Duplicate capture rules in the MCP parser or match UI behaviors against English exception messages. The first can drift; the second cannot classify paths and stages reliably.
- Reversal cost: low.
- Important: yes, exposes the approved tool and error contracts while preserving the existing envelope.
- Chosen by: user. The shared catalogue remains the implementation.

### D5. Drain accepted tool calls on EOF

- Choice: Register each handler's future on request delivery. At EOF, stop accepting frames and let handlers for already delivered frames begin. Await their work, serialize their responses, drain stdout and only then return to server shutdown and library close. After the library closes and stdout and stderr flush, close the reader-supervision ports and call `exit(exitCode)`. A blocked, fenced native reader cannot keep the console alive; the kernel closes its remaining handles. Keep the existing behavior for an unfinished frame and for refused libraries.
- Rejected: Drop the input stream after the open promise and one event turn. That can discard an accepted asynchronous reply and close SQLite before registration.
- Reversal cost: medium.
- Important: yes, preserves the stdio EOF contract when adding asynchronous operations.
- Chosen by: user (item 339).

### D6. Close capture resources independently of the desktop core host

- Choice: The app's host supervisor starts a small sibling lock owner. Desktop capture acquires the existing coordination lock through that owner; the core still decides when to acquire, probe and release it. The owner tracks locks by requesting host. Normal completion acknowledges release. On confirmed host exit, the supervisor instructs the owner to close that host's leases and waits for acknowledgment before allowing reconnection. There is no reading or publication in the lock owner. The reader isolate does not own the operation lock.
- Rejected: Rely on host-isolate exit or garbage collection to close a raw `RandomAccessFile`. A Windows probe returned `ERROR_LOCK_VIOLATION` both while the original isolate held a lock and immediately after its confirmed exit. The app process was still alive.
- Reversal cost: medium.
- Important: yes, prevents an exited host from causing a false in-progress receipt on an unchanged retry.
- Chosen by: user for same-ID retry after host loss (item 339); the lease owner is private IPC.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Capture surfaces | Approved tree, form, Explorer and five MCP tools | Project-wide chooser or additional editing UI | Medium | Yes | User |
| S2 | Capture and recovery state | Session drafts, commit arrivals, counts-only check | Discard drafts or persist recovery state | Low | Yes | User |
| S3 | Failure and retry | Ordinal/reason, keep failed suffix, reuse unconfirmed ID | Restart batch or call lost reply a failure | Medium | Yes | User |
| S4 | Source availability and console capacity | Hydrated sources through checked handles; two console readers | Reject all reparse tags or allow unbounded workers | Medium | Yes | User |
| D1 | Source facts | Native facts on the reading handle and digest | Path-only probe or whole-member buffering | Medium | Yes | User |
| D2 | Capture control and window close | Stop before copy; let active copy finish | Block the UI or the command queue | Low | Yes | User |
| D3 | Windows input | Native dialog and OLE effect from Flutter regions | Accept refused drops or give runner draft state | Low | No | Agent |
| D4 | Tool and error contracts | Shared validation, typed reasons and async envelope | Duplicate validation or match error copy | Low | Yes | User |
| D5 | Stdio EOF | Drain accepted asynchronous calls before closing | Close after startup and one event turn | Medium | Yes | User |
| D6 | Capture leases | Separate lock owner with confirmed cleanup | Rely on isolate death to release the file lock | Medium | Yes | User |

## Assumptions

- **A1:** With `OleInitialize` on the runner thread, the embedded Flutter view can register an OLE drop target and send drag coordinates in Flutter logical pixels at the current DPI. The existing runner uses `CoInitializeEx` (`apps/assetweave_app/windows/runner/main.cpp:16–18`). Depends on D3; compile and exercise Explorer entry and refusal on Windows using a temporary library.
- **A2:** A fully hydrated Windows Cloud Files placeholder supplies local data through a checked no-follow handle without asking its provider to fetch data. The current reader does not test this handle mode. Depends on D1; verify with a temporary sync root registered through `CfRegisterSyncRoot` on Windows. Cover fully hydrated, partial and dehydrated files. Unregister the root and delete its temporary files after readers and handles close. Do not use the owner's sync roots.

## Carried constraints

- **C1:** Handle identity, size and mtime supplement copy byte-count and digest checks; source facts are not persisted. Kind: invariant. Destination: spec: specs/artwork-capture/spec.md → Requirement: Verify Windows source handles across reads.
- **C2:** A stopped pre-hash cannot begin staging; post-copy cancellation is forbidden. Kind: invariant. Destination: spec: specs/artwork-capture/spec.md → Requirement: Stop desktop capture before copying.
- **C3:** An unchanged retry retains its operation ID and never repeats the committed prefix of a batch. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Capture multiple files as separate artwork.
- **C4:** The app displays counts, not entries, and does not repair or identify anything in the recovery notice. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Show the read-only library check at startup.
- **C5:** The MCP link belongs to verified committed artwork and uses its capture-created placement, not a later independent placement. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Capture and look up an operation over MCP.
- **C6:** Drafts and retry IDs do not survive app restart. Do not write a pending-operation record for the desktop. Kind: deliberate gap. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Pick or drop files into a capture draft.
- **C7:** EOF ends frame input, not accepted tool work. The server closes SQLite only after replies are flushed. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Finish requests before closing stdio.
- **C8:** Still-closing source readers keep their permit; read tools do not use permits. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Bound active and abandoned MCP source reads.
- **C9:** Host exit ends its lock ownership before desktop reconnect. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Present capture progress and preserve safe retry.
- **C10:** Closing during copy waits for its result and starts no further batch member. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Close the window without leaving an unobserved write.

## Diagrams (FULL)

### T1. Capture interfaces

```mermaid
flowchart LR
  Explorer --> Runner[Windows runner]
  Runner --> App[Workbench]
  App --> Host[Core host isolate]
  MCP[Stdio MCP] --> Capture[Shared capture coordinator]
  Host --> Capture
  Capture --> Reader[Windows source reader isolate]
  Host --> Leases[Desktop lock owner]
  Capture --> Store[Content store]
  Capture --> Catalog[SQLite]
```

### T2. Draft and operation state

```mermaid
stateDiagram-v2
  [*] --> Editing
  Editing --> Checking: Capture
  Checking --> Reading: first pre-hash
  Checking --> Editing: refusal or Stop
  Reading --> Editing: Stop or failed source
  Reading --> Copying: all hashes accepted
  Reading --> Saving: matching replay
  Copying --> Saving: staged members verified
  Copying --> Editing: error
  Saving --> Editing: committed or known refusal
  Saving --> Unconfirmed: host stops before reply
  Copying --> Unconfirmed: host stops before reply
  Checking --> Unconfirmed: host stops before reply
  Reading --> Unconfirmed: host stops before reply
  Unconfirmed --> Checking: unchanged retry uses same ID
  Unconfirmed --> Editing: user edits input
```

### T3. Pending native read and Stop

```mermaid
sequenceDiagram
  participant UI as Workbench
  participant C as Capture coordinator
  participant L as Capture lock owner
  participant W as Source reader isolate
  UI->>C: Submit with operation ID and stop signal
  C->>W: Request next source chunk
  UI->>C: Stop before copy
  C->>L: Release the operation lease
  L-->>C: Closed
  C-->>UI: Stopped, draft retained
  W-->>C: Read settles (late result ignored)
  W->>W: Close handle
```

### T4. Path ownership

```mermaid
flowchart LR
  Files[Explicit local paths] --> Draft[In-memory app draft or MCP request]
  Draft --> Reader[Core source reader]
  Reader --> Digest[Paths removed; labels, order, counts, hashes]
  Digest --> Manifest[Manifest and registration]
  Reader --> Failure[Reason and member ordinal only]
  Failure --> Results[App or MCP error]
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Selected project, asset and slot | Workbench's catalog session | Window | A destination change replaces its query scope | The catalog supplies records; selection stays local |
| Loaded catalog pages and arrivals | Workbench's catalog session | Active view and picker | Discard stale generations; refresh loaded pages on the existing watcher | SQLite and each page's watermark |
| Destination draft and retry IDs | App capture session | App process, until explicit cancellation or cleared fields | Edits discard the prior operation ID, not files or unrelated drafts | Draft keyed by start row (asset or slot); the form's Slot field is editable |
| Running batch | App capture session | One submission | Advance only for a committed receipt; remove its file from the remaining queue | Each core receipt is authoritative for its operation |
| Drag regions and hover | Flutter publishes current hit geometry; runner owns OLE hover | Active window and drag | First matching clipped region determines the effect; clear after drop, leave or disposal | Flutter layout and current capture state |
| Open source and facts | Source reader isolate | One source pass per active operation | Close on EOF, failure or abandonment cleanup. Supervise requester exit independently of delivery; the reader closes after outstanding I/O settles. | Kernel handle, not a path probe |
| Capture locks | Direct core owner in MCP; supervised owner in the desktop | Until the active attempt or probe finishes | Desktop supervisor closes the exited host's leases before reconnect; never break another process's lock | Kernel byte lock |
| Bytes, manifest and receipt | Existing core owners | As specified in `artwork-capture` | Existing replay and recovery rules | Content store and SQLite |
| Accepted stdio tool futures | MCP request dispatcher | From handler entry to result serialization | Drain before ending input; the server flushes and then closes the library | Results of the shared operation catalogue |
| Startup report | Desktop catalog session | One scan per window startup | Dismiss locally; status reopens, next launch scans again | Three counts from core reconciliation, not entry names |

## Failure & Visibility (FULL)

| Component | Interruption | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Native picker or drop | Picker cancels, or drop is refused | Do not change the draft; skip non-file drops with name-only notice | Yes | Workbench |
| Source open or read | Unreadable file, facts changed, source too large or read deadline | Existing staging evidence remains if copy began; clear no draft inputs | Unchanged retry reuses ID | Workbench marks file, MCP returns ordinal/reason |
| Staging write | The source is readable but the library cannot preserve it | Retain any stage; show a storage failure, not a file mark | Unchanged retry reuses ID | Workbench or MCP |
| Pending read during Stop | The OS has not returned the chunk | Abandon delivery immediately; reader closes after I/O settles | Yes, no staging for that attempt | Workbench |
| Partial batch | Later operation fails or reports in-progress | Stop; show committed count, keep failed and remaining files | Only the outstanding unchanged operation reuses its ID | Workbench |
| Host exit | Reply lost even though core may have published or registered | Retain form and report unknown outcome; supervisor releases that host's locks and abandons its readers. Reconnect using the existing library retry, then allow same-ID retry. | Yes if unchanged; no automatic resubmit | Workbench |
| Capture replay | Conflict, ambiguous orphan or unavailable content | Preserve old contents and offer Capture as new as designed | New ID only when user chooses it | Workbench or MCP |
| Window close | An active capture has not returned | Before Copy, request Stop. During Copy or Save, show Finishing capture, keep the UI responsive and close after the reply. Do not start another batch member. | Reopening an archived result needs no retry | Workbench |
| Stdio EOF | A complete request is still in flight | Drain accepted tool futures and stdout before library close; only the last incomplete frame is discarded | Existing operation ID remains authoritative | Agent receives its tool result |
| Stdio EOF with a still-closing reader | A fenced native read may never settle | Flush replies and diagnostics, close the library and terminate the console process after shutdown | Not applicable | Agent receives its tool result and observes normal process exit |
| Stale read or navigation | A page completes after scope changes | Ignore result; leave selection, scroll and draft alone | Reads only | Workbench |
| Startup scan | Scan fails after library opened | Show neutral failure notice; do not retry during startup | Next launch scans again | Workbench |

## Resource Bounds (FULL)

| Work | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Capture file bytes, metadata and source list | `artwork-capture` limits | Reject before accepting the next over-budget chunk | Existing source-read deadline | No larger per-operation memory use |
| Native read transfer | One pull and at most one 64 KiB chunk in flight per active capture | Reader waits for next pull; uses one reusable native buffer | Core fences late data after Stop or deadline | Cost scales with independent operations, not member size; each stalled worker closes on OS completion |
| MCP source reader permits | Two per console, including readers whose OS call is still closing | On first source access, refuse a capture that needs a third reader with retryable `SERVICE_UNAVAILABLE`. No queue; no permit needed for a duplicate that does not read. | Existing read deadline stops delivery; slot returns only after reader closure | Same bound under retries, regardless of library size |
| Accepted MCP requests at EOF | Already delivered requests only; new frames stop | Wait for registered handlers, serialize responses and drain stdout. Cannot close storage while one can still register an artifact. | Existing deadlines on the call's operations | Slow capture cannot grow its reader queue |
| Desktop writes and progress | One submit or batch; progress snapshots coalesced before repaint | Refuse extra submits and drops during capture; report latest progress at the next frame and emit each phase transition | Display and wait timing in `desktop-workbench` | No growth with bytes except proportional read and copy work |
| Catalog and made-from lists | One query generation per visible scope, page size at most 50, loaded depth follows explicit Load more | Deduplicate page entries by ID and keep continuations | Existing SQLite timeout | Refresh cost follows visible loaded depth; no library-wide UI scan |
| Drafts | At most one per destination visited in the process; files and text live only in the draft | Validate operation limits on submit, allow invalid files to be corrected in place | None | Retained paths and text grow only with user drafts; no source bytes or retained thumbnails |
| Producer suggestions | A bounded page of recent captures from the destination asset; deduplicated nonblank string values | Show free text when no suggestions match | Existing SQLite timeout | Index by asset and capture order, then inspect current producer values for that page only |
| Startup scan | One in-flight walk per startup, no member hashes | Preserve every finding in core; desktop gets three integers | No extra deadline | Existing scan work grows with registered records and entries; catalog requests do not wait |
| Native drag events | Hover sends only when target changes; ordered file list sent once per accepted drop | Ignore unsupported clipboard types and stale targets | None | Work follows selected files and rendered regions, not library size |

## Flow & State Gaps (FULL)

1. On a drop or picker result, use its original destination and verify it is still usable. The runner checks `CF_HDROP`; the picker selects multiple real files without resolving shortcuts. Flutter ignores folders and shortcuts without opening them, may stat size for form validation, and keeps labels separate from explicit paths. Cancel the picker without creating a draft. Content drops and Add files append. A row reopens its own draft or seeds a new one. The Slot field starts preset and lists only its asset's slots; editing it changes placement, not the draft key.
2. Before capture, apply form checks and place issue focus in file order before detail fields. Match core trimming, byte limits and distinct source labels; file kind detection uses the approved extension rules and does not decode content. Keep controls keyboard-accessible with Ctrl+O, Ctrl+Enter, Esc, the context menu and file row shortcuts. Use the shell focus ring and pane traversal. No thumbnail decode runs in this change. Show the current draft and its role fields in the inspector and made-from picker; use paged project, asset and artifact records, not another catalog.
3. Use phase, ordinal and byte counts to report progress and waits without paths. On Windows, open a disk file with `FILE_FLAG_OPEN_REPARSE_POINT` and sharing that permits editors to read, write or replace it. Use `GetFileInformationByHandleEx(FileIdInfo)` for full file identity, including ReFS. Read size, last-write time, attributes and the reparse tag on the same handle. At the start and EOF of each pass, require a regular disk file. A reparse entry must have a tag in the `IO_REPARSE_TAG_CLOUD*` family, no `FILE_ATTRIBUTE_OFFLINE`, `FILE_ATTRIBUTE_RECALL_ON_OPEN` or `FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS` flags, and readable local data. Do not reopen it in a mode that follows the reparse point or recalls data. Compare the facts at EOF and compare the copy opening with the pre-hash opening before reading copy bytes. Classify pre-hash capture-limit crossings as `too-large`; exceeding the pre-hash count on copy and other count, digest or facts drift are `changed`. Apply `stalled` to a deadline and `unreadable` to other source refusals, including a cloud file that is no longer available. Assign the member index at the source failure. Stage open, write or flush is a path-free storage failure with no reason or ordinal.
4. Check Stop before each pre-hash read or read wait and at the transition out of pre-hash. On Stop or deadline, fence the consumer against late messages and request cleanup after the I/O settles. The reader listens for confirmed requester exit as well as a normal close request. Close the operation lease before reporting Stopped; do not make Stop wait on a pending native read. Core decides the winner at the copy boundary. Seal a matching replay before verifying or registering preserved content. An unknown outcome is distinct from failure: “The capture may have finished. Try again after the library reopens.” An unreadable source also tells the user to make a cloud file available locally.
5. Before starting a separate batch, validate the names derived for every file. After partial success, retain the committed count and failed suffix. Report the count as “Captured N of M artworks.” Show the failure or unknown outcome for the current file below it. An unchanged retry resumes the failed file with the same ID and gives each later file a fresh ID. Once the whole submission succeeds, clear the completed files and per-capture text, keep the approved fields, and focus Choose files. Edits and Capture as new reset the pending ID. A library reopen checks that it is the same library before allowing a retained draft to be sent.
6. Use the existing watcher for external changes. Refresh loaded destination and artwork windows without moving the selected ID. For arrivals, compare each displayed artifact's original registration watermark with the previous observed window, check for the agent actor and track already announced IDs across refresh results. Do not announce a local commit again, or count unhidden or re-paged older artifacts as new. Preserve the visible scroll anchor by ID on insertion and keep the existing view on refresh failure. The artwork list uses the slot of the capture-created placement without verifying artwork bytes. On local success, refresh even if the watcher has not ticked. Timers never own the capture or mutate catalog state.
7. On the first successful desktop host open, start reconciliation independently of catalog reads. Reduce it to counts before sending it to the UI; do not rescan on reconnect. A failed scan is not a failed open. Keep MCP startup diagnostics and readiness unchanged. The explicit `capture_recovery` tool returns names and operation IDs, not absolute paths. For `capture_files` and `capture_operation`, encode status and identity separately from artifact detail and link; the nested receipt does not duplicate the artifact. The tools do not infer IDs, certify unavailable bytes, or open deep links.
8. Use temporary libraries, injected timing, and event barriers. Test the EOF drain with a complete request held in capture while stdin closes. Also close stdin once a capture reports stalled but its reader is still held in a native call that has not settled. At a real host exit before publish, check the operation lock from another connection and retry with the same ID. Run the native identity test with equal bytes and timestamps on distinct files. Use A2 for cloud files and a real no-follow refusal for a link. Exercise native interaction in the installed workbench rather than the HTML's simulated actions.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Same-handle facts, pre-hash and stage digest | Yes | Without facts, a same-byte replacement or last-write change can pass; a timestamp check alone can miss changed bytes | A supported OS snapshot with equivalent guarantees |
| Bounded native reader and late-result fence | Yes | Blocking `ReadFile` cannot share the core's timer and command queue. Overlapped I/O with `CancelIoEx` still needs safe completion before releasing native buffers and is not required for bounded delivery. | Evidence that pending OS reads routinely exhaust the reader slots |
| One write at a time and operation ID per submitted artwork | Yes | A lost result or partial batch otherwise duplicates stored artwork | None while operations are individually committed |
| Desktop lease owner | Yes | Probe proved isolate death does not synchronously release a `RandomAccessFile` lock | An OS-backed Dart lock that guarantees close on individual isolate exit |
| Progress and stop control channel | Yes | A Stop queued behind a blocked source cannot prevent staging | A host IPC primitive with equivalent cancellation and backpressure |
| Stdio drain of accepted tool futures | Yes | The existing EOF drain assumes synchronous calls; publishing may outlive that turn | An SDK transport that independently drains handlers and replies on EOF |
| Native drop hit testing | Yes | Flutter cannot select the synchronous OLE effect after native callback returns | A supported native plugin exposing synchronous effect policy and the same targets |
| Existing watch plus page generations | Yes | Out-of-order results can overwrite a changed destination or announce old artwork | Observable catalog stream with snapshot and incremental changes |
| Recent values query, no producer registry | Yes | The approved field is free text and only needs suggestions from existing facts | An owner-approved persistent producer vocabulary |
| Durable draft, automatic replay or recovery view | No | Approved app retry is in memory; retained evidence already has an explicit MCP report | An approved recovery change after real use |

## Risks / Trade-offs

- Windows file identity and last-write facts can only establish what the filesystem exposes. Digest equality still governs the two byte streams. Handle checks do not claim to stop malicious same-user replacement of library contents (ADR-010).
- A blocked OS read can outlive an attempt. Do not reuse its port or handle for later files; it releases when the outstanding call settles. A successful Stop does not wait on a stalled disk.
- A batch can legitimately commit a prefix. Keep the failed suffix and tell the user which count was saved instead of describing the batch as atomic.
- A desktop notice can observe an in-flight stage or orphan. It reports what the check saw, without mutation or a conclusion about a live operation.

## ADRs

- **In force, constraining this change:** ADR-004, ADR-005, ADR-007, ADR-010, ADR-017, ADR-018, ADR-020, ADR-023, ADR-024, ADR-025, ADR-026, ADR-029.
- **To record during apply:** No new or superseding ADR. Update `DESIGN.md` §§5, 6, 13 and 18 and `ROADMAP.md` CAP-16 to describe the approved source, desktop and MCP behavior. Preserve the existing release and migration contracts.
