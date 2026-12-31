# Build the model viewer

## Test map

A rows cover `artwork-media` in `packages/assetweave_core/test/`. U rows cover `desktop-workbench` in `apps/assetweave_app/test/`. Green means unchanged coverage. Rerun it with the group named below.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| A1 Inspect preserved models without previewing them | Describe an old opaque capture | glb_facts_test.dart | GLB: Describe an old opaque capture | green |
| A2 Inspect preserved models without previewing them | Keep existing image and non-model behaviour | glb_facts_test.dart | GLB: Keep existing image and non-model behaviour | green |
| A3 Inspect preserved models without previewing them | Distinguish invalid data from lost content | glb_facts_test.dart | GLB: Distinguish invalid data from lost content | green |
| A4 Open only checked GLB bytes in 3D | Display a captured model offline | glb_display_test.dart | sends the checked buffer without changing description | green |
| A5 Open only checked GLB bytes in 3D | Change the member after inspection | glb_display_test.dart | refuses replacement before read and never reopens a path | green |
| A6 Open only checked GLB bytes in 3D | Reject harmful work before it starts | glb_display_test.dart | rejects bad chunks and expanded work before import | green |
| A7 Open only checked GLB bytes in 3D | Admit the approved character | glb_display_test.dart | accepts shared textures and overlapping clip samples | green |
| U1 Open and navigate scoped artwork without changing decisions | Open a candidate and return to it | media_workbench_test.dart | restores grid candidate focus and scroll after viewer navigation | green |
| U2 Open and navigate scoped artwork without changing decisions | Inspect a hidden input from another project | media_workbench_test.dart | follows a hidden cross-project input and restores its origin | green |
| U3 Open and navigate scoped artwork without changing decisions | Validate the serialized navigation state | media_workbench_test.dart | round-trips valid media navigation and discards invalid keys | green |
| U4 Inspect a model in place | Explain the anisotropy declaration | model_facts_workbench_test.dart | anisotropy in tiles and Extensions, required: false / true | green |
| U5 Inspect a model in place | Read and expand the sheet | model_facts_workbench_test.dart | opens hidden facts and expands lists independently | green |
| U6 Inspect a model in place | Navigate without image controls | model_facts_workbench_test.dart | arrows scroll focused facts instead of turning | green |
| U7 Inspect a model in place | Distinguish slow, unsupported and damaged files | model_facts_workbench_test.dart | keeps verified facts on display failure only | green |
| U8 Open artwork from the asset page | Open artwork without a slot and return | overview_artwork_workbench_test.dart | opens a slotless model and restores its tile | green |
| U9 Open artwork from the asset page | Open artwork by keyboard | overview_artwork_workbench_test.dart | moves through the artwork grid by keyboard and opens a tile | green |
| U10 Open artwork from the asset page | Leave the asset while its viewer is open | overview_artwork_workbench_test.dart | closes the artwork viewer when another page opens | green |
| U11 Open artwork from the asset page | Refresh the open artwork after an outside change | overview_artwork_workbench_test.dart | refreshes the open artwork and returns to its moved tile | green |
| U12 Open artwork from the asset page | Return when the opened tile is no longer loaded | overview_artwork_workbench_test.dart | keeps the scroll position when the opened tile is no longer loaded | green |
| U13 Turn one model beside its facts | Frame the visible geometry | model_stage_test.dart | fits counted placements and scale references | green |
| U14 Turn one model beside its facts | Use the stage without changing a review | model_stage_test.dart | dispatches stage input and skips unsafe modes | green |
| U14a Turn one model beside its facts | Use the stage without changing a review | model_stage_test.dart | restores preferred lines only when every drawn morph mesh is skinned at zero effective rest weights | green |
| U23 Turn one model beside its facts | Draw counted children of an excluded mesh | packages/assetweave_core/test/glb_display_test.dart | uses child order and node indices, not mesh names or filtered parents | green |
| U15 Turn one model beside its facts | Move through pictures and models | model_stage_test.dart | shares backdrop only and resets the camera | green |
| U16 Turn one model beside its facts | Avoid misleading output | model_stage_test.dart | reports failed textures and missing geometry separately | green |
| U17 Turn one model beside its facts | Refuse unsafe coordinates | model_stage_test.dart | rejects zero extent and float overflow | green |
| U18 Keep the page usable when 3D fails | Skip transient candidates | model_open_test.dart | dwells before entry and disposes stale scenes | green |
| U19 Keep the page usable when 3D fails | Wait behind a stale import | model_open_test.dart | waits without timing out the replacement | green |
| U20 Keep the page usable when 3D fails | Retry a reported failure | model_open_test.dart | separates sticky GPU and per-file retries | green |
| U21 Show small sizes in centimetres | Round only after choosing units | model_facts_workbench_test.dart | chooses units before rounding on every surface | green |
| U22 Show small sizes in centimetres | Keep a thin side distinct from zero | model_facts_workbench_test.dart | distinguishes flat thin absent and unknown | green |

## Build conditions

Wait for the owner to settle proposal S2, approve any changed reference, approve the plan and separately authorize the build. Stop on design drift. A fresh Astra worker builds at medium effort. No local tests, analysis, captures, timing or builds. Windows CI runs on PRs and main only. Open a draft early. Push failing tests before each implementation, wait for the intended assertion to fail, then push the fix. Record red and green run links in the draft. Flip rows only after green CI. Commit by group apart from the red proof commits.

Use test-written GLBs or small credited fixtures with a clear free licence. Never use bought or private models, names, screenshots or the owner's local results. Keep those results on the owner's disk. Tests read fixtures or shipped files, never prose. Use one injected clock, event barriers, confirmed cleanup and a generous outer hang guard. No sleeps, timing assertions or retries to get green.

## 1. Prove the linked Windows release before building the page

- [x] 1.1 Verify A1 and A3 first. Open the draft with a failing extracted-release smoke check. After red CI, pin the app dependency and lockfile, set the runner switch and exercise the real adapter with checked generated inputs in the CI release. Prove placement order, paint error capture, line passes on a prop, many-joint skin and coin, picture failures and offline shaders. Exercise the app and 1:1 pictures too. A missing bundle or broken draw is not a no-GPU pass. Record actual backend and proof per claim. Stop for the owner on a failed or unavailable mandatory proof before page work.
- [x] 1.2 Verify A1 packaging in `tool/release.dart --verify` and Windows CI. Check notices, dependency advisories, shader variants, procedural light and clean offline startup. Report compressed ZIP difference from main in MiB and whether a hardware or software frame was drawn. Keep test inputs out of the shipped ZIP.
- [x] 1.3 Verify A2 with generated `guard_v5`, `crate_v4`, near-limit, zero-extent and hostile examples against the design's arithmetic. Check shared slots, repeated decodes, step samples and multiple primitives. Record admission counts in CI. Stop if the approved character cannot fit.
- [x] 1.4 Record approved exceptions in ADR-033 (C6), the architecture index and media section before integrating the importer with user data. Check against ADR-009, 016 and 032, including the desktop-only MED-16 exception and measured stop rule. Do not change image or agent contracts.

## 2. Admit only checked bytes

- [x] 2.1 Write A4–A7 first. Cover same-size substitution, invalid late chunks, timeouts, URI and data references, unused resources, extension source precedence, compressed sizes, graph depth, output accessors and exact caps plus one. Require red CI at the read boundary.
- [x] 2.2 Implement D2 through admitted core verification, the decode worker and app transport. Carry C1 at its spec destination. Assert identical validated bytes, no external access, no renderer on refusal and bounded exits. Pass A1–A7, media pool tests and MCP stdio tests with metre values.
- [x] 2.3 Return ordered placement decisions and rest bounds without enlarging MCP output. Verify duplicate names, instancing refusals, hidden parents with visible children, shared meshes, unknown totals, strips, fans, secondary weights and mismatched order using generated fixtures.

## 3. Own one model and its lifetime

- [x] 3.1 Write U16–U20 first. Show red CI for dwell, delayed notice, a blocked earlier open, timeout before late success, retry, partial failure, device error and leaving then reopening the page. Assert disposal counts and no overlapping imports.
- [x] 3.2 Implement open, camera, display mode and close only. Carry C2, C3 and C5 in the `ModelStage` doc comment. Use the proven release path and one app-level owner. Pass U18–U20, including stale errors, busy and a successful explicit GPU retry.
- [x] 3.3 Apply the placement mask and D3 rest pose. Check initial joints against a distinct bind pose and nonzero morph defaults. Test failed image counts, optional versus required materials, unsupported textures, finite transforms and no-triangle copy. Pass U16–U17 and carry C4 in the stage spec with the nested-placement case. Extend the release proof with an excluded collision parent and two counted children that share a name but have different positions. Open it with its placement mask. Check in the imported scene that both children keep their meshes and positions in file order and that the parent has no mesh. Keep U23 red until this and the mapped core test pass in CI.

## 4. Match the approved viewer and units

- [x] 4.1 Write U5–U8, U13–U15, U14a and U21–U22 first. Replace obsolete facts-only assertions, keeping picture, warning and navigation coverage. Show red CI on the intended states.
- [x] 4.2 Build the stage, figure, head tag, adaptive grid and frame maths. Check 0.6 m, coin, wall, narrow and wide views, zoom bounds, four backdrops, restored materials, eligible modes and no idle turns. Pass U13, U14 and U14a. Make `zeroSkinLines` a mandatory release check. Replace the `zeroPropLines` pixel result with a mandatory check that the checked prop disables Wireframe and Both through the app's rule. Keep U14a red until both pass in CI. Raise both skinned proof fixtures to 512 joints, the admission limit. Check for Wireframe and Both edges at the triangles moved by the last joints, so lines that follow only the first part's bones fail. Stop for the owner if this fails.
- [x] 4.3 Integrate both scopes, bar, menu, footer, keys, review actions, focus, reduced motion, announcements, tags and all cards. Confirm U1–U12 and U15–U20, including hidden warnings, See all facts, Escape order, image shortcuts and a changed open record.
- [x] 4.4 Update shared size formatting. Pass U21–U22 for 0.9996 m, 1 m, zero, positive below 0.05 cm, exactly 0.05 cm, thin metre sides, None and Not checked. Check both grids, inspector, facts and no filmstrip size. Rerun MCP metre assertions.
- [x] 4.5 Extend Windows `model_screens.dart` and `tool/model_pairs.ps1` in CI. Retain unaffected facts screens and replace obsolete viewer references. Produce one native-size pair per approved state, theme and size, planned left and built right. Check all 66 reference names or their owner-approved replacements, and cover new cards. Mark any test surface as such, never as GPU evidence. Review and fix or list every difference before the owner walk and before ready.

## 5. Check the integrated draft

- [ ] 5.1 Check CI analysis, tests, ZIP verification, offline launch and all review pairs. Record phase and memory observations separately from correctness tests. Verify release instrumentation can report the near-limit frame gap and repeated open, failure and close counters without collecting model data.
- [ ] 5.2 [user] At a time you choose, take the single 15-minute walk in design.md using the CI ZIP. Judge live parts, edges, scale, texture appearance and input response, then accept or reject each listed visual difference. No Blender image matching or private uploads.
- [ ] 5.3 Record the owner's result, hardware-only gaps and frame-gap decision in the draft. Stop above the agreed limit or on unresolved differences. Verify all rows green, strict OpenSpec validation and the approved scope before archive.

## Size estimate

18 tasks in 5 groups, 2 modified capabilities and none new. Estimate 160 KB handwritten product and CI changes, 145 KB tests, 10 KB generated lockfile changes and 64 KB planning. With the existing 92 KB design patch and diff overhead, allow 510 KB and about 155,000 pre-ship prompt tokens. The already committed 66 reference images occupy 9.6 MiB on disk but contribute binary markers to the review diff. CI pairs stay out of Git. Stop at 1.5 times the estimate or a plan limit. If needed, propose independently shippable centimetres, then checked 3D with its release proof and page.

## Workflow follow-up

- Code review uses route `claude`, `claude-opus-5-6`, medium effort, never `omp`. Set `review.models.claude` and `review.thinking.claude` temporarily, inspect receipts and restore exactly those settings before committing. At most three rounds, fixes only after the first. Include scope, threat list, exclusions, library and simplicity rules and CI pairs in the review. Escalate unresolved blockers, never waive them.
- Fence GitHub operations as KintsugiBot. Post Codex and KintsugiReview requests as `sh1ny` with separate process-scoped identity checks. Never switch accounts. Address required reviews. Archive on the branch before reporting ready. Only the owner merges.
