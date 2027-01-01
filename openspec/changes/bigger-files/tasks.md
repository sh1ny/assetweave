# Build full-size artwork support

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| artwork-capture → Bound and verify the file copy | Preserve exact bytes at an allowed size | `packages/assetweave_core/test/capture_test.dart` | enforces the inclusive member and aggregate byte limits | green |
| artwork-capture → Bound and verify the file copy | Refuse oversized metadata | `packages/assetweave_core/test/capture_test.dart` | refuses oversized combined metadata without opening files | green |
| artwork-capture → Bound and verify the file copy | Refuse a missing, empty, non-file, oversized or stalled source | `packages/assetweave_core/test/capture_test.dart` | reports source limits, unavailable files and deadline by ordinal | green |
| artwork-capture → Bound and verify the file copy | Detect a change between passes | `packages/assetweave_core/test/capture_test.dart` | rejects a same-size edit or overrun between the two file passes | green |
| artwork-capture → Bound and verify the file copy | Do not blame a source for a staging error | `packages/assetweave_core/test/capture_sources_test.dart` | stage-side failure is not a source failure | green |
| artwork-capture → Check available space before staging new artwork | Have just enough space | `packages/assetweave_core/test/capture_test.dart` | Large files: Have just enough space | green |
| artwork-capture → Check available space before staging new artwork | Retry without space for another copy | `packages/assetweave_core/test/capture_recovery_test.dart` | Large files: recover without a new copy | green |
| content-store → Exclusively stage content by artifact | Stage two artifacts with equal bytes | `packages/assetweave_core/test/content_store_test.dart` | stages equal bytes separately and records ordered digests | green |
| content-store → Exclusively stage content by artifact | Existing staging is evidence | `packages/assetweave_core/test/content_store_test.dart` | refuses to overwrite an existing stage, member or manifest | green |
| content-store → Exclusively stage content by artifact | Remove just this interrupted copy | `packages/assetweave_core/test/content_store_test.dart` | Large files: discard only the current unpublished stage | green |
| content-store → Exclusively stage content by artifact | Leave evidence when removal fails | `packages/assetweave_core/test/capture_recovery_test.dart` | Large files: preserve leftovers and retry with a fresh stage | green |
| artwork-capture → Check available space before staging new artwork | Refuse before copying | `packages/assetweave_core/test/capture_test.dart` | Large files: Refuse before copying | green |
| artwork-capture → Check available space before staging new artwork | Continue when Windows gives no free space | `apps/assetweave_mcp/test/stdio_test.dart` | Large files: continue when free space is unknown | green |
| artwork-capture → Check available space before staging new artwork | Lose free space after the check | `packages/assetweave_core/test/capture_recovery_test.dart` | Large files: Lose free space after the check | green |
| artwork-media → Bound decode work and report the limit | Accept an image at the size boundary | `packages/assetweave_core/test/media_test.dart` | enforces the inclusive axis and frame pixel caps | green |
| artwork-media → Bound decode work and report the limit | Distinguish size, frames and aggregate limits | `packages/assetweave_core/test/media_test.dart` | exposes each structural limit and known dimensions | green |
| artwork-media → Bound decode work and report the limit | Charge the GIF logical screen for every encoded frame | `packages/assetweave_core/test/media_test.dart` | charges every GIF frame at logical screen size | green |
| artwork-media → Bound decode work and report the limit | Refuse busy work without freeing a live decode slot | `packages/assetweave_core/test/media_pool_test.dart` | cancels expired work and keeps the permit until exit | green |
| artwork-media → Bound decode work and report the limit | Refuse verification work before reading files | `packages/assetweave_core/test/media_pool_test.dart` | refuses verification saturation without opening artwork | green |
| artwork-media → Bound decode work and report the limit | Display a full-size still and bound the next member | `packages/assetweave_core/test/media_test.dart` | Large files: Display a full-size still and bound the next member | green |
| artwork-media → Describe the verified artwork in captured order | Describe every member of a bounded sequence | `packages/assetweave_core/test/media_test.dart` | describes a bounded sequence in capture order | green |
| artwork-media → Describe the verified artwork in captured order | Do not bypass the budget after a predecessor times out | `packages/assetweave_core/test/media_pool_test.dart` | keeps later eligibility busy after an unresolved predecessor | green |
| artwork-media → Describe the verified artwork in captured order | Refuse all member previews after full verification fails | `packages/assetweave_core/test/media_test.dart` | stored damage overrides cached decode and refuses all described previews | green |
| artwork-media → Describe the verified artwork in captured order | Distinguish ordinal-zero GIF timing without returning timings | `packages/assetweave_core/test/media_test.dart` | reports timing availability only for eligible GIF ordinal zero | green |
| artwork-media → Bound model work in either process | Read a fully animated character | `packages/assetweave_core/test/glb_facts_test.dart` | GLB: Read a fully animated character | green |
| artwork-media → Bound model work in either process | Accept the boundary and explain excess | `packages/assetweave_core/test/glb_facts_test.dart` | GLB: Accept the boundary and explain excess | green |
| artwork-media → Bound model work in either process | Stop repeated work | `packages/assetweave_core/test/glb_facts_test.dart` | GLB: Stop repeated work | green |
| artwork-media → Limit texture expansion before drawing | Admit ten 4K textures | `packages/assetweave_core/test/glb_budget_test.dart` | Large files: Admit ten 4K textures | green |
| artwork-media → Limit texture expansion before drawing | Refuse before graphics allocation | `packages/assetweave_core/test/glb_budget_test.dart` | Large files: Refuse before graphics allocation | green |
| artwork-media → Limit texture expansion before drawing | Refuse repeated encoded pictures | `packages/assetweave_core/test/glb_budget_test.dart` | Large files: Refuse repeated encoded pictures | green |
| desktop-workbench → Show library size and remaining room | Check a batch | `apps/assetweave_app/test/capture_workbench_test.dart` | Large files: Check a batch | green |
| desktop-workbench → Show library size and remaining room | Show a known shortage | `apps/assetweave_app/test/capture_workbench_test.dart` | Large files: block only known shortages | green |
| desktop-workbench → Show library size and remaining room | Allow a save with incomplete size information | `apps/assetweave_app/test/capture_workbench_test.dart` | Large files: notice without disabling save | green |
| desktop-workbench → Show library size and remaining room | Refresh the library size | `apps/assetweave_app/test/capture_workbench_test.dart` | Large files: count after app and agent captures | green |
| desktop-workbench → Show library size and remaining room | Retry after the drive fills | `apps/assetweave_app/test/capture_workbench_test.dart` | Large files: Retry after the drive fills | green |
| desktop-workbench → Save large originals without loading them into the window | Save at the limit | `apps/assetweave_app/test/media_save_test.dart` | Large files: Save at the limit | green |
| desktop-workbench → Save large originals without loading them into the window | Fail after writing starts | `apps/assetweave_app/test/media_save_test.dart` | Large files: Fail after writing starts | green |
| game-artwork-export → Preserve modifications in the game folder | Block an edit and authorize a retry | `packages/assetweave_core/test/export_test.dart` | blocks edited bytes and rechecks overwrite authority | green |
| game-artwork-export → Preserve modifications in the game folder | Read a preview without adopting the game file | `apps/assetweave_app/test/export_host_test.dart` | reads blocked bytes through the app isolate without catalog writes | green |
| game-artwork-export → Preserve modifications in the game folder | Refuse stale preview consent | `packages/assetweave_core/test/export_test.dart` | does not replace a second edit using a stale preview | green |
| game-artwork-export → Preserve modifications in the game folder | Preserve the file actually displaced by a competing rename | `packages/assetweave_core/test/export_process_test.dart` | preserves a competing rename at the native call boundary | green |
| game-artwork-export → Preserve modifications in the game folder | Clear while game files are edited | `packages/assetweave_core/test/export_test.dart` | keeps edited files under both clear policies | green |
| game-artwork-export → Preserve modifications in the game folder | Reuse an unchanged kept file | `packages/assetweave_core/test/export_test.dart` | uses kept owned hashes when selecting again | green |
| game-artwork-export → Preserve modifications in the game folder | Do not grant blind overwrite consent | `apps/assetweave_app/test/export_host_test.dart` | Large files: Do not grant blind overwrite consent | green |
| game-artwork-export → Transfer large selections with bounded memory | Replace an unmodified large selection | `packages/assetweave_core/test/export_test.dart` | Large files: Replace an unmodified large selection | green |
| game-artwork-export → Transfer large selections with bounded memory | Stop a failed write | `packages/assetweave_core/test/export_test.dart` | Large files: Stop a failed write | green |
| library-storage → Preserve art when allowing larger files | Upgrade a populated library | `packages/assetweave_core/test/capture_schema_test.dart` | Large files: Upgrade a populated library | green |
| library-storage → Preserve art when allowing larger files | Protect both versions | `packages/assetweave_core/test/coordination_test.dart` | Large files: Protect both versions | green |
| mcp-stdio → Read exact originals and bounded display previews over MCP | Describe and read byte-exact image data | `apps/assetweave_mcp/test/stdio_test.dart` | reads exact originals and bounded previews in tool and resource forms | green |
| mcp-stdio → Read exact originals and bounded display previews over MCP | Preserve precedence and original access for unavailable previews | `apps/assetweave_mcp/test/stdio_test.dart` | checks preview existence eligibility and size in order | green |
| mcp-stdio → Read exact originals and bounded display previews over MCP | Report the decoded limit details in media descriptions | `apps/assetweave_mcp/test/stdio_test.dart` | reports path-free decode-limit details and dimensions | green |
| mcp-stdio → Read exact originals and bounded display previews over MCP | Return facts instead of a large payload | `apps/assetweave_mcp/test/stdio_test.dart` | Large files: Return facts instead of a large payload | green |
| mcp-stdio → Discover templates and read original and preview resources | Read the two resource forms | `apps/assetweave_mcp/test/stdio_test.dart` | reads exact originals and bounded previews in tool and resource forms | green |
| mcp-stdio → Discover templates and read original and preview resources | Return resource refusal or unavailability in the proper channel | `apps/assetweave_mcp/test/stdio_test.dart` | separates JSON-RPC resource errors from unavailable previews | green |

## Build conditions

The owner approved the plan, build and binding Opus drawing at `docs/design/bigger-files/` (`eb860deb43`, answers A, A and A) on 2027-01-01. A fresh worker builds on medium effort. Stop for the owner on design drift or any pause over one second. No local builds, tests, analysis, golden captures or timing runs. Use Windows CI on pull requests and main. Open a draft PR with the first failing test. Use generated fixtures only, never private files, names or screenshots. Never ship large fixtures or put them in Git.

For each group, push the failing assertions before implementation. Link the intended failure and passing runs in the draft. Change red rows to green only after CI passes. Rerun carried green rows with their group. Use event barriers, injected clocks through every layer, and confirmed worker exit. A real timeout only guards a hung test. Record speed separately. A slow runner must never turn a correctness test red. No retries for green. Tests read self-contained fixtures or shipped inputs, never prose. Commit by group apart from the red proof commits.

## 1. Prove the Windows release before building the rest

- [x] 1.1 Verify A3 against main's lockfile, licences, library APIs and advisories. Record versions and any PR 42 overlap in the draft. Stop if a necessary API is missing.
- [x] 1.2 Open the draft with red CI for the storage, file boundary, PNG, sequence and texture rows in this group. Generate D4 inputs at runtime in the release check. Verify the old release refuses the intended limits, not a bad fixture. Include valid 2049-square PNGs and a sixth distinct sequence member. Keep the 512-joint smoke case.
- [x] 1.3 Add migration 0008 and the shared member limit. Verify C1 in the library-storage delta and run both storage rows, versions 1–7, fresh creation, SQL boundaries, keys, triggers, replay, rollback, migration races and older program refusal. Run the exact-size capture row with one full member and a split total, plus one byte over each. Update DESIGN limits and put backup, close and upgrade instructions in the distribution notes before first launch.
- [x] 1.4 Implement only D4's picture and model checks and limits. Separate GIF and PNG frame caps. Verify C5 in the texture requirement and run every artwork-media row. Exercise repeated encoded views, truncated chunks, bad CRC, excessive inflation, many IDAT chunks, malformed later GIF frames and late workers. Update the old rejection fixtures in media, pool, game-size, compare and stdio tests. Check new boundaries and unchanged reasons in CI. Update DESIGN media guidance.
- [x] 1.5 Verify A1 and A2 on generated inputs through the extracted release. Extend `model_smoke.dart`, `model_proof.dart` and `tool/release.dart` to use the production reads in D4. Confirm a real painted model, full picture, thumbnail and 1:1, not just admission. Capture separate timings, longest gap, event delay, memory peaks and repeated-close results from Risks. Keep real deadline outcomes in the report, not timing assertions. Link CI measurements before any other build work. Stop for owner judgment on any D4 stop condition. CI cannot waive the one-second owner-PC limit.

## 2. Bound agent replies and edited-file previews

- [x] 2.1 Show red CI for the large original and blind overwrite rows. Cover the inline limit and one byte over on both routes, slow stdout, concurrent reads, missing ordinal, damaged sibling and path privacy. Check refusal before whole-file allocation with counted reads.
- [x] 2.2 Implement D3's verified metadata response, discovery text and preview advice. Verify C3 in the MCP delta and run all MCP rows plus the shared flush-slot tests. Update the byte-read instructions and check a real console exchange.
- [x] 2.3 Separate modified preview bytes from streamed hash limits. Verify C4 in the export delta. Run all Preserve modifications rows, including a changed game file over the byte limit, an oversized raster and stale consent. Check current dialog wording and document the unchanged restriction.

## 3. Finish streaming file transfers

- [x] 3.1 Add boundary tests for both Save original as rows and both transfer rows. Show in CI that the current save returns a whole file to the window. Measure the largest buffer and the number of chunks in flight. Record passing export cases as regression coverage.
- [x] 3.2 Replace the whole-member save command with D3's temporary-file transfer. Verify bytes on disk, fixed chunks, final digest failure, collisions, links, cancellation, retained prior targets and exact partial sequence counts through the desktop host.
- [x] 3.3 Verify app and agent exports at the member and split total limits. Run the mapped export tests with a changed final chunk and simulated disk full. Confirm selection, retry journal and previous files survive. Update export and save guidance.

## 4. Check room and preserve interrupted work

- [x] 4.1 Show red CI for the new space and stage rules through desktop and console. Inject exact space, one byte short, quota, unavailable probe, competing saves, full drive at marker, member, manifest, flush, rename or registration, and failed removal. Never fill a runner's real drive.
- [x] 4.2 Implement D2's shared probe after hashing. Verify C2 in the capture delta. Check exact file bytes with no margin and with or without progress observers. An unavailable probe must allow both app and agent saves. Run the preflight, invalid input, changed source and stall rows.
- [x] 4.3 Preserve path-free full-drive and quota errors through storage and registration. Verify C6 in the content-store delta. Run all stage rows. Confirm safe removal only before rename, no change to sources, prior or concurrent stages or published art, and retained evidence if removal fails. Confirm other errors keep incomplete staging.
- [x] 4.4 Run recovery rows for a fresh stage after failed removal, a same-ID retry when space is short, an orphan whose registration fills SQLite again, and successful registration without recopying or duplicate receipts. Check agent errors and update capture, store and recovery guidance.

## 5. Show disk use and the revised limits

- [x] 5.1 Show red CI for all five disk readout scenarios and approved A states. Cover the 400 ms recount delay, failed counts with and without a previous value, stale probes, links, hidden files, an orphan, staging, an agent capture and separate-batch progress.
- [x] 5.2 Implement D2's status and action bars. Verify all refresh triggers, one-decimal units and rounding, "Needs at least", unknown space with capture on, known shortage with both actions off, Try again without a new copy while short, and exact saved counts and names through the real app host.
- [x] 5.3 Apply the approved Opus drawing and exact existing-layout copy. Run widget, keyboard, semantics, light, dark and compact checks. Verify alignment, no clipping, accessible status and all displayed values against the shared limits. Update current user help and current ROADMAP limit references, not historical parity notes or accepted ADRs.
- [x] 5.4 Produce CI side-by-sides for every changed screen and state at matching size, theme and comparable data, planned left and built right. Include capture, validation, disk states and viewer refusals. Link them in the draft before the owner walk and before ready. Fix differences or list each for owner approval. Do not commit CI pictures.

## 6. Check the integrated draft

- [ ] 6.1 Verify the final CI ZIP offline. Repeat the group 1 measurements with simultaneous loads, four-column comparison and a changed file. Link release, analysis, test, review and visual evidence. Confirm the current commit passed and that no private material entered public artifacts.
- [ ] 6.2 Prepare one private 15-minute sitting in advance at a time the owner picks. Use the CI ZIP, one launch script and an isolated, prefilled test library. Number the real examples, include a generated maximum model and arrange automatic local memory and frame-gap recording. Check hashes, export destinations and library isolation before handing it over. No writes to the original folders or daily library.
- [ ] 6.3 [user] In one sitting, check 01 for detail on the pistol and 02 for seams in the rifle texture. Check 03 for sharpness at 1:1 and 04 for a legible thumbnail. Try moving the view while 05, the generated model, opens. Allow two minutes per file, then five minutes for the disk warning and listed visual differences. Decide whether the result is acceptable. Stop at 15 minutes. A measured gap above one second needs an explicit owner decision.

## Size estimate

22 tasks in six groups. Seven modified capabilities, none new. Allow 140 KB handwritten product and CI changes, 160 KB tests, 0 KB generated code, 90 KB planning files, 80 KB design and user documentation and 40 KB diff overhead. Total 510 KB, about 160,000 pre-ship prompt tokens. The drawing contributes about 60 KB of review diff including binary markers. Its 70 screenshots occupy about 6.1 MiB on disk. No split at this size. Stop at 1.5 times the estimate or a plan limit. If needed, propose disk visibility and preflight first, then larger PNG previews, then larger members with model, transfer and agent protections. Each PR must leave main usable.

## Workflow follow-up

- Use a different model family for code review at medium effort, at most three rounds or the configured stop if earlier. Check fixes only after round one. Include scope, threats, exclusions, library and simplicity rules, CI pairs and the visual differences. Escalate unresolved blockers. No worker waivers.
- Fence GitHub operations as KintsugiBot. Post Codex and KintsugiReview requests as `sh1ny` with separate process-scoped identity checks. Never switch accounts. Address required reviews. Archive on the branch after verification and owner checks, before reporting ready. Only the owner merges.
