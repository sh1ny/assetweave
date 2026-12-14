# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Core, decoder isolates, desktop host, Windows runner, and stdio transport exchange typed requests or bytes. |
| T2 State | Yes | Decode metadata cache, grid query state, viewer stack, and correction drafts. No durable new state. |
| T3 Concurrency | Yes | Worker admission, deadlines, external commits, queued thumbnails, foreground reads, and native saves. |
| T4 Boundaries | Yes | PNG and GIF file formats, isolate messages, MCP tools and resources, and Windows output paths. |
| T5 Volume | Yes | Slots can hold more candidates than fit in the viewport or a page. |
| T6 Risk | Yes | Bounded decoding handles untrusted bytes, and native save writes outside the library. |

TIER: FULL

## Context

- `packages/assetweave_core/lib/src/capture/artifact_catalog.dart:269–305` verifies whole artworks for detail and original reads. Lines 308–365 snapshot registered facts and compare the manifest with the record. `packages/assetweave_core/lib/src/content/content_store.dart:186–223` has verified original and whole-artwork reads. Reuse those checks; do not make a parallel path reader.
- `packages/assetweave_core/lib/src/candidates.dart:176–215` uses ascending placement keys and a query identity that includes slot and visibility. Lines 145–170 record expected-revision visibility updates. `packages/assetweave_core/lib/src/capture/capture_lineage.dart:56–57,85–97,117–126` inserts edges in capture order but pages existing lineage by UUID. The row table uses an implicit rowid (`packages/assetweave_core/lib/src/store/migrations/0003_capture.dart:78–86`); shipped guards prevent replacing or deleting edges (lines 156–162). The captured manifest also retains the ordered input array (`packages/assetweave_core/lib/src/capture/capture_input.dart:414–423`).
- `apps/assetweave_app/lib/src/core_host.dart:37–63,441–505` defines typed host requests and makes capture and reconciliation asynchronous relative to ordinary catalog requests. `apps/assetweave_app/windows/runner/capture_channel.cpp:90–121,128–147` uses the HWND-owned native picker and maps cancellation separately from failure.
- See [proposal.md](proposal.md) for scope and [the approved design note](../../../docs/design/media-viewer/design-note.md) for layout, copy, tokens, focus, and interaction. The approved sequence-save refusal is in the desktop delta.

## Decisions

### D1: Keep preview validation and its bounds in core

- **Choice:** Verify the whole artwork for `describe`, MCP previews, and originals. Verify only attempted members for thumbnails. The viewer verifies the full artwork on open, a candidate or artwork change, Try again, or a commit that changes the open artwork's record. Other commits refresh grid and facts without rehashing it. Re-verify the current eligible member before display. Cache only successful validation metadata by digest, never an integrity verdict or decoded pixel buffer.
- **Rejected:** Rely on Flutter or MCP to validate independently. Their decoders and call order could give different results for the same stored member.
- **Reversal cost:** medium
- **Important:** yes, binds the shared preview contract and resource bounds.
- **Chosen by:** user, through ROADMAP and DESIGN §14, ADR-009 and ADR-015.

### D2: Separate an image's decode limit from a busy decoder

- **Choice:** Carry the path-free limit detail and known dimensions through all typed descriptions and thumbnail results. An unresolved busy predecessor cannot make a later member eligible by spending zero pixels. A busy thumbnail attempt stops the search. A saturated verification queue reports busy without claiming a completed integrity check. On decode expiry, return busy, stop active CPU work, and wait for worker exit before reusing its slot.
- **Rejected:** Guess a retry reason using elapsed time. The app cannot tell a queue refusal from a bad header that way.
- **Reversal cost:** medium
- **Important:** yes, changes visible failure copy and MCP results.
- **Chosen by:** user.

### D3: Fit the stage, keeping whole pixels at and above 1:1

- **Choice:** Keep the grid mounted while showing the viewer in its content area. Use integer scaling and nearest neighbour at and above 1:1, exact fractional Fit with smoothing below 1:1, and the same remembered backdrop in either view. Only the GIF's first frame is rendered.
- **Rejected:** Use nearest neighbour at every scale or carry the prototype's fixed stage heights over. Shrinking with nearest neighbour would drop rows and columns; fixed web heights would leave stage space unused.
- **Reversal cost:** low
- **Important:** yes, changes visible art rendering and navigation.
- **Chosen by:** user.

### D4: Keep existing catalog pages and add an explicit desktop order

- **Choice:** Use a descending keyset direction and slot count query for the desktop. Preserve default catalog order and its cursors. Query tree counts by batches of slot IDs no larger than a page. Give the app a bounded input facts read in insertion order, independent of the existing UUID-sorted lineage page and content availability. Joins return labels and capture facts without per-tile queries or byte reads.
- **Rejected:** Reverse each ascending page at the app or load an entire slot and reverse it. Neither gives correct bounded pagination.
- **Reversal cost:** low
- **Important:** yes, preserves existing read contracts while supplying the approved grid order and counts and made-from order.
- **Chosen by:** user for grid and made-from ordering and counts; the separate private queries preserve the shipped behavior.

### D5: Describe GIF timing availability without shipping playback timing

- **Choice:** Report `encoded` only when eligible ordinal 0 is a GIF with positive delays on all frames. Do not return durations or FPS. Count logical-screen pixels for every frame. Render only the first frame at its offset on a transparent logical screen, retaining GIF transparency and ignoring the global background colour.
- **Rejected:** Report all GIFs as `unconfigured` until M5 or return timeline values now. The first would drop a promised description state; the second would bring playback contracts into M3.
- **Reversal cost:** medium
- **Important:** yes, binds MCP description and display behavior.
- **Chosen by:** user.

### D6: Return one base64 copy and hold a single original response slot

- **Choice:** The MCP tool includes original base64 only in `structuredContent.data`; its text carries label and digest metadata. The original resource emits one blob part. One shared slot accepts an original tool or resource call and holds it through stdout flush. Competing originals receive retryable `SERVICE_UNAVAILABLE`.
- **Rejected:** Include base64 in both routes of the same tool result or release the slot when a handler returns. Both permit more than one large retained copy before stdout drains.
- **Reversal cost:** medium
- **Important:** yes, binds MCP response shape and contention behavior.
- **Chosen by:** user.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Media scope | Still GIFs and sequence files | Playback or frame stepping | Medium | Yes | User |
| S2 | Facts and input scope | Correct existing assertions; follow read-only inputs | Add new assertions and input edits | Medium | Yes | User |
| S3 | Save originals | Confirmed atomic single replace; exact sequence names, no overwrite | Silent replacement, renaming or deleting completed outputs | Medium | Yes | User |
| S4 | MCP rollout | Twelve tools and two templates | Expose later-milestone tools | Medium | Yes | User |
| D1 | Media ownership | Core validates with operation-specific integrity scopes and targeted viewer verification | Independent adapter decoders or rehash on unrelated commits | Medium | Yes | User |
| D2 | Limit detail | Typed reasons, deadline stop and busy barrier for ordered results | Guess from duration or treat busy as unavailable permanently | Medium | Yes | User |
| D3 | Stage | Whole-pixel scale or smooth shrink | Nearest at every size and fixed heights | Low | Yes | User |
| D4 | Desktop reads | Bounded newest-first pages, counts and ordered input facts | Reverse pages or load the slot | Low | Yes | User |
| D5 | GIF metadata and still | Ordinal-zero timing availability, transparent canvas, no timeline data | Omit availability, fill the canvas background, or ship timeline data | Medium | Yes | User |
| D6 | Original response | Put base64 in structured data only; hold one slot through flush | Duplicate base64 or release before flush | Medium | Yes | User |

## Assumptions

- **A1:** The pinned `image` decoder's success is not sufficient proof that every stored PNG scanline or GIF frame is well-formed. Confirm decoder behavior with independent strict fixtures and retain any bounded validation that the dependency does not provide. Depends on D1.
- **A2:** Insertion assigns rowids in recorder order and the app does not rewrite the edge table. Verify an existing library with duplicate inputs and a reopen. `rowid` is private to the bounded app query, never a cursor or part of the wire result. Depends on D4.
- **A3:** Confirm that the pinned SDK serializes resource blob and label parts in one response and that the replacement writer recognizes the original-bearing frame for its flush acknowledgment. Use a real stdio client, exact-at-cap payloads, and an event-gated writer. Measure and record peak resident memory for a real exact-at-cap original read. Depends on S4 and D6.

## Carried constraints

- **C1:** A positive decode cache entry does not certify later reads. Kind: invariant. Destination: spec: specs/artwork-media/spec.md → Requirement: Describe the verified artwork in captured order.
- **C2:** Abort timed-out decode work and hold its permit until worker exit. Kind: invariant. Destination: spec: specs/artwork-media/spec.md → Requirement: Bound decode work and report the limit.
- **C3:** Full `describe` and lazy thumbnails verify different scopes; a thumbnail is not proof of intact artwork. Kind: invariant. Destination: spec: specs/artwork-media/spec.md → Requirement: Verify only the required content for a thumbnail.
- **C4:** GIF timing and clip playback are not interactive in v1. Kind: deliberate gap. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Fit, zoom and pan the still viewer.
- **C5:** Unrecorded facts and input edits cannot create a mutation in the viewer. Kind: deliberate gap. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Read artwork facts and correct an existing assertion.
- **C6:** Case-colliding or invalid capture labels must be refused at save without changing history or overwriting. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Save intact originals through native dialogs.
- **C7:** Preserve input insertion order if rebuilding or running `VACUUM` on the edge table; record explicit ordinals first if the operation cannot promise order. Kind: invariant. Destination: doc comment: packages/assetweave_core/lib/src/capture/capture_lineage.dart CaptureLineage.
- **C8:** Desktop sort direction is part of the cursor's query identity. Kind: invariant. Destination: spec: specs/asset-slot-catalog/spec.md → Requirement: Read candidate counts and newest-first pages for a slot.
- **C9:** M3 exposes GIF timing availability, not durations or FPS. Kind: deliberate gap. Destination: spec: specs/artwork-media/spec.md → Requirement: Describe the verified artwork in captured order.
- **C10:** Hold the MCP original response slot until the serialized bytes are flushed. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Limit original response memory on stdio.

## Diagrams (FULL)

### T1. Calls and ownership

```mermaid
flowchart LR
  Desktop[Flutter workbench] --> Host[Desktop core host]
  Desktop --> Dialog[Windows dialogs]
  MCP[Stdio adapter] --> Core[Core operations]
  Host --> Core
  Core --> Catalog[SQLite]
  Core --> Store[Preserved content store]
  Core --> Pool[Decode pool]
```

### T2. Navigation stack

```mermaid
stateDiagram-v2
  [*] --> Slot
  Slot --> Candidate: Open current tile
  Slot --> Artwork: Follow made-from row
  Candidate --> Artwork: Follow made-from row
  Artwork --> Artwork: Follow a further made-from row
  Candidate --> Slot: Back
  Artwork --> Slot: Back to grid facts
  Artwork --> Candidate: Back to viewer facts
```

### T3. Active deadline

```mermaid
sequenceDiagram
  participant C as Caller
  participant P as Decode pool
  participant W as Decode isolate
  C->>P: Submit work
  P->>W: Grant one slot
  P-->>C: Deadline expires, return busy
  P->>W: Request immediate isolate exit
  W-->>P: Confirm exit
  P->>P: Release slot
```

### T4. Data released to callers

```mermaid
flowchart LR
  DB[Registered snapshot] --> Check[Verify descriptor and member digest]
  File[Preserved file] --> Check
  Check --> Validate[Header, budget and strict decode]
  Validate --> Result[Typed eligibility]
  Validate --> Preview[Verified exact bytes or first-frame pixels]
  Check --> Save[Verified original bytes]
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Candidate and input facts | Existing core catalog and lineage writers | Library lifetime | Read on demand; update only by approved mutations | SQLite |
| Decode admissions and deadlines | Process-local core decode pool | One queued or active operation | Queue deadline, or confirmed decode completion or exit | Pool bookkeeping and worker exit messages |
| Verification admissions | Core media read module | One live verification | No new verification starts before the prior handle work for its slot completes | Verification scheduler and worker completion |
| Original response admission | MCP frame writer | Read admission until the carrying frame's flush | Clear on a small error, successful flush, or transport failure; never before writing a successful large frame | Transport's original response slot |
| Successful validation metadata | Core media read module | Core lifetime | FIFO eviction at 256 entries; each byte read verifies again | Digest of verified bytes |
| Grid pages, visibility filter, anchor and current ID | Slot grid session | While the slot view is active | Scope changes start a new generation; commit refresh replaces the loaded window and its cursor together | Core pages for records; session for focus and scroll |
| Viewer frame, source, pan and navigation stack | Desktop media session | Until leaving the viewer | Drop obsolete results on scope or file changes; reset pan on candidate or file change | Current scoped record and eligible preview |
| Correction drafts and conflicts | App session keyed by assertion ID | Until save, cancel, discard or app exit | Adopt only changes the base; deliberate retry for writes | Core for current revision; form for draft |
| Backdrop | Existing workbench preferences | Across launches | Persist user changes with the existing settings store | Library settings |
| Save attempt | Desktop save command | From destination confirmation to completion | Close handles and clean only this attempt's stages | The selected output directory and intact verified originals |

## Failure & Visibility (FULL)

| Component | Interruption | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Stored member verification | Missing, changed, or unsafe file | Return no bytes for that scope; retain catalog facts | Reads verify again | Workbench or MCP |
| Decoder | Invalid data, budget refusal, queue full, deadline or worker exit | Map to a typed reason; release the active permit on completion or confirmed exit only | Retrying a busy read is safe; no automatic retry for permanent reasons | Workbench or MCP |
| Grid and facts reads | Query error or late result | Keep loaded view on refresh failure; discard old generation replies | Yes | Workbench alert or busy status |
| Visibility or claim write | Current revision moved or host reply lost | Keep observed state or draft, let the user reload or adopt and submit again | No automatic retry | Workbench |
| Original save | Cancel, preflight refusal, verification failure or I/O loss | Cancel without changes. Refuse invalid inputs before publication. Leave completed sequence files in place and clean only unpublished stages. | User can choose another folder after a collision | Viewer alert includes completed count on partial failure |
| MCP resource read | Malformed URI, or library cannot serve it | Use a JSON-RPC error; an ineligible preview is a successful label | Yes if cause clears | MCP client |

## Resource Bounds (FULL)

| Work | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Decoder admission and pixels | Artwork media delta and DESIGN §6.1 | Fail before allocating pixels or accepting excess work | Eight seconds including decode queue time | Fixed active and queued decode jobs |
| Media verification | Up to two preview inspections per process, with 16 waiting. A full pass hashes at most 128 MiB plus a bounded descriptor; re-reads on decode cache misses add at most one more pass. The original slot and desktop save each admit one independent read in their own process. | A saturated preview queue returns `busy`. No preview bytes are allocated before admission. | Do not kill a native handle-owning verifier mid-read. Return its slot after handles close. Decode deadlines remain separate. | Work follows the requested artwork, not the library. Viewer steps normally hash only the current member; save verifies the artwork once and re-verifies each member before its write. |
| Decode result and cache | One member's encoded bytes per active transfer; successful headers only in 256 FIFO entries | No retained source or expanded pixels in the cache | Neither a cached digest nor prior verification bypasses the current read | Cache memory stays fixed |
| Catalog and drafts | Existing page limits; loaded extent ends at a placement key; at most 128 made-from rows per artwork; one open draft per edited claim | Join labels within one page. Refresh one slot window at a time with one pending refresh. | Existing SQLite timeout | Grid paint and thumbnail work follow viewport. Catalog refresh follows the loaded key range, including later insertions before its end. |
| App images | Visible tile pixels at their physical sizes and one current viewer frame; two thumbnail calls per surface. Full source-size decode scratch is restricted to the active jobs, and a large thumbnail crosses isolate boundaries only at display size. | Dispose offscreen images and fence obsolete results. Keep only navigation state beneath the top viewer entry. | Loading indicator follows the approved tokens | Stored thumbnails do not grow with library size or source dimensions. |
| Original save | One desktop save; one member buffered at a time | Check targets and verify content before publication. | No new save timeout | A sequence writes at most the existing capture aggregate cap. |
| MCP original payload | One original tool or resource response through flush: 32 MiB raw, the base64 string (about 43 MiB), the serialized frame string and its UTF-8 bytes. At most four large buffers per admitted original. | Reject competing originals before reading their bytes. Metadata and cap-limited preview responses do not need this slot. | Stdio flush, not a time delay, releases the slot. | Concurrent originals do not produce another large response buffer. |

## Flow & State Gaps (FULL)

1. Validate IDs and ordinals on the catalog isolate and snapshot catalog data there. Dispatch manifest comparison and SHA-256 work to a bounded verification isolate in both processes. `describe` and MCP previews verify every stored member before reporting eligibility; a verification failure suppresses all their previews. Read individual members again only on decode cache misses or when returning bytes, and withhold the eligible result if a repeat read fails. Thumbnail verifies the descriptor and attempted members only and stops at the first busy attempt. A full verification is triggered only by D1's events; use the previous description to step between files and verify the current member before display. A repeat-read integrity failure invalidates the displayed description and removes the current preview. For MCP, check ordinal existence before eligibility, then the cap and verified format before allocating base64.
2. Walk headers before strict decode. For PNG, check chunk length, order, CRC, and the expected filtered scanline sizes, including Adam7 passes. Cap inflate to those sizes, validate filters and pixel decode, and do not inflate unrelated metadata in the pixel path. For GIF, validate screen, extensions, image rectangles and trailer, bound LZW output by its frame rectangle, and reject premature, overflowing or invalid streams in any frame. Use `image` 4.13.x to read the first frame after validation and place that rectangle at its recorded offset on a transparent logical screen. Leave transparent-index pixels transparent and ignore the global background colour. Count the whole logical screen for every frame. Expose only ordinal-zero GIF timing availability; do not generate timing arrays or re-encode exact MCP preview bytes.
3. Keep CPU decode isolates separate from threads or isolates that own native read handles. Verification runs off the app host catalog queue and off the MCP event loop; both dispatch media as asynchronous work. Close verification handles normally before reclaiming admission. A saturated verification queue reports `decode-limit`/`busy` without opening a file. For `describe`, that includes every member and leaves integrity unchecked. Start decode deadlines when work enters the decode queue, use a monotonic timer, and kill a timed-out active decode isolate. Reclaim its slot only after exit. A busy predecessor whose cost is unresolved leaves later members that could depend on that cost `busy`; do not render them or cache these temporary results. Shutdown closes admission and settles worker lifecycle before disposing the pool. Tests inject one clock and timer source per case and use gated work and exit events; neither Dart tests nor Flutter widget tests assert real elapsed time. Flutter uses the tester's fake time for Loading, the toast and grouped arrival announcements.
4. Extend watcher reads with a slot window and batched counts for displayed tree pages. Record the last loaded `(placedAt, id)` as the loaded extent. Rebuild through that key, accepting insertions before it, and issue a new continuation for the resulting window. Run one refresh with one pending bit; repeated writes during the refresh set that bit instead of restarting in-flight work. Preserve the visible ID anchor across order changes. Reuse the capture registration watermark and actor to identify new agent captures; placement, unhide and paging are not arrivals. Read revision 1 audit evidence for the placement actor. For made-from facts, order the bounded output's input rows by insertion rowid and join owning project and asset, including hidden inputs. MCP keeps the existing core lineage cursor and order.
5. Keep page focus separate from domain selection. Esc closes an inline correction first, then the current viewer scope; an artwork opened from a made-from row returns to its origin, including its scope, file, zoom and focus. A candidate hidden by an external commit remains directly readable and open. On explicit correction save, use the core's canonical validation for the exact UTF-8 envelope, preserve conflict data, and mark the correction source `app` without letting an agent field spoof the recorder. Unrecorded fields stay read-only. Use mounted/generation checks on every asynchronous completion that can update a navigated view.
6. Use the existing HWND-owned runner channel for save-file and folder selection. Return destination and confirmation only to the app save command, never to MCP or diagnostics. Reject a destination that resolves into the current library, including an alias or junction. Only a successful dialog result for the same existing entry observed by its overwrite callback authorizes single-file replacement. Recheck that entry before promotion. Write verified bytes to a unique stage beside the target, flush and close, then atomically replace the confirmed entry. Without confirmation, use a no-replace move. Sequence preflight checks every Windows component, reserved names, target collisions and existing entries including links before staging. Verify the whole preserved artwork before publishing. Promote one verified member at a time without replacement. If publication fails later, retain completed files, remove only unpublished stages, and report how many files were saved. Never delete or overwrite a racing sequence destination.
7. Register the twelve operations via the shared catalogue and the two resource patterns at the stdio adapter. Keep resource discovery available after a refused library open. Check URI segments before forming paths. Track in-flight tool and resource futures with one EOF drain. Replace the `stdout.addStream` pipeline (`apps/assetweave_mcp/lib/src/transport.dart:22–24`) with a serial writer. Add the frame's UTF-8 bytes and newline, await `stdout.flush()`, then take the next frame. Release the original slot only when its frame flushes. If the string-only SDK channel requires an internal marker, reserve a generated marker in response metadata and encode the spans before and after the marker without building a second frame string. The marker is never a wire field. Closing or failing stdout releases pending work without reporting a successful flush. No network listener, pinned resource or subscription is added.
8. For tile display, pass the visible stage size to the preview adapter. For a source smaller than that stage, keep its original pixels and use integer scaling. For a larger source, resample to the fitted stage size before publishing the thumbnail result. Dispose it when the tile leaves view or its result becomes stale. Maintain one full-size current viewer frame, not full images for nested views.
9. Assert the media fixture behavior from DESIGN Appendix A that M3 delivers: valid grid and irregular PNG stills, ordered normal and bounded sequences, PNG size and corruption, GIF availability and frame count, ordinal-zero encoded or unconfigured state, invalid later GIF LZW, excessive GIF frames, and opaque originals without rendering. Generate a first-frame GIF in test code with an offset rectangle, transparent index, and non-zero global background index. Check exact still pixels and ignore later frames. In parity case M5, keep the thumbnail expectation and change the member-4 MCP preview after corruption of members 0–3 to `missing-or-corrupt`. Do not assert durations, later disposal, clip validity, or playback pins in M3.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Header checks, strict bounded decode and isolated admission | Yes | Plausible headers can hide excessive allocations or corrupt later pixels. Concurrent callers otherwise accumulate work and delay every other request. | A strict dependency that can demonstrate the same checks and bounded behavior |
| Digest-keyed FIFO metadata cache | Yes | Reopening a tile and viewing the same artwork repeat the expensive validation. Cached verification would conceal later storage damage. | A measured decoder change that makes caching unnecessary, or a cache with a proven lower cost |
| Watched slot query with anchor and generation fence | Yes | Agent capture and rapid navigation can reorder rows after a request was started. | A catalog subscription delivering equivalent ordered snapshots |
| Atomic file promotion with no-replace or confirmed replace | Yes | Destination contents can change between the dialog check and a write. A complete stage prevents truncating a confirmed file on failure. | An equivalent native safe-write primitive |
| MCP original slot through writer acknowledgment | Yes | The stdout buffer can retain an encoded original after the handler has completed. | A transport providing bounded original response buffering directly |
| Durable grid cache, decoder repair, pending save journal | No | The grid can reload; decode cannot repair immutable originals; save never overwrites a sequence member. | A future requirement for crash-resumable multi-file saves |

## Risks / Trade-offs

- Full artwork verification and thumbnails have intentionally different costs and scopes. A tile does not imply the complete artwork can be saved.
- App preview decoding and saving may see a changed file after a description. Check the bytes being rendered or written, not the last displayed status.
- A multi-file write cannot publish independent Windows directory entries atomically. Preflight refusals write no file, and no-replace publication protects files created by another process during the save. Report an interrupted save rather than claiming that all members were written.
- Keep review badges read-only. Their M4 mutations and the M5 and M6 placeholder areas do not register operations or change focus order.

## ADRs

- **In force, constraining this change:** ADR-007, ADR-009, ADR-010, ADR-015, ADR-016, ADR-017, ADR-018, ADR-020, ADR-024, ADR-025, ADR-026.
- **To record during apply:** Amend DESIGN §14.4 for smoothing below 1:1, nearest neighbour at and above it, and the approved operation-specific verification scopes. Keep exact preview and original bytes distinct from desktop display pixels. Record the approved limit details, GIF metadata scope, preview verification and save rules in DESIGN §§14 and 18 and the roadmap rows they refine. Clarify that M3 ships the unpinned aggregate budget for MCP preview, while pins and playback remain M5. Amend DESIGN Appendix C and the ROADMAP M3 exit criterion to record the changed preview expectation in parity case M5: after members 0–3 are corrupted, the member-4 MCP preview is `missing-or-corrupt`; the thumbnail still finds member 4. No ADR is superseded by this rendering choice.
- **MCP suffix (owner-approved during apply):** Keep the untrusted-evidence suffix on `media_original` and `media_preview`. Remove their exemption markers in DESIGN Appendix B and correct ROADMAP MCP-5. Both tools use fixed labels, not captured text. The tool descriptions and results stay unchanged.
