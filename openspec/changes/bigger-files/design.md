# Full-size originals on Windows

## Triage

| Trigger | Applies | Evidence |
|---|---|---|
| T1 Components | Yes | Desktop and console call the same media reader. See D3. |
| T2 State | Yes | Catalog version and member constraint, D1. |
| T3 Concurrency | Yes | Simultaneous captures, queued decodes and late results, D2 and D4. |
| T4 Boundaries | Yes | Migration and original replies, D1 and D3. |
| T5 Volume | Yes | Permanent files and hostile expansion, D2 and D4. |
| T6 Risk | Yes | Disk full between publication and registration, D2. |

TIER: FULL

## Context

See the proposal for scope. Paths below use `core/` for `packages/assetweave_core/lib/src/`, `app/` for `apps/assetweave_app/lib/src/` and `console/` for `apps/assetweave_mcp/lib/src/`.

A read-only count on 2027-01-01 opened one file at a time. It read file lengths, GLB JSON and the image headers at the referenced buffer offsets. It followed the viewer's WebP preference and counted texture entries, not material slots (`core/media/glb_display_resources.dart:57-74`). No pixels, geometry or private paths enter the plan.

| Limit | Main | Proposed | Largest observed | Refused now / proposed |
|---|---:|---:|---:|---:|
| GLB member | 32 MiB | 128 MiB | 104,953,696 B | 35 / 0 of 220 |
| PNG member | 32 MiB | 128 MiB | 35,159,777 B | 1 / 0 of 22 |
| One capture | 128 MiB | same | One file each | 0 / 0 of 242 by total |
| GLB textures | 64 Mi pixels | 160 Mi pixels | 151.25 Mi | 31 / 0 of 220 |
| Texture side | 4096 | same | 4096 | 0 / 0 |
| Encoded pictures counting repeated texture entries | File cap only | 128 MiB | 101,900,047 B | 0 / 0 by this separate check |
| PNG | 4 Mi pixels | 20 Mi pixels | 16,809,984 | 22 / 0 |
| Artwork | 16 Mi pixels | 20 Mi pixels | 16,809,984 | 20 / 0 single PNGs |
| MCP inline or modified-game byte preview | 32 MiB | same | 104,953,696 B | 36 / 36 by size |

All 31 over the texture limit also exceed the file limit. Eighteen need 96 Mi pixels. Twenty PNGs measure 5472 × 3072 and two measure 3840 × 2176. All 22 total 597,773,949 bytes. Use separate captures, not one sequence. The models total 3,320,434,036 bytes. These counts establish fit only for the measured limits. They do not prove a successful import. No GIFs in the picture sample.

## Decisions

On 2027-01-01 the owner approved the plan, the build by a fresh worker and the Opus drawing with answers A, A and A. The one-second pause limit remains binding. Stop the build for the owner above it.

### D1: One cap and a transactional upgrade

- **Choice:** Derive `memberLimit` from the unchanged `captureByteLimit` in `core/content/content_manifest.dart:9-11`. Use these values in validation, manifest reads, export hashing, inspection, generated smoke data and formatted messages. Keep 128 members and 256 KiB metadata. One 128 MiB member leaves no room for another byte. Separate saves each start with a fresh budget (`app/capture_draft.dart:207-225`, `app/capture_workbench.dart:641-663,675-706`).
- **Rejected:** Raising the aggregate to 256 MiB doubles verification work without helping any single file. Rewriting version 3 strands existing users.
- **Reversal cost:** high after first large save. Require the populated upgrade and release checks before adoption.
- **Important:** yes, durable schema and compatibility
- **Chosen by:** user

Append `0008` to `core/library.dart:217-225`. Keep migrations 1–7 unchanged. In the existing exclusive transaction (`core/store/migration.dart:17-33`), create a STRICT replacement for `content_members`, copy all six columns explicitly, drop the old table and rename the new one. Preserve both keys, the outgoing artifact reference and every other check. Restore all three immutable triggers after copying (`core/store/migrations/0003_capture.dart:34-43,121-128`). Keep foreign keys enabled. A failed row aborts the copy and rolls back the whole upgrade. The populated upgrade test compares every row before and after and expects no rows from `PRAGMA foreign_key_check`. No file moves, receipt rewrites, audit mutations or backfill. Pin the SQL literal 134217728 in this immutable migration. Test inserts against the live core cap rather than interpolating a moving constant into historical SQL.

Keep the migration lock and read-only compatibility probe (`openspec/specs/library-storage/spec.md:189-214`, `core/library.dart:745-751,781-813`). Close all older processes before upgrade. An old process holding the library delays or blocks migration. After upgrade the older core refuses with "This library was created by a newer AssetWeave." Update both programs and restart agents. Back up the closed folder before first use. Roll back by restoring that separate backup with both programs closed, never by lowering the version. A backup lacks later captures, so retain the upgraded folder.

### D2: Check the drive, then copy in chunks

- **Choice:** Use Windows `GetDiskFreeSpaceExW` through the pinned `win32` binding on the checked library directory. Use bytes available to this caller, not volume capacity. Reuse the app's draft and existing core operation lock.
- **Rejected:** A sum of registered members misses orphans, staging and SQLite. A counter table drifts. A disk reservation would require coordinating every write. Refusing unknown space would prevent all saves on a drive that never reports free space.
- **Reversal cost:** low
- **Important:** yes, visible refusal and storage reporting
- **Chosen by:** user

Count logical file lengths, not allocated clusters. Include hidden art, manifests, staging, orphans, catalog, WAL, sidecars and other regular files under the library. Do not follow links or read file contents. Walk one directory at a time off the UI and catalog threads without collecting all paths. Discard incomplete totals. Count on library open and after each app or agent capture. No manual recount. Show the previous size during a recount, adding "Counting again…" only after 400 ms. Only a failed recount shows the last good time or earlier date. Without a good count show "Library size unknown". Hide the readout while opening or unavailable. Free space is independent of this count.

Read free space on form open, file changes, focus return, Check again, Capture and Try again. Follow the drawing's arithmetic. Sum only remaining file lengths for either action, without a margin. Show "Needs at least" for missing lengths. If the known sum exceeds available bytes, disable both new capture actions. Keep Check again and any Try again available. If Windows cannot report free space, show the neutral notice and allow the save. An unknown value alone never stops an app or agent capture.

In `core/capture/capture_service.dart:345-366` compute the exact total after hashing even without a progress observer. After the orphan branch, probe before announcing Copy or creating the stage. Only a known shortage blocks a new copy. Return path-free `INCOMPLETE_CAPTURE` with "Not enough space on the library drive." and no ordinal or source reason. Use no margin here either. Manifests, SQLite, allocation rounding or another writer can still fill the drive.

Preserve Windows disk-full and quota errors before generic mapping (`core/content/content_store.dart:112-120,541-552`). Translate SQLite FULL from capture registration before `protectStorage` wraps it (`core/mutation/mutation.dart:82-138`, `core/store/transaction.dart:10-18`). Return `INCOMPLETE_CAPTURE` without an ordinal or reason and "The library drive filled up. Check the capture before trying again." Keep this path-free message for agents. In `app/capture_workbench.dart:818-862` distinguish shortage and full-drive outcomes from busy or generic failures. Use the drawing's matching notice, not the raw core message. Never infer disk full from a generic I/O error.

Only on a full-drive or quota failure before rename, discard the stage created by this invocation while it still owns the operation lock. Use the existing exclusive directory creation, store-bound `ContentStage` and reservation's `wasMoved` (`core/content/content_store.dart:36-55,67-77,149-174,429-432`). Start ownership only after exclusive creation succeeds. Cover a failed marker write inside `stage` before it returns. Cover member, manifest, reservation and pre-move failures in the existing capture path (`core/capture/capture_service.dart:364-410`). Release only this attempt's unmoved reservation as today. A release failure must not mask disk full. Once rename succeeds, never remove anything from the published directory, even if parent flush or registration fails.

After write handles close, check the plain staging root and stage again. Use the current attempt's exclusively created names only, at most 128 members plus manifest and marker. Reject unexpected entries, links, nonregular files or uncertain ownership before deletion. Use the store's no-follow checks, not a completeness check on a partial member (`core/content/content_store.dart:475-500`). Delete the known files with `deleteContentFile`, marker last if present, then the empty directory with `removeContentDirectory` (`core/content/windows_content_fs.dart:23-34,155-180`). Never recursively delete, search by operation ID or clean up at startup. If removal fails, stop removing, preserve the original error and leave the remainder for read-only reconciliation. Recheck available bytes after the attempt instead of assuming any room was freed. Other failures retain incomplete staging.

Try again keeps the operation ID and checks space first. As the drawing requires, no new copy starts while the remaining selection is short. Still allow the existing receipt and orphan path: check operation status first when short and resubmit only for committed or orphan results, preserving fingerprint and integrity checks. An absent operation stays blocked with fresh numbers and check time. If the orphan is registered or the receipt returned, remove that success from the draft and recheck the remainder before another copy. If registration fills the database, show the full-drive notice and preserve the orphan again. After failed staging, enough or unknown space allows a new stage with a fresh artifact ID. Never reuse an earlier stage, even for the same operation ID.

Keep the two passes, handle identity, 64 KiB reads, SHA-256 and per-read stall timer (`core/capture/windows_capture_reader.dart:107,242-246`, `core/content/member_transfer.dart:20-22,33-56`, `DESIGN.md:1701-1717`). The 120 seconds apply to a stalled read, not the whole operation. Keep the two-reader MCP limit through handle close (`openspec/specs/mcp-stdio/spec.md:243-254`). Do not extend these timers for more chunks.

### D3: Stream transfers and separate display from delivery

- **Choice:** Keep game exports streamed. Move Save original as copying off the window. Keep separate constants for inline originals and edited-game previews, independent of the member cap.
- **Rejected:** A 104,953,696-byte original expands to 139,938,264 base64 characters. A larger reply harms clients. Chunk APIs need client assembly and a stable snapshot. Returning a library path exposes private storage. Increasing modified preview limits expands an unrelated Flutter codec path.
- **Reversal cost:** medium
- **Important:** yes, agent contract and overwrite behaviour
- **Chosen by:** user

`core/content/content_store.dart:227-255,505-526` hashes while reading. Only `keepBytes` allocates the member. `core/export/export_disk.dart:255-260` feeds the temporary writer. Keep streamed hash comparisons through the new cap in `core/export/windows_export_fs.dart:332-339,352-365`. The 30 seconds in `core/export/export_service.dart:290-323` cover leases, not transfer. Preserve journal, destination checks and atomic promotion. Only `bytes()` at `core/export/windows_export_fs.dart:341-350` retains the smaller preview byte limit. Keep the 16 Mi pixel check and 200-pixel target in `app/media/export_widgets.dart:367-389`. No image means no consent (`app/media/export_widgets.dart:330-345`). All 20 larger PNGs would still miss this edited-game comparison. The owner can keep the edit or choose another target. Normal export needs no image.

`app/media/media_save.dart:111-143` currently writes a whole response from `core/media/media_reader.dart:234-241`. Replace that read command with one app-only transfer into the private temporary file, not a general agent path writer. Keep the picker, pinned parent outside the library, collision checks and final promotion with the app. In the worker revalidate registration and member digest, create the temporary output exclusively without following links and feed the existing synchronous chunk consumer directly into the file. Flush and close before success. Keep the initial whole-artwork check. Never expose a temporary result on late digest failure. Preserve partial sequence counts.

In `core/media/media_reader.dart:210-219` resolve the ordinal first. For MCP only, ask `verifyPublished` to retain the selected bytes only through the inline cap. Otherwise verify every member with no retained ordinal and return its registered metadata. Do not weaken the core exact-original API. Map the large result to the delta's metadata in `core/media/media_wire.dart:129-146` before base64 encoding. Preserve the shared slot through flush on both success forms and existing error handling (`console/transport.dart:229-251,270-296`, `openspec/specs/mcp-stdio/spec.md:340-351`). A missing ordinal wins over size. Damage anywhere wins over an oversized success. Keep 256 KiB previews. Replace misleading guidance in `core/catalog_media_operations.dart:54-65` and `core/media/media_wire.dart:162-168`:

- Original tool: "Read verified original bytes up to 32 MiB as base64. Larger files return their size and SHA-256 without bytes."
- Large result label: "This file exceeds 32 MiB. Use Save original as… in AssetWeave to get the file."
- Preview tool: "Read a verified PNG or GIF preview up to 256 KiB. Original replies include bytes up to 32 MiB."
- Oversize preview above the inline cap: "Verified preview exceeds the 262144-byte MCP display limit. Use Save original as… in AssetWeave to get the file." Keep the existing advice below that cap.

### D4: Measure the existing decoders before changing architecture

- **Choice:** Set the PNG, artwork and texture limits in the table. Use shared core constants from header check through raster decode, UI and release fixtures. Keep existing GIF, model geometry, JSON, depth, work and timing limits. Require a release result before building the rest.
- **Rejected:** A capture-only change still leaves blank previews. Flutter thumbnail sizing cannot replace strict validation in the console. A renderer fork or second process would change packaging and input without evidence it is necessary.
- **Reversal cost:** medium
- **Important:** yes, visible behaviour and weak timing evidence
- **Chosen by:** user

Check format, side, area, GIF frame count and ordered budget before raster allocation (`core/media/media_runtime.dart:123-157,249-274`, `core/media/media_reader.dart:251-264`). Give each GIF the lesser of remaining artwork pixels and its old aggregate. Charge full logical screens, even for small rectangles. Validate every LZW stream, render only frame zero (`core/media/media_gif.dart:96-109,126-144`). Keep CRC, DEFLATE window, scanline and palette checks and strip untrusted metadata (`core/media/media_png.dart:62-76,107-131,154-180,316-327`). Avoid millions of tiny IDAT records in the raster decoder. Reuse the validated joined data to present one IDAT with a fresh CRC when split, retaining only required picture chunks. Never change stored bytes. Keep typed failure reasons from ADR-015.

`image.PngDecoder` sees the full image before `copyResize` (`core/media/media_png.dart:116-128`, `core/media/media_runtime.dart:283-307`). The pinned PNG decoder has no reduced-size decode. Thumbnails retain only the resized output. Fit and 1:1 may share the full frame. Keep verified model bytes through facts and display checks (`core/media/media_reader.dart:35-50,67-88`). No BIN copy for facts. Before `app/media/model_renderer.dart:103-112`, retain chunk validation, no external loads, embedded header checks and all existing expansion checks including unused resources (`core/media/glb_display_resources.dart:9-74`, `openspec/specs/artwork-media/spec.md:209-229`). Test repeated references to the same encoded data. Count encoded bytes once per texture entry for its selected picture and once for each unselected embedded picture. Refuse before import when the total exceeds 134,217,728 bytes, even if the pixel count fits. Preserve the existing too-large card and facts.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Full-size originals | Smaller copies | high | yes | user |
| S2 | Limits | Separate transfer and display limits | Raise all | high | yes | user |
| D1 | Upgrade | Append v8 | Rewrite v3 | high | yes | user |
| D2 | Space | Allow unknown, block shortage, remove only own stage on full drive | Counter table or blanket refusal | low | yes | user |
| D3 | Transfers | Stream and cap replies | Chunk protocol | medium | yes | user |
| D4 | Display | Measure pinned decoders | New renderer | medium | yes | user |

## Assumptions

- A1: Header fit predicts neither payload validity nor timing. Private files were not decoded. D4 needs generated CI proof and one private check.
- A2: Memory and time below are planning estimates, not measured peaks. Driver allocation, codec temporaries, concurrent work and collection vary. D4 depends on release measurements.
- A3: The external package observations below describe the locked versions and public registry at planning time. Recheck after any lock change. No tracked dependency source is assumed.

## Carried constraints

- C1: Existing libraries keep their art through every upgrade. Invariant. spec: specs/library-storage/spec.md → Requirement: Preserve art when allowing larger files
- C2: The space check never reserves room. Invariant. spec: specs/artwork-capture/spec.md → Requirement: Check available space before staging new artwork
- C3: A large verified original has no inline bytes. Deliberate gap. spec: specs/mcp-stdio/spec.md → Requirement: Read exact originals and bounded display previews over MCP
- C4: An edited file does not inherit the export byte cap for display. Invariant. spec: specs/game-artwork-export/spec.md → Requirement: Preserve modifications in the game folder
- C5: Charge repeated texture decodes. Invariant. spec: specs/artwork-media/spec.md → Requirement: Limit texture expansion before drawing
- C6: Only a full-drive or quota failure permits removal of this attempt's unpublished stage. Invariant. spec: specs/content-store/spec.md → Requirement: Exclusively stage content by artifact

## Diagrams (FULL)

```mermaid
flowchart LR
 Desktop --> Core
 Console --> Core
 Core --> Catalog
 Core --> Store
 Core --> Drive
 Store --> Export
 Store --> Decoder
 Decoder --> Desktop
```

```mermaid
stateDiagram-v2
 Draft --> Checking
 Checking --> Draft: known shortage for new copy
 Checking --> Staging: enough or unknown
 Staging --> Draft: full drive and own stage removed
 Staging --> Incomplete: removal failed or other error
 Staging --> Published: verified rename
 Published --> Orphan: registration failed
 Orphan --> Registered: matching retry
 Published --> Registered: commit
```

```mermaid
sequenceDiagram
 participant App
 participant Core
 participant Drive
 App->>Core: Estimate remaining saves
 Core->>Drive: Available bytes
 Drive-->>App: Dated estimate
 App->>Core: Submit operation
 Core->>Core: Receipt, lock, orphan, hash
 Core->>Drive: Recheck before new stage
 Drive-->>Core: Available now
 Core-->>App: Committed receipt or failure
```

```mermaid
flowchart TD
 Ordinal --> VerifyAll
 VerifyAll --> Damage
 VerifyAll --> Verified
 Verified -->|within inline limit| Bytes
 Verified -->|larger| Metadata
 Bytes --> Flush
 Metadata --> Flush
```

## State & Ownership (FULL)

| State | Writer and authority | Lifetime and invalidation |
|---|---|---|
| Schema and records | Exclusive migrator then catalog transactions | Durable. Roll back failed transaction. |
| Usage and estimate | App owns dated snapshot. Drive owns current availability. | One active scan and latest requested refresh per library. Drop old library and draft generations. |
| Operation | Existing operation holder owns stage and publication. Receipt decides success. | D2 removes only this attempt's unpublished stage on full drive or quota failure. Reconcile leftovers on reopen. |
| Media | Worker owns decode until exit. Page owns current frame or scene. | Drop superseded results and dispose on close. Cache only successful metadata by digest. |
| Original reply | Console owns one slot | Release on error or completed flush. |

## Failure & Visibility (FULL)

| Failure | Visible result and recovery |
|---|---|
| Migration interruption or lock | Both programs refuse incompatible opens. Close old processes, restore room and reopen to retry. |
| Unknown free space | Neutral desktop notice. Both app and agent may save. |
| Known shortage | Block new copies. Refresh the notice on recheck. Same-ID recovery may finish without copying. |
| Full drive or quota | Focus the approved failure notice. Keep draft and prior successes. Apply D2's narrow removal rule. Recovery reports leftovers if removal fails. |
| Export or Save original as fails | Keep existing target. Report failed attempt or saved count. Retry only after resolving the cause. |
| Invalid media, saturation or deadline | Existing invalid, size, busy or timeout state. Damage blocks original delivery. A display refusal does not. |
| GPU failure | Reported failures keep facts. A native crash or driver hang can still affect the app under ADR-033. Stop on any such release result. |
| Agent read fails | Tool error or resource JSON-RPC error. No partial payload. Restart a dead console. |

## Resource Bounds (FULL)

- Copy, verify, export and save use fixed 64 KiB buffers per active transfer, not a list of chunks. Descriptor limit 384 KiB (`DESIGN.md:285-295`). At 10× or 100× the sample, 2,420 or 24,200 files require linear disk space and scan time. Stream entries and keep a running sum. Cap traversal at 64 directory levels and report unavailable beyond that. Coalesce refreshes. Do not queue a scan per file or hold a database transaction during traversal.
- Two verification jobs and two decode jobs per process, 16 queued each. Queue IDs and metadata before opening members. Decode includes queue time in eight seconds. Retain the slot until worker exit. No verification timer (`core/media/media_runtime.dart:93-101,106-112,152-162`, `core/media/media_worker.dart:7-8,16-38`). Keep 256 metadata entries, no full member cache. At most two active inputs plus their transferable copies cost 512 MiB at the member cap. Do not let a timed-out worker release its input slot early.
- One 5472 × 3072 RGBA8 raster costs 64.125 MiB. A 16-bit RGBA source doubles that. At the PNG cap allow 160 MiB source raster, 80 MiB conversion and another 80 MiB output. Budget up to five member-sized encoded buffers per active render for verified input, worker transfer, joined data, sanitized PNG and decoder input. About 960 MiB per worst-case render before runtime overhead, twice that for two. A 200 × 200 thumbnail returns at most 160,000 bytes but pays full source decode first. Four 1:1 compare columns can retain 320 MiB of RGBA plus graphics copies. Do not retain off-page full frames. Measure two simultaneous decodes and compare as well as a single open.
- One scene at a time. Keep the 300 ms dwell and 30 s open deadline (`app/media/model_stage.dart:47-58,100-112`). A timer cannot interrupt page-thread import. At 160 Mi pixels, RGBA8 costs 640 MiB, about 853 MiB with full mipmaps. Allow another 640 MiB during upload, plus geometry, framebuffer, checked GLB and packing. Plan for roughly 1.5–2 GiB graphics and 2–3 GiB private memory, not a hard ceiling. The previous trial peaked at 1,427.3 MiB private and 782.6 MiB dedicated GPU (`docs/model-viewer-test.md:71-82`). Account for two active media jobs alongside a scene and one inline reply per console. Sample combined loads, shared GPU and post-close growth. Each additional console has its own bounds.
- Inline at the cap costs 32 MiB raw plus about 42.7 MiB base64 before JSON and pipe copies. The modified-file path can hold 32 MiB plus transfer and codec copies and a 64 MiB RGBA frame. Neither scales with the new member limit.

## Flow & State Gaps (FULL)

The binding Opus reference is `docs/design/bigger-files/` at `eb860deb43`, including `design-note.md`, `mockup.html` and screenshots. Answers A, A and A govern. Exclude B variants. This reference takes precedence over `docs/design/capture/mockup.html` (6a7798a) where they overlap. Keep `docs/design/media-viewer/mockup.html` (e8e0bfb) and `docs/design/model-viewer/mockup.html` (25bba22).

Use the note's exact status, tooltip, notice and action text, including singular forms and "Not saved". Keep the path ellipsis ahead of the sizes and test both bars down to 960 × 640. Use B, KiB, MiB, GiB and TiB at powers of 1024. Keep one decimal including trailing zero for usage, need, shortage and free space. Round need and shortage up and free space down for display only. Compare exact bytes. Announce the notice, not the repeated action line. Do not take focus on a preflight notice. Ctrl+Enter focuses Check again when short. Hide the space line during progress. On failure focus the notice, list up to five saved names or three plus a count, and keep only unsaved rows. Follow the note's variants for enough, unknown and insufficient room after failure.

Replace the hatched limits with the approved values, without hatching:

- "Up to 128 files, 128 MiB each, 128 MiB in total."
- "{size}, over the 128 MiB limit for one file. Remove it."
- "1 file · {size} of 128 MiB" or "{count} files · {size} of 128 MiB". Keep "These files add up to {size}. A capture can hold up to 128 MiB." Apply the total to a single capture, not to the sum of separate saves.
- Keep the measured dimensions before "AssetWeave previews images up to 8,192 pixels a side. PNGs can have up to 20,971,520 pixels. GIFs can have up to 64 frames and 4,194,304 pixels per frame. The original is kept."
- For aggregate refusal: "AssetWeave decodes up to 20,971,520 pixels for one artwork. Its original is kept." For the GIF ceiling: "AssetWeave decodes up to 16,777,216 pixels across all frames of a GIF. Its original is kept."

Each process can pass a space check before another consumes the room. Keep the registration transaction and startup report, not a cross-process reservation. Never retry a committed member of a separate batch. A stale size estimate cannot override the core. On restart use receipts and recovery, not a persisted draft (`DESIGN.md:1718-1739`).

## Mechanism Ledger (FULL)

| Mechanism | Why keep or reject it |
|---|---|
| Windows probe and streamed folder sum | The catalog misses retained failed copies. Windows knows quota and free space, not this folder's logical size. Dart file metadata and existing Windows path guards cover the walk. |
| Transactional table replacement | SQLite's existing CHECK rejects a larger row. Follow [SQLite's table rebuild](https://www.sqlite.org/lang_altertable.html#otheralter), not direct schema edits. |
| Existing chunk writer and bounded queues | Whole-member saves scale with input. More workers multiply raster memory. No extra service, cache, lock or retry scheme. |
| Strict header and expansion checks | Small compressed input can allocate a huge raster. The decoder's pixel setting alone does not enforce the ordered budget or strict grammar. |
| No new codec or library fork | Reconsider only if release evidence rules out the current libraries. No copied upstream code. |

Main pins `flutter_scene` 0.25.1, `image` 4.13.1, `sqlite3` 3.9.3 and `win32` 6.4.0 (`pubspec.lock:242,300,617,777`). The installed APIs cover drawing, strict-pipeline raster output, transactional SQL and per-caller disk space on Windows x64. No new dependencies. The respective maintainers are Brandon DeRosier, Brendan Duncan, Simon Binder and Halil Durmus. Retain the MIT notices and win32's BSD-3-Clause notice. Both licences permit commercial use. Public pub.dev releases checked on 2027-01-01 were 0.25.3, 4.15.1, 3.9.5 and 6.4.0 respectively. Their advisory feeds returned no entries. That does not rule out driver faults, pending bugs or transitive issues. Check locked versions again if PR 42 lands first. Repeat release and migration proof on that base.

## Risks / Trade-offs

The owner reported 814 ms in CI at the old limit. Scaling by texture area alone gives 2.04 s, or 3.26 s by file bytes alone. These are stress estimates, not a measured prediction. Expect a real risk of missing one second. The earlier 4K prop took 2.39–2.98 s end to end with unknown dimensions (`docs/model-viewer-test.md:33,59`). Allow several seconds for opening, provisionally 6–12 s. For a 16.8 million pixel PNG, budget 2–6 s each for thumbnail and 1:1 at an assumed 3–8 million source pixels/s, plus verification and queue delay. Measure both separately, including a cold strict description before the viewer frame. No throughput guarantee.

Extend the existing release measurement (`app/media/model_smoke.dart:217-225,234-244,295-314`, `tool/release.dart:641-644,704-728`). Generate a real drawable 128 MiB GLB with ten distinct 4K textures and near-limit geometry, plus a 5120 × 4096 PNG, a 5472 × 3072 PNG and poorly compressible inputs. Exercise actual visible textures, not just padding. Capture the generated files into a temporary library and open them through the core display, description, thumbnail and frame reads. Do not call `checkModelDisplay` alone, because that skips verification, the queue and the eight-second deadline. Apply the 30-second open deadline too. Before this gate, build only the limits, migration 0008, the decoder and texture checks and this measurement.

Record repeated cold and warm load, decode, first paint, continuous frame gaps, event delay, private and resident peaks, dedicated and shared GPU and close. Mark missing counters unknown, not zero. CI speed never fails a test. Missing proof, a crash, growing retained memory, a deadline miss or a pause over one second stops further work for owner judgment. Prefer reducing measured blocking work and keeping the limit. Alternatives are accepting the measured pause, using a lower-resolution display copy while keeping originals, or delaying the change. A lower cap that misses the rifles does not meet the brief.

## ADRs

Follow DESIGN.md ADR-009, 010, 013, 015, 016, 019, 022, 025, 026, 029, 032 and 033. Keep the offline ZIP, pure Dart picture checks, immutable migrations, operation replay and existing renderer exception. Update current limits and byte-read guidance during apply, not accepted ADR text. Record the split between storage and inline delivery in the MCP spec. No new technology or storage format beyond a numbered migration.

## Open Questions

None. The release proof and the one-second stop rule still apply.
