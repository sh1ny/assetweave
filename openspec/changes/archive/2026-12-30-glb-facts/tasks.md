# Tasks

## Test map

A rows run in `packages/assetweave_core/test/`, M rows in `apps/assetweave_mcp/test/` and U rows in `apps/assetweave_app/test/`. The green rows carry existing image and navigation coverage. New model behaviour starts red.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| A1 Inspect preserved models without previewing them | Describe an old opaque capture | `glb_facts_test.dart` | GLB: Describe an old opaque capture | green |
| A2 Inspect preserved models without previewing them | Keep existing image and non-model behaviour | `glb_facts_test.dart` | GLB: Keep existing image and non-model behaviour | green |
| A3 Inspect preserved models without previewing them | Distinguish invalid data from lost content | `glb_facts_test.dart` | GLB: Distinguish invalid data from lost content | green |
| A4 Bound model work in either process | Read a fully animated character | `glb_facts_test.dart` | GLB: Read a fully animated character | green |
| A5 Bound model work in either process | Accept the boundary and explain excess | `glb_facts_test.dart` | GLB: Accept the boundary and explain excess | green |
| A6 Bound model work in either process | Stop repeated work | `glb_facts_test.dart` | GLB: Stop repeated work | green |
| A7 Count the selected scene and inspect file resources | Count instances, not index entries or unused meshes | `glb_facts_test.dart` | GLB: Count instances, not index entries or unused meshes | green |
| A8 Count the selected scene and inspect file resources | Check rest pose and weights | `glb_facts_test.dart` | GLB: Check rest pose and weights | green |
| A9 Count the selected scene and inspect file resources | Size WebP textures without decoding them | `glb_facts_test.dart` | GLB: Size WebP textures without decoding them | green |
| A10 Count the selected scene and inspect file resources | Measure quantized positions | `glb_facts_test.dart` | GLB: Measure quantized positions | green |
| A11 Count the selected scene and inspect file resources | Never substitute a guess for missing data | `glb_facts_test.dart` | GLB: Never substitute a guess for missing data | green |
| A12 Explain likely Unreal import problems by kind | Group names without changing totals | `glb_facts_test.dart` | GLB: Group names without changing totals | green |
| A13 Explain likely Unreal import problems by kind | Follow the artwork owner | `glb_facts_test.dart` | GLB: Follow the artwork owner | green |
| A14 Explain likely Unreal import problems by kind | Distinguish optional anisotropy from a requirement | `glb_facts_test.dart` and M4 | only optional anisotropy is excluded from grouped examples | green |
| M1 Return model facts with media descriptions | Describe a model owned by a Godot project | `stdio_test.dart` | GLB: Describe a model owned by a Godot project | green |
| M2 Return model facts with media descriptions | Report refusal without changing the tool error contract | `stdio_test.dart` | GLB: Report refusal without changing the tool error contract | green |
| M3 Return model facts with media descriptions | Do not certify unchecked bytes | `stdio_test.dart` | GLB: Do not certify unchecked bytes | green |
| M4 Return model facts with media descriptions | Describe anisotropy without an optional warning | `stdio_test.dart` | GLB: Describe anisotropy without an optional warning | green |
| U1 Load images only when visible and show why previews fail | Display a sprite crisply in a larger tile | `media_workbench_test.dart` | loads visible tiles with resized pixels and member counts | green |
| U2 Load images only when visible and show why previews fail | Distinguish a busy preview from a damaged stored copy | `media_workbench_test.dart` | keeps original access when busy but refuses a damaged stored copy | green |
| U3 Load images only when visible and show why previews fail | Scrolling away does not start offscreen work | `media_workbench_test.dart` | fences offscreen thumbnail work and late results | green |
| U4 Open and navigate scoped artwork without changing decisions | Open a candidate and return to it | `media_workbench_test.dart` | restores grid candidate focus and scroll after viewer navigation | green |
| U5 Open and navigate scoped artwork without changing decisions | Inspect a hidden input from another project | `media_workbench_test.dart` | follows a hidden cross-project input and restores its origin | green |
| U6 Open and navigate scoped artwork without changing decisions | Validate the serialized navigation state | `media_workbench_test.dart` | round-trips valid media navigation and discards invalid keys | green |
| U7 Fit, zoom and pan the still viewer | Fit a sprite and pan a zoomed image | `media_workbench_test.dart` | keeps whole-pixel zoom and clamps pointer and keyboard pan | green |
| U8 Fit, zoom and pan the still viewer | Shrink a large image and return to one-to-one | `media_workbench_test.dart` | smooths fractional Fit and restores exact one-to-one scale | green |
| U9 Fit, zoom and pan the still viewer | Show GIFs as stills and step through sequence files | `media_workbench_test.dart` | shows a GIF still and steps through sequence members without playback | green |
| U10 Show artwork pictures on the asset page | Show pictures for the visible tiles | `overview_artwork_workbench_test.dart` | loads pictures only for artwork tiles in view | green |
| U11 Show artwork pictures on the asset page | Tell loading, damaged and unsupported artwork apart | `overview_artwork_workbench_test.dart` | gives loading, damaged, unsupported and busy tiles their own look | green |
| U12 Show artwork pictures on the asset page | Keep the grid in place when an agent captures artwork | `overview_artwork_workbench_test.dart` | keeps artwork tiles in place when an agent captures more | green |
| U13 Open artwork from the asset page | Open artwork without a slot and return | `overview_artwork_workbench_test.dart` | opens artwork without a slot and returns to its tile without a write | green |
| U14 Open artwork from the asset page | Open artwork by keyboard | `overview_artwork_workbench_test.dart` | moves through the artwork grid by keyboard and opens a tile | green |
| U15 Open artwork from the asset page | Leave the asset while its viewer is open | `overview_artwork_workbench_test.dart` | closes the artwork viewer when another page opens | green |
| U16 Open artwork from the asset page | Refresh the open artwork after an outside change | `overview_artwork_workbench_test.dart` | refreshes the open artwork and returns to its moved tile | green |
| U17 Open artwork from the asset page | Return when the opened tile is no longer loaded | `overview_artwork_workbench_test.dart` | keeps the scroll position when the opened tile is no longer loaded | green |
| U18 Show a model instead of an image placeholder | Show the same model at different sizes | `model_facts_workbench_test.dart` | GLB: Show the same model at different sizes | green |
| U19 Show a model instead of an image placeholder | Do not start a hidden read | `model_facts_workbench_test.dart` | GLB: Do not start a hidden read | green |
| U20 Inspect a model in place | Read and expand the sheet | `model_facts_workbench_test.dart` | GLB: Read and expand the sheet | green |
| U21 Inspect a model in place | Navigate without image controls | `model_facts_workbench_test.dart` | GLB: Navigate without image controls | green |
| U22 Inspect a model in place | Distinguish slow, unsupported and damaged files | `model_facts_workbench_test.dart` | GLB: Distinguish slow, unsupported and damaged files | green |
| U23 Inspect a model in place | Explain the anisotropy declaration | `model_facts_workbench_test.dart` | anisotropy in tiles and Extensions, required: false / true | green |

## Build conditions

Wait for owner approval of the plan, parser and visible choices. A fresh Astra worker builds at medium effort. Reconcile `model-file-names` on the current base without changing its export policy. Commit by group. Push failing tests separately for CI proof before the corresponding implementation. Keep the draft open while building. Only PRs and main run Windows CI (`.github/workflows/windows.yml:3-6`). Wait for each intended failure before pushing its fix. Record red and green run links in the draft and turn rows green only after CI passes.

Run all tests, analysis, builds and screen captures in GitHub CI only. No local Flutter runs, benchmarks or Unreal. Use small GLBs written by tests or clearly free, credited fixtures in the test tree. Never use private or bought models, their names or pictures, or read prose in tests. Use event barriers and injected deadlines including the one-second tag. Confirm worker exits and closed handles. No sleeps, elapsed-time assertions or retries to get green.

## 1. Capture limits and verified inputs

- [x] 1.1 Verify A2 before choosing the reader implementation. Generate the 8,064-track fixture with short shared times and distinct outputs. In Windows CI check its JSON bytes, key and value count, arrays and capture size against the design. Stop on a mismatch.
- [x] 1.2 Open the draft PR early with A1 to A6 tests against the public description path. Include old opaque files, conflicting image hints, bad GLB chunks, duplicate keys, graph cycles, corrupt originals after success, all cap boundaries, repeated references and gated expiry. Confirm the new facts assertions fail in CI, not compilation or setup.
- [x] 1.3 Carry C1 and C2 into the inspection and bound requirements in the artwork-media delta. Implement the suffix and image priority, verified single read, shared worker admission, envelope and guarded JSON. Check A1 to A3 and A5 to A6 refusal cases and existing media pool tests in CI. Keep ready measurements red until group 2.
- [x] 1.4 Verify in CI that queued cancellation, worker death, saturation and an active timeout never release a live slot early. Check that original, preview and export calls start no model scans.

## 2. Measure the scene

- [x] 2.1 Write A7 to A11 first. Add transformed instances, strip and fan counts, nonuniform parents, offset and interleaved views, invalid indices, normalized weights, repeated joints, zero weights, sparse zero morphs, quantized positions, WebP-only sources, clips and inaccessible streams. Confirm the expected red assertions in CI.
- [x] 2.2 Carry C3 into the scene requirement. Validate ranges and graph ownership before use. Implement ordered placement and primitive counts, exclusion roles and bounded attribute reads. Verify A7 and malformed variants in CI.
- [x] 2.3 Use the reviewed maths package and retain its notices. Implement world bounds, skin and morph rules and influence checks. Verify A8, A10 and the unchecked cases of A11 in CI.
- [x] 2.4 Add material slots, header-only dimensions, clip times, names and declarations. Verify A1 to A11 in CI including A4, with fixed work counts rather than speed gates. Confirm no referenced file or network address is opened.

## 3. Warn and describe

- [x] 3.1 Verify A1 in the design before implementing D5. Compare the six predictions, extension identifiers and name patterns with the approved 5.9 source notes. Stop on missing evidence rather than claiming an import test.
- [x] 3.2 Add A12 and A13 and the compiled-console M1 to M3 cases in `stdio_test.dart`. Exercise each warning kind, grouping, ambiguous names, same digest in two projects, generic links, Godot, output escaping, limits and integrity failures. Capture the intended CI failures for core and console on separate pushes if an earlier step blocks the console.
- [x] 3.3 Carry C4 into the Unreal requirement. Implement grouped warnings and project filtering without changing measurements. Check A12 and A13 in CI, including a link change without another scan.
- [x] 3.4 Carry C5 into the MCP requirement. Add the optional model object to both description result forms and their schema. Keep image playback, errors and URIs intact. Verify M1 to M3 and the existing stdio cases in Windows CI.

## 4. Show the facts

- [x] 4.1 Add U18 to U22 and model variants of U4, U10 and U13. Check focus, semantics, visibility, stale replies, link changes, paging, mixed images and retry states. Confirm the draft run fails on missing model views.
- [x] 4.2 Carry C6 into the model stand-in requirement. Add member hints to the app projections, shared visible scheduling, cube sizes, tags, state messages and seven inspector rows. Verify U18 and U19 in CI including rows, small tiles and dashed frames.
- [x] 4.3 Build the sheet and both viewer scopes. Match the approved bar, spacing, text, lists, expansion, scroll, keyboard behaviour and announcements. Check U20 to U22 and the model variants in CI. Re-run U1 to U17 there for image and navigation regressions.
- [x] 4.4 In Windows CI render the real Flutter screens with synthetic records, Windows fonts and fixed logical windows at device scale one. Capture each approved state and theme at its original size, including compact and wide. In a separate CI step use PowerShell and System.Drawing to join the approved PNG on the left and the built PNG on the right at natural size. Upload the 40 pairs with the pinned artifact action. Check for missing states and mismatched dimensions. Tests never read the design files.

## 5. Check the draft

- [x] 5.1 Check CI analysis, core, Flutter, compiled console and release verification on the same head. Run `openspec validate --all --strict`. Record results and red-run links in the draft.
- [x] 5.2 Inspect every pair before the owner sees the build. Fix each visible difference or list it separately for owner acceptance. Ask for a revised approved mockup before changing the design. Link the CI artifact and difference list in the draft before review or readiness.
- [x] 5.3 Run Specwright pre-ship review with Claude Opus 5.6 at medium, route `claude`, never `omp`. Set `models: {claude: claude-opus-5-6}` and `thinking: {claude: medium}` under `review` only for review. Check receipts, remove exactly those lines and confirm no settings diff. Require the reviewer to inspect the pairs and difference list. Stop after three rounds at most, fixes only after round one. Escalate unresolved blockers, never waive them.

## Workflow follow-up

- Fence GitHub operations as KintsugiBot. Post Codex and KintsugiReview requests as `sh1ny` with a separate process-scoped identity check. Resolve required reviews. Keep the PR draft until owner review of any differences.
- Verify and archive on the branch under the Specwright gates before reporting ready. Only the owner merges. The later Unreal import check in A1 belongs to the owner, outside this build.

## Size estimate

19 tasks in 5 groups, 3 changed specs and no new capability. Estimate 165 KB handwritten product and CI changes, 150 KB tests, no generated code and 75 KB planning files. With the existing 59 KB approved design patch and diff overhead, allow 490 KB and about 145,000 review tokens. The 40 already committed reference PNGs occupy about 3.4 MiB on disk but contribute binary markers to the text diff. CI pairs stay out of Git. Stop and report at 1.5 times the estimate or a plan limit. If a split is needed, ship reader and MCP first, then the desktop UI, each with its own tests and review.
