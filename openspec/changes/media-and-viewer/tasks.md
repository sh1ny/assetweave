# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Infer and validate supported image formats | Magic wins over a conflicting label | `packages/assetweave_core/test/media_test.dart` | media magic overrides recorded hints | green |
| Infer and validate supported image formats | Later corruption invalidates a GIF | `packages/assetweave_core/test/media_test.dart` | later GIF LZW corruption prevents every preview | green |
| Infer and validate supported image formats | Reject damaged and unsupported inputs distinctly | `packages/assetweave_core/test/media_test.dart`, `packages/assetweave_core/test/media_png_test.dart` | malformed image data is distinct from opaque content; allows PNG copies only from written bytes in the zlib window | green |
| Bound decode work and report the limit | Accept an image at the size boundary | `packages/assetweave_core/test/media_test.dart` | enforces the inclusive axis and frame pixel caps | green |
| Bound decode work and report the limit | Distinguish size, frames and aggregate limits | `packages/assetweave_core/test/media_test.dart` | exposes each structural limit and known dimensions | green |
| Bound decode work and report the limit | Charge the GIF logical screen for every encoded frame | `packages/assetweave_core/test/media_test.dart` | charges every GIF frame at logical screen size | green |
| Bound decode work and report the limit | Refuse busy work without freeing a live decode slot | `packages/assetweave_core/test/media_pool_test.dart` | cancels expired work and keeps the permit until exit | green |
| Bound decode work and report the limit | Refuse verification work before reading files | `packages/assetweave_core/test/media_pool_test.dart` | refuses verification saturation without opening artwork | green |
| Describe the verified artwork in captured order | Describe every member of a bounded sequence | `packages/assetweave_core/test/media_test.dart` | describes a bounded sequence in capture order | green |
| Describe the verified artwork in captured order | Do not bypass the budget after a predecessor times out | `packages/assetweave_core/test/media_pool_test.dart` | keeps later eligibility busy after an unresolved predecessor | green |
| Describe the verified artwork in captured order | Refuse all member previews after full verification fails | `packages/assetweave_core/test/media_test.dart` | stored damage overrides cached decode and refuses all described previews | green |
| Describe the verified artwork in captured order | Distinguish ordinal-zero GIF timing without returning timings | `packages/assetweave_core/test/media_test.dart` | reports timing availability only for eligible GIF ordinal zero | green |
| Verify only the required content for a thumbnail | Return the first eligible member | `packages/assetweave_core/test/media_test.dart` | thumbnail advances past a permanent refusal | green |
| Verify only the required content for a thumbnail | Separate thumbnail eligibility from full artwork integrity | `packages/assetweave_core/test/media_test.dart` | thumbnail verifies only the descriptor and attempted members | green |
| Verify only the required content for a thumbnail | Report why no thumbnail could be shown | `packages/assetweave_core/test/media_test.dart` | exposes each structural limit and known dimensions | green |
| Verify only the required content for a thumbnail | Do not skip a temporarily busy member | `packages/assetweave_core/test/media_pool_test.dart` | thumbnail stops on a busy earlier member | green |
| Serve exact eligible previews independently of original access | Preview and original contain the same bytes | `packages/assetweave_core/test/media_test.dart` | serves the exact eligible PNG and GIF bytes | green |
| Serve exact eligible previews independently of original access | Show only the first GIF frame on a transparent canvas | `packages/assetweave_core/test/media_test.dart` | renders GIF frame zero at its offset on a transparent logical screen | green |
| Serve exact eligible previews independently of original access | Read a refused preview as an original | `packages/assetweave_core/test/media_test.dart` | keeps opaque invalid and oversized originals exact | green |
| Serve exact eligible previews independently of original access | Exclude unavailable predecessors from the budget | `packages/assetweave_core/test/media_test.dart` | invalid predecessors cost no pixels but damaged stored bytes refuse MCP preview | green |
| Serve exact eligible previews independently of original access | Refuse an intact member when another stored member is damaged | `packages/assetweave_core/test/media_test.dart` | invalid predecessors cost no pixels but damaged stored bytes refuse MCP preview | green |
| Serve exact eligible previews independently of original access | Re-verify the current file before drawing it | `packages/assetweave_core/test/media_test.dart` | verifies the exact member bytes again before display | green |
| Serve exact eligible previews independently of original access | Ignore unrelated commits when verifying an open viewer | `apps/assetweave_app/test/media_workbench_test.dart` | re-verifies media only for the open artwork and explicit retry | green |
| Read candidate counts and newest-first pages for a slot | Count all candidates independently of page size | `packages/assetweave_core/test/candidates_test.dart` | counts placements without reading pages or artwork | green |
| Read candidate counts and newest-first pages for a slot | Count a page of slot rows without reading artwork | `packages/assetweave_core/test/candidates_test.dart` | counts placements without reading pages or artwork | green |
| Read candidate counts and newest-first pages for a slot | Continue at a placement time tie after a write | `packages/assetweave_core/test/candidates_test.dart` | pages the desktop grid newest first across a concurrent placement | green |
| Read candidate counts and newest-first pages for a slot | Distinguish an empty slot from a missing slot | `packages/assetweave_core/test/candidates_test.dart` | returns zeros for an empty slot and rejects an unknown slot | green |
| Browse and refresh the slot candidate grid | Browse, inspect, and continue by keyboard | `apps/assetweave_app/test/media_workbench_test.dart` | opens the slot grid and pages it with one focus stop | green |
| Browse and refresh the slot candidate grid | Distinguish all hidden, empty, and a failed page | `apps/assetweave_app/test/media_workbench_test.dart` | distinguishes an empty slot all hidden candidates and failed loads | green |
| Browse and refresh the slot candidate grid | Keep the visible anchor and loaded depth across agent capture | `apps/assetweave_app/test/media_workbench_test.dart` | retains the loaded key extent and scroll anchor after an agent capture | green |
| Browse and refresh the slot candidate grid | Coalesce refresh while keeping the loaded range | `apps/assetweave_app/test/media_workbench_test.dart` | queues one follow-up during a held refresh | green |
| Browse and refresh the slot candidate grid | Fence late catalog reads | `apps/assetweave_app/test/media_workbench_test.dart` | ignores pages from a previous slot filter and library | green |
| Load images only when visible and show why previews fail | Display a sprite crisply in a larger tile | `apps/assetweave_app/test/media_workbench_test.dart` | loads visible tiles with resized pixels and member counts | green |
| Load images only when visible and show why previews fail | Distinguish a busy preview from a damaged stored copy | `apps/assetweave_app/test/media_workbench_test.dart` | retries a busy tile exactly once after scrolling it away; keeps original access when busy but refuses a damaged stored copy | green |
| Load images only when visible and show why previews fail | Scrolling away does not start offscreen work | `apps/assetweave_app/test/media_workbench_test.dart` | fences offscreen thumbnail work and late results | green |
| Open and navigate scoped artwork without changing decisions | Open a candidate and return to it | `apps/assetweave_app/test/media_workbench_test.dart` | restores grid candidate focus and scroll after viewer navigation | green |
| Open and navigate scoped artwork without changing decisions | Inspect a hidden input from another project | `apps/assetweave_app/test/media_workbench_test.dart` | follows a hidden cross-project input and restores its origin | green |
| Open and navigate scoped artwork without changing decisions | Validate the serialized navigation state | `apps/assetweave_app/test/media_workbench_test.dart` | round-trips valid media navigation and discards invalid keys | green |
| Fit, zoom and pan the still viewer | Fit a sprite and pan a zoomed image | `apps/assetweave_app/test/media_workbench_test.dart` | keeps whole-pixel zoom and clamps pointer and keyboard pan | green |
| Fit, zoom and pan the still viewer | Shrink a large image and return to one-to-one | `apps/assetweave_app/test/media_workbench_test.dart` | smooths fractional Fit and restores exact one-to-one scale | green |
| Fit, zoom and pan the still viewer | Show GIFs as stills and step through sequence files | `apps/assetweave_app/test/media_workbench_test.dart` | shows a GIF still and steps through sequence members without playback | green |
| Change placement visibility without making a decision | Hide and undo from the viewer or grid | `apps/assetweave_app/test/media_workbench_test.dart` | hides from the grid or viewer and undoes by the saved revision | green |
| Change placement visibility without making a decision | Recover from a stale visibility action | `apps/assetweave_app/test/media_workbench_test.dart` | does not retry hide or undo after a revision conflict | green |
| Read artwork facts and correct an existing assertion | Read provenance, files, and placement even after content loss | `apps/assetweave_app/test/media_workbench_test.dart` | keeps ordered provenance files and placement visible after damage | green |
| Read artwork facts and correct an existing assertion | Submit an inline correction and keep prior history | `apps/assetweave_app/test/media_workbench_test.dart` | keeps a correction draft across views and appends its revision; saves an inline correction from the inspector and restores focus | green |
| Read artwork facts and correct an existing assertion | Refuse invalid correction values | `apps/assetweave_app/test/media_workbench_test.dart` | rejects blank oversized and over-budget corrections without writing | green |
| Read artwork facts and correct an existing assertion | Choose how to handle a concurrent correction | `apps/assetweave_app/test/media_workbench_test.dart` | preserves a revision conflict draft until discard or adopt | green |
| Save intact originals through native dialogs | Save exact originals independent of renderability | `apps/assetweave_app/test/media_save_test.dart` | saves intact unpreviewable originals and ordered sequence names | green |
| Save intact originals through native dialogs | Refuse a sequence before writing any file | `apps/assetweave_app/test/media_save_test.dart` | refuses invalid colliding or occupied sequence targets before writing | green |
| Save intact originals through native dialogs | Replace one file only after native confirmation | `apps/assetweave_app/test/media_save_test.dart` | replaces only a confirmed file and preserves it on pre-promotion failure | green |
| Save intact originals through native dialogs | Refuse a destination inside the library | `apps/assetweave_app/test/media_save_test.dart` | refuses a destination inside the library including an alias | green |
| Save intact originals through native dialogs | Report partial publication without deleting completed files | `apps/assetweave_app/test/media_save_test.dart` | keeps completed sequence files after a late collision | green |
| Save intact originals through native dialogs | Cancel or encounter damaged preserved media | `apps/assetweave_app/test/media_save_test.dart` | writes nothing on cancellation or verified content loss | green |
| Serve catalog tools over stdio | Initialize and discover the three original tools | `apps/assetweave_mcp/test/stdio_test.dart` | advertises catalog capture and media tools with strict schemas | green |
| Serve catalog tools over stdio | Discover the six added catalog mutations | `apps/assetweave_mcp/test/stdio_test.dart` | advertises catalog capture and media tools with strict schemas | green |
| Serve catalog tools over stdio | Client offers an older protocol | `apps/assetweave_mcp/test/stdio_test.dart` | negotiates a supported protocol above the floor | green |
| Finish requests before closing stdio | Client closes stdin right after requests | `apps/assetweave_mcp/test/stdio_test.dart` | drains complete requests and discards the unfinished frame at EOF | green |
| Finish requests before closing stdio | Client leaves an unfinished frame | `apps/assetweave_mcp/test/stdio_test.dart` | drains complete requests and discards the unfinished frame at EOF | green |
| Finish requests before closing stdio | Client closes stdin during capture | `apps/assetweave_mcp/test/stdio_test.dart` | drains a capture reply after client EOF | green |
| Finish requests before closing stdio | Exit while a source reader is still closing | `apps/assetweave_mcp/test/stdio_test.dart` | exits at EOF while a stalled native read is still closing | green |
| Finish requests before closing stdio | Client closes stdin with an accepted resource read | `apps/assetweave_mcp/test/stdio_test.dart` | drains a held resource response after client EOF | green |
| Register strict tool contracts | List schemas and annotations | `apps/assetweave_mcp/test/stdio_test.dart` | advertises catalog capture and media tools with strict schemas | green |
| Register strict tool contracts | Reject invalid tool arguments without a write | `apps/assetweave_mcp/test/stdio_test.dart` | rejects invalid arguments without writing | green |
| Read catalogs, provenance, and effective lineage over MCP | Read records and lists across an explicit project scope | `apps/assetweave_mcp/test/stdio_test.dart` | reads scoped catalogs with explicit IDs and returns hidden placements | green |
| Read catalogs, provenance, and effective lineage over MCP | Read and correct an assertion without changing capture or lineage | `apps/assetweave_mcp/test/stdio_test.dart` | reads input evidence and records an audited correction | green |
| Read catalogs, provenance, and effective lineage over MCP | Reject an invalid page or stale assertion write | `apps/assetweave_mcp/test/stdio_test.dart` | rejects wrong-scope pages and stale corrections without writes | green |
| Read exact originals and bounded display previews over MCP | Describe and read byte-exact image data | `apps/assetweave_mcp/test/stdio_test.dart` | reads exact originals and bounded previews in tool and resource forms | green |
| Read exact originals and bounded display previews over MCP | Preserve precedence and original access for unavailable previews | `apps/assetweave_mcp/test/stdio_test.dart` | checks preview existence eligibility and size in order | green |
| Read exact originals and bounded display previews over MCP | Report the decoded limit details in media descriptions | `apps/assetweave_mcp/test/stdio_test.dart` | reports path-free decode-limit details and dimensions | green |
| Limit original response memory on stdio | Accept another original after the prior response flushes | `apps/assetweave_mcp/test/stdio_test.dart` | permits one original across tools and resources through output flush | green |
| Limit original response memory on stdio | Refuse a second original while stdout has not drained | `apps/assetweave_mcp/test/stdio_test.dart` | refuses a second original while stdout has not drained | green |
| Discover templates and read original and preview resources | Read the two resource forms | `apps/assetweave_mcp/test/stdio_test.dart` | reads exact originals and bounded previews in tool and resource forms | green |
| Discover templates and read original and preview resources | Return resource refusal or unavailability in the proper channel | `apps/assetweave_mcp/test/stdio_test.dart` | separates JSON-RPC resource errors from unavailable previews | green |

## 1. Candidate and input facts

- [x] 1.1 Verify A2 in a temporary library by capturing repeated inputs in a known order, reopening, and reading the edge insertion order. Add failing tests for the slot count and desktop page scenarios and for reading duplicate inputs in capture order after content loss. Record the red results from `candidates_test.dart` and the ordered-input case in `provenance_test.dart`.
- [x] 1.2 Implement indexed slot counts and newest-first pages, joined candidate facts, and the bounded desktop input read. Keep MCP catalog and lineage ordering unchanged. Record C7 in `CaptureLineage` and confirm C8 in the catalog delta. Run those two test files' affected cases and existing candidate and capture callers.

The new tests initially failed to load because the desktop page, counts, and input facts reads did not exist. Candidate, provenance, and capture recovery tests passed after implementation (32 tests). The repeated-input case reopened the library after removing preserved bytes and still found each edge in capture order.

## 2. Bounded media reads

- [x] 2.1 Verify A1 with the pinned decoder and checked-in fixtures. Add failing format, bounds, decoded still, integrity and worker tests in `media_test.dart` and `media_pool_test.dart`. Use manual worker and clock events for timing, and port the M3 fixture cases in design Flow 9. Record the red results.
- [x] 2.2 Implement the strict header and pixel validation, bounded verification and decode isolates, digest cache, describe, thumbnail, exact preview and current-member display read. Carry C1–C4 and C9. Run `media_test.dart`, `media_pool_test.dart`, and existing capture original/content-store checks. Update DESIGN §§6 and 14, its media fixture and test appendices, and the ROADMAP M3 criterion and MED rows as listed in design.md.

The new tests initially failed to load without the media API and queues. The PNG stream test then showed that the native decoder accepted a truncated zlib trailer and trailing bytes. The strict pass rejects both. With `image` 4.13.1, the offset GIF test shows frame 1 on a transparent canvas, and the later-frame fixture is refused. Media, pool, content store and provenance tests passed (54 tests); fatal-info analysis passed.

## 3. Catalog and media over stdio

- [x] 3.1 Check A3 at the SDK boundary with a real client and an event-gated writer. Add failing `stdio_test.dart` cases for the new tool and resource shapes, read precedence, cap, shared original slot and EOF. Keep unaffected existing tests and record the red results for changed behavior.
- [x] 3.2 Register the twelve operations and two templates. Provide one original slot across both paths through stdout flush, one base64 copy in the original tool result, and shared EOF drain. Carry C10 and update DESIGN §18. Run the new stdio cases and the existing discovery, protocol and EOF cases named above.
- [x] 3.3 [evidence] Measure peak resident memory for a real MCP client reading an exact-at-cap original. Record the original size, output shape, peak working set and method, without making time or memory measurements test gates → evidence/original-response-memory.md.

Discovery initially omitted resources, catalog reads failed, and the EOF fixture could not pass a gated stream or writer. After implementation, the 16 mapped and inherited stdio cases passed. A separate red case showed that an original notification could keep admission forever; it now has no slot to hold. The seven affected framing, resource and original cases passed again after that fix. Fatal-info analysis passed.

## 4. Desktop grid and viewer

- [x] 4.1 Add failing cases for candidate paging, coalesced refresh, scroll anchoring, counts, lazy thumbnails, focus and zoom math, verified rendering, targeted re-verification, hide/undo and viewer navigation in `media_workbench_test.dart`. Record the red outcomes with event-gated queries and the widget clock.
- [x] 4.2 Wire typed host calls and render the approved slot grid and viewer with keyboard, focus, errors and capture integration. Verify C2–C4 at the app adapter, then run the mapped cases and the affected `core_host_test.dart`, `capture_workbench_test.dart`, and `workbench_test.dart` cases.

The desktop tests first failed to compile because the media commands, session, and stage did not exist. The widget test then caught a grid click that failed to move focus, and the capture regression caught a shutdown delay before marking the capture as closing. The affected app tests passed (62 tests), as did the core candidate and paging tests (23 tests).

## 5. Facts, placement and saving

- [x] 5.1 Add failing facts, placement, correction, and made-from cases in `media_workbench_test.dart` and Windows output cases in `media_save_test.dart`. Record the red outcomes; test save collisions in temporary directories and use event barriers for races.
- [x] 5.2 Implement Facts and Placement, navigation to made-from artwork, in-memory correction and conflict, and native original saving. Carry C5–C6. Run the mapped facts and save cases, plus existing desktop picker and close tests that exercise the shared runner channel.

The facts and save tests first surfaced missing correction and output APIs. The Windows tests inject a competing entry just before publication and check that it stays intact. The affected workbench, save, picker and close tests passed (59 tests). Fatal-info app analysis passed, and the Debug Windows runner built with the native dialog handlers.

## 6. Windows integration

- [x] 6.1 Verify the real Windows workbench and MCP capture flow on a temporary library, with dark/light and compact/regular viewer layouts, a native save, and exact original bytes after source deletion. Run strict OpenSpec validation plus targeted Dart analysis and format checks. Leave the owner's M3 real artwork workflow for milestone close.

The Windows Debug runner showed the sequence's second file in the dark 1440 × 900 layout and the GIF's first frame and three-frame count in the light 1024 × 700 layout. The first run exposed a clipped made-from row and Zoom out doing nothing at Fit 303×. After rebuilding, the row fit and Zoom out stepped to 32×. A real stdio client captured all three artworks, deleted the sources and read all originals back exactly. The Windows folder picker saved both sequence members under their captured names; both SHA-256 digests matched the source fixtures. The 28 focused tests, fatal-info analysis, formatting and strict OpenSpec validation passed.

## Workflow follow-up

- Run Claude pre-ship review, open the PR as KintsugiBot, and request Codex and KintsugiReview as sh1ny. Watch the code head through checks and both reviews. Check current main for migration conflicts, archive on the PR branch, and leave the merge to the owner.
