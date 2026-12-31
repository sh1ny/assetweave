# One GLB in the Windows viewer

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | New stage between the viewer and Flutter GPU |
| T2 State | Yes | Opening, ready and failure cards (`docs/design/model-viewer/design-note.md:113-138`) |
| T3 Concurrency | Yes | Existing decode worker (`media_runtime.dart:227-235`), new delayed open and late completion |
| T4 Boundaries | Yes | Verified bytes cross into a third-party GLB importer |
| T5 Volume | Yes | A bounded file can describe much larger decoded data |
| T6 Risk | Yes | Hostile counts, external references and native driver failures |

TIER: FULL

## Context

See `proposal.md`. Core paths below start at `packages/assetweave_core/lib/src/media/`, app paths at `apps/assetweave_app/lib/src/media/`. Library paths start at `scene3d` 0.25.0 `lib/src/` unless qualified. The design note, `mockup.html` and 66 screenshots in `docs/design/model-viewer/` at `ff3c70e` bind the build, including copy, type, icons, dimensions, focus and input. Only the owner can amend them.

## Decisions

### D1: Keep the renderer in the app

- **Choice:** Pin `flutter_scene: 0.25.1` in the app alone. Lock the workspace. An app-owned view accepts open (checked input, surface and outcome), camera, display settings and close. Keep all engine types behind it. No timeline, file paths or general scene API.
- **Rejected:** A second process would isolate a fatal driver or importer fault but requires a second Flutter host and frame sharing. A Dart isolate cannot contain a process crash. WebView2 did not finish the memory trial (`docs/model-viewer-test.md:81-86`).
- **Reversal cost:** medium
- **Important:** yes, boundary and native risk
- **Chosen by:** user for library and boundary, agent for in-process risk, pending owner approval

Studied Brandon DeRosier's [Flutter Scene](https://github.com/bdero/flutter_scene) and the throwaway `origin/spike/model-viewer-test:spike/model-viewer-test/app/`, without copying code. The spike's `pubspec.yaml:5-14`, `windows/runner/main.cpp:50` and `lib/main.dart:16,55-72,139-166` establish the SDK pair, runner opt-in, initialization and byte import. Use `DartProject.set_enable_flutter_gpu(true)` before engine creation. This changes the whole engine, including pictures and text. Lazy 3D startup cannot undo a runner startup failure. Test a normal launch and nearest-neighbour pictures before adding the page. If the engine itself fails on supported PCs, stop for the owner rather than claim a Dart card can recover it.

`flutter_scene` supports Windows and Flutter ≥3.47.6, depends on SDK Flutter GPU, `scene`, `scene_core`, `scene3d`, hooks and vector math (`pubspec.yaml:15-52`, `CHANGELOG.md:1-7`). MIT permits commercial distribution with notices (`LICENSE:1-15`). Check the resolved dependency licences, advisories and maintenance status before shipping. The selected release has the specific defects in D3 and D4. No fork, custom shaders or second parser.

Use the SDK's cached impellerc and package build/link hooks (`flutter_scene/hook/build.dart:4-14`, `scene3d/hook/link.dart:6-15`). Preinstall SDK, toolchain and locked packages in CI setup, then build offline with no pub fetch, standalone compiler download or web WGSL/Tint path (`generated_assets/impellerc_pin.dart:38-41`, `fmat/target_shader_bundle.dart:380-385`). Ship generated shader bundles, variants and package assets. Use procedural `EnvironmentMap.studio()` (`material/environment.dart:704-720`), not the spike's EXR. Added light file: 0 MiB. Allow roughly 5–15 MiB compressed for AOT, assets and shaders, an estimate, not a measured delta. Compare extracted manifests and ZIP byte counts against a same-toolchain main build in CI, divide the difference by 1,048,576 and report the actual MiB. Launch from a clean extracted directory without network or developer caches.

### D2: Check the exact input and its cost

- **Choice:** After ready facts, run the display read inside `_runtime.verify` like `describe` (`media_reader.dart:35-60,312-322`), not the unqueued `original` method. Verify the current registration and ordinal zero. On the existing admitted decode worker use `_Document.read` and the complete facts checks on that buffer (`glb.dart:42-54,167-194`). Return only on ready, with the same bytes via ownership transfer, placement indices, child order, bounds and texture slot information. No path reopen. Keep this result out of cached descriptions and MCP.
- **Rejected:** Earlier tile facts cannot attest to later file contents. The spike's accessor guard alone misses unused resources and multiplication of work. Reuse the approved reader and its limits rather than another GLB parser (alternatives in `openspec/changes/archive/2026-12-30-glb-facts/design.md:36-52`).
- **Reversal cost:** medium
- **Important:** yes, untrusted input and visible refusals, pending owner approval for display budgets
- **Chosen by:** agent

Before `Node.fromGlbBytes`, apply the display budgets below to the parsed document, not the abbreviated facts. Check all references, attribute shapes, counts, strides, offsets, index and joint ranges, finite transforms and products before allocation. Include unused meshes, repeated accessors, morph deltas, materials, animation outputs and nested references. Reject sparse or compressed streams without a proven bound, URI buffers, data URIs, embedded lights and unsupported required geometry or material features. Do not fetch any URI. Rejecting external image resolution gives a placeholder instead. Check actual embedded image signatures and dimensions, not MIME or a fallback source. Reject conflicting headers or unbounded expansion before invoking a codec. Never pass a rewritten GLB.

Refuse before import if the longest side is zero, or if any normalized or source value falls outside finite 32-bit range. Check derived camera and grid values too. Show "This model is too large to show in 3D" and "The facts still work. The original is kept." for display budget refusals. For unsupported data or unusable coordinates propose "This model can't be shown in 3D" with the same body. Neither offers Try again. Both cards, the busy message and omitting absent bone counts are pending owner approval. With no included skinned mesh the facts may give no positive bone count (`glb_scene.dart:142-144,263-278`). Do not infer rig size from clips.

### D3: Draw only what the viewer can explain

- **Choice:** Offer all three modes where safe. The owner chose to keep lines on characters at rest, subject to the checks below.
- **Rejected:** Writing a separate edge renderer or changing the package. Both add a second rendering path to maintain for a debug view.
- **Reversal cost:** low
- **Important:** yes, visible behaviour
- **Chosen by:** user

Source answers to the design note's nine questions:

1. `render/wireframe_overlay.dart:120-145,178-210` draws edges over colour draws, not a hidden-line-only mode. `material/unlit_material.dart:33-54` offers a flat fill. Neither guarantees the mockup across the requested inputs.
2. `geometry/geometry.dart:2245-2269,2320-2338,2477-2494` splits large skins only on the joint palette path. The overlay binds only the first palette there. `flutter_scene_joint_palette.glsl` selects that path for Vulkan, not OpenGL ES. The Windows spike reported OpenGL ES (`docs/model-viewer-test.md:18-22`), where joints use a texture and this split is not expected. Prove with a many-joint fixture, not a universal bone threshold.
3. The same overlay adds two depth layers and 0.004 world units (`render/wireframe_overlay.dart:62-72,178-200`). At metre scale that exceeds the coin's 3 mm thickness. Normalize the entire displayed world uniformly so the model's longest side spans 10 units, including camera distances, grid and figure. Keep all labels and fit calculations in metres. That reduces the coin bias to 0.02 mm, not a guarantee for thin surfaces. Inspect both faces on hardware.
4. Even an overlay bypasses post effects and temporal/post smoothing. MSAA can remain (`scene.dart:4963-4983`). Exclude grid and figure with `DebugView.none`. Check edges on the actual device.
5. `runtime_importer/runtime_importer.dart:55-71,115-159,195-235,237-319` parses JSON, normalizes buffers, orchestrates textures, builds materials, nodes, skins and animations on the caller. Packing and animated culling bounds use `compute`. Geometry upload uses the raster path. Flutter awaits its codec (`flutter_scene/lib/src/flutter/flutter_host_base.dart:32-43`), but upload and staging can block the caller (`texture/mip_upload_native.dart:11-40`). See Flow.
6. Import sets local matrices or TRS, node morph weights and skin, and registers animations without playing them (`runtime_importer/runtime_importer.dart:263-276,306-319,344-360,414-420`). Update once at zero, never start a clip. Check initial joints different from bind pose and nonzero morph defaults against a known fixture. Reject secondary weight sets that the packer would omit (`importer/src/gltf/primitive_packer.dart:182-195`).
7. BasisU takes precedence over WebP and ordinary source (`importer/src/gltf/types.dart:718-727`). PNG, JPEG and WebP depend on Flutter's codec. Missing and failed ordinary images warn and get white (`runtime_importer/texture_builder.dart:96-176,302-311`). Standard KTX2 decodes in a worker and uploads on the main thread. A failed result can merely print and return null (`texture/basisu/basis_ktx2_loader.dart:120-166`), so warning callbacks alone undercount. See D4. Windows codec and GPU results need a run.
8. The importer allocates one node per index under a synthetic root, preserving selected root and child order (`runtime_importer/runtime_importer.dart:237-259,279-304,431-435`). Walk those orders together, checking cardinality. Never match names. Reuse `_Scene._place`'s inclusion decision (`glb_scene.dart:107-132`). Clear excluded mesh attachments, not subtree visibility (`node.dart:119-123,798-805`). Fail closed on mismatch, no scene with parentless geometry, unknown bounds or a counted strip/fan the importer skips (`runtime_importer/runtime_importer.dart:203-208`). No triangles is distinct from unknown.
9. `scene_core/lib/src/gpu/shared/context_loss.dart:7-32` says the flag is always false on native. Recovery is for WebGL. Use reported initialization and draw errors, not this flag. Silent device loss and OS termination cannot be reliably detected here.

For Wireframe, save original primitive material references and substitute an opaque, untextured `UnlitMaterial` in the backdrop colour with vertex tint off. Keep depth writes and use linear tone mapping at unit exposure for the flat pass. Restore materials and settings for Both and Shaded. Test all four backdrop colours. Without pixel proof this is feasible, not proven. For cutouts or blending disable Wireframe only. The app cannot judge skinning or hidden-line depth for each file. The release proof covers both for the pinned build and the graphics path it ran on. If it fails, stop for the owner. Lines from the back may show through very thin parts. Explain disabled choices in tooltips and semantics. Retain the preference for the next eligible model. If a promised case fails, stop for the owner. Alternatives: Shaded and Both only, with the same edge restrictions, or wait with today's facts-only page.

**Owner amendment, 2026-12-31: “Characters at rest keep them”.** [Windows CI](https://github.com/sh1ny/assetweave/actions/runs/52847042788) drew the shaded prop with a nonzero default morph. At zero weight, the skinned control passed both line checks, but the prop with a morph target drew no lines. The cause is unknown.

Keep Wireframe and Both available only if every drawn mesh with morph targets is skinned and all its effective rest weights are zero. Otherwise disable both modes for the whole model. In the checked parse, use the included node indices, each node's skin and mesh references, and the mesh primitives' targets (`packages/assetweave_core/lib/src/media/glb_display.dart:110-172,313-358`). Node weights override mesh defaults. Absent weights default to zero. Excluded LOD and collision meshes do not count. Keep the existing cutout and blending restrictions. For the morph restriction, use “Lines can't be shown on a model with morph targets” in the tooltip and accessible description. W skips disabled modes and the next eligible model restores the preference. The release proof must pass every line check for the zero-weight skinned morph fixture. For the zero-weight unskinned morph prop, it must show that the app's own rule disables both modes. If either fails, stop for the owner.

The `ready-character` and `artwork-character` references keep both buttons available because `guard_v5.glb` is a skinned character shown at rest. The fixture for those pairs must use skinned morph meshes with zero weights. The two `viewer-failed` references bind that card's layout and words, not the outcome for `guard_v4.glb`. Its second weight set gets the unsupported card without Try again. Make the pair on a labelled test surface with an injected import failure and list this difference for the owner.

### D4: Keep a single owner of drawing and errors

- **Choice:** Use on-demand drawing with an app-owned `CustomPainter` calling the public scene render operation inside a guarded call. Defer outcome publication until after paint. Use Flutter focus, shortcuts and pointer events and the library camera, primitives, polylines and projection. Reuse the current facts widgets and `ModelView.size` (`model_picture.dart:42-48,185-203`).
- **Rejected:** `SceneView.errorBuilder` handles initialization but does not surround paint (`flutter_scene/lib/src/widgets/scene_view.dart:848-862,1336-1383`). Stock gestures and height-only fit miss secondary drag and narrow stages (`docs/design/model-viewer/design-note.md:214-222`).
- **Reversal cost:** medium
- **Important:** yes, visible errors, pending owner approval
- **Chosen by:** agent

Initialize Flutter Scene on the first eligible request, await static resources and studio light, and draw a known primitive before trusting startup. Classify initialization and reported device errors as unavailable. For ambiguous render failures retry the known primitive alone after disposal. If it draws, blame only the model. Never replace global Flutter error handlers. Do not publish ready until the model's first successful draw.

Map warning indices to distinct failed texture entries. For a known external or failed ordinary image use the white replacement and count each texture once even if multiple slots share it. Never expose raw warnings or URIs. For an embedded format that cannot be bounded or whose failure cannot be observed (notably KTX2), recommend D2's unsupported card rather than an unmarked white model. This exception to drawing with a notice needs owner approval. Alternative: wait for a safe, observable decoder. Do not treat unknown import warnings about omitted features as success.

An optional extension the importer ignores does not block drawing. A required one does. Test `crate_v4` with optional dispersion and transmission (`mockup.html:207-209`). Keep its existing extension facts. This rule covers optional material effects, not geometry loss or an unbounded decode.

Use the reader's transformed rest bounds, not clip-wide culling bounds. Fit all eight corners in camera space against both half-angles and the actual stage aspect, with positive near and far planes covering the view. Apply the design note's defaults, figure offsets, zoom limits, grid steps, tag clipping and movement (`docs/design/model-viewer/design-note.md:60-111`). Refit on stage resize when framed, preserve deliberate pans otherwise. The backdrop maps checker to Neutral, not a new saved value. Keep warning precedence on artwork tiles. Unit formatting changes no data.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | One resting GLB | Playback and bundles | medium | yes | user |
| S2 | Pending amendments | Three guarded modes, defer tile fix, limits and failure cards per proposal | Silent errors or unbounded work | low | yes | agent |
| D1 | Engine | Pinned app adapter | Separate host | medium | yes | user / agent |
| D2 | Admission | Verified buffer and budget | Trust prior facts | medium | yes | agent |
| D3 | Lines | Flat fill with guarded overlay. Every drawn mesh with morph targets must be skinned at zero effective rest weights for lines to be available. On 2026-12-31 the owner chose to test 512 joints on every build instead of judging skinning and depth per file. | Separate edge renderer | low | yes | user |
| D4 | Surface | Guarded render | Startup handler alone | medium | yes | agent |

## Assumptions

- A1: ZIP estimate, device compatibility, image fidelity, memory peaks and longest synchronous pause need a release run. The spike used another app and light. D1–D4 depend on these checks.
- A2: Display limits below are conservative starting values, not measurements of coverage. D2 depends on checking public and generated examples. No claim that all ready files fit or that the pin has no advisories.
- A3: The package and spike observations in D1–D4 are the planner's source study, not verified against a linked AssetWeave release. Their package-relative locations identify the study only. They are outside this checkout and must not be opened by the reviewer. The first task proves these claims in a linked release build before any page work: placement order, paint error capture, edge pass, picture failures and offline shaders. A failed claim stops the build for the owner.

## Carried constraints

- C1: Only verified, checked bytes enter 3D. Kind: invariant. Destination: spec: specs/artwork-media/spec.md → Requirement: Open only checked GLB bytes in 3D
- C2: Late completion owns the open slot until cleanup. Kind: invariant. Destination: doc comment: apps/assetweave_app/lib/src/media/model_stage.dart ModelStage
- C3: Windows cannot rely on the browser's device-loss flag. Kind: deliberate gap. Destination: doc comment: apps/assetweave_app/lib/src/media/model_stage.dart ModelStage
- C4: Use placement order, not names, and never hide an excluded mesh's children. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Turn one model beside its facts
- C5: Keep engine types out of core and export. Kind: invariant. Destination: doc comment: apps/assetweave_app/lib/src/media/model_stage.dart ModelStage
- C6: Only checked desktop GLBs may use the page-thread and texture codec exceptions. Kind: invariant. Destination: ADR 0033

## Diagrams (FULL)

```mermaid
flowchart LR
 Viewer --> Stage --> Adapter --> FlutterGPU
 Stage --> MediaReader --> DecodeWorker
 Viewer --> Facts
```

```mermaid
stateDiagram-v2
 [*] --> Waiting
 Waiting --> Opening: eligible and free
 Opening --> Ready: first draw
 Opening --> Failed: error or deadline
 Ready --> Failed: draw error
 Failed --> Waiting: retry
 Ready --> Waiting: next
 Opening --> Waiting: leave and discard
```

```mermaid
sequenceDiagram
 participant Page
 participant Slot
 participant Renderer
 Page->>Slot: open A
 Slot->>Renderer: checked A
 Page->>Slot: replace with B
 Renderer-->>Slot: stale A
 Slot->>Renderer: dispose A
 Slot-->>Page: admit current B
```

```mermaid
flowchart LR
 Store --> Verification --> Buffer --> Reader
 Reader --> Facts
 Reader --> Budget --> CheckedBytes --> Import
 Budget --> Refusal
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation | Authority |
|---|---|---|---|---|
| Original | Store | Library | Existing verification | Registered member |
| Selection, facts, focus, camera, menu and scroll | Viewer | Current page entry | Reset on navigation, reverify on retry or record change | Current artwork and revision |
| Backdrop | Existing picture preference | As today | Map Neutral both ways | Saved setting |
| Mode, grid, figure, column | App | Session | Reset on exit, See all facts forces shown | Requested settings |
| Open slot, generation, timers, GPU failure | App's stage controller | Across viewer disposal | Invalidate on exit or change, clear GPU failure on proven recovery | Latest request only |
| Bytes, scene, light, GPU targets and callbacks | Adapter | One attempt or live model | Detach before disposal, drop all references | Current handle |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Initial facts or stored damage at either read | Damage, malformed, limit, timeout | Full stage card, no import | Fresh read on allowed retry | Reviewer |
| Display read after ready facts | Busy, timeout, limit or unsupported | Model-area card with facts | Only busy or timeout | Reviewer |
| Import | Timeout or exception | File card with facts, discard partial state | After drain | Reviewer |
| GPU | Reported startup or device failure | Sticky PC card, explicit reinitialization | Yes, fresh resources or restart | Reviewer |
| Engine or driver | Native crash, silent loss or hang | No reliable in-process recovery. Restart without auto-opening the file | Not automatically | User sees exit, blank or frozen app, not necessarily a card |
| Build | Missing shader or broken picture path | Block release | After fix | CI and owner |

## Resource Bounds (FULL)

| Work | Bound | At bound | Timeout | 10× / 100× |
|---|---|---|---|---|
| Verification and facts | Existing `artwork-media` inspection limits, 32 MiB member, 4 MiB JSON, two active and 16 queued | Existing failures | 8 s including queue | Reject excess |
| Display transfer | One member and one worker transfer at a time, plus importer's packing copy. Index map ≤16,384 nodes | No model cache | Open deadline | Replace pending ID only |
| Geometry and clips | Depth 64, 512 joints per skin, 512k packed vertices, 1.5M indices, 4,096 draws, 128 MiB expanded numeric buffers and edges | Refuse before packing | Reader budget | Count every use, including both skin variants |
| Pose work | 8,388,608 visits: distinct sample times per clip × (joints + ancestors) × skinned primitives, plus one pass over each accessor. If distinct times cannot be counted within the visit budget, refuse. | Refuse before compute | Reader budget | Saturate before multiplying |
| Pictures | 4,096 per axis, 64 Mi pixels total counting each texture decode, 256 MiB base RGBA plus mip and staging copies | Refuse before decode | Open deadline | Charge once per decode the importer performs, not once per slot. |
| Scene | One, render surface capped at 3840 × 2160 physical pixels, grid limited to 201 lines per axis around target | Scale resolution, clip grid | On demand | Same caps |
| Open | One active, one latest intent, one dwell and one open clock | No overlap | `desktop-workbench` deadline | Drop intermediate requests |

These limits bound inputs and work, not process memory. Count expanded morph arrays, repeated animation outputs and extra cubic and step samples. `importer/src/gltf/bounds_baker.dart:255-275,291-335` samples clips even without playback. Check the cap before allocating. A generated fixture with `guard_v5`'s texture sizes, 64 joints, 42 clips and four skinned primitives must pass every budget. If it cannot, stop for the owner.

## Flow & State Gaps (FULL)

Start facts immediately. Wait for dwell and ready facts. If another open is still running, keep the facts and say "3D is still busy with another model." Start the opening notice clock and the proposed 30 s deadline only when this model's own display read starts. The words and deadline are pending owner approval.

On navigation, replacement, timeout, retry or close invalidate the generation, clear pending state and detach the surface. Check identity after every await and before publishing. Release scene targets (`scene.dart:1200-1228`), listeners, timers, temporary images and references on every exit including failed initialization. Keep the slot until the uncancellable future settles and stale resources are gone. Only then recheck the newest intent. A permanently stuck import blocks further 3D until restart. Never start a parallel import. GC and the driver may release allocations later. No automatic replay on restart.

For a 32 MiB file the UI pause has no finite time guarantee. The spike's 2.39–2.98 s was end to end, not a thread profile (`docs/model-viewer-test.md:59`). Show the waiting state and yield a frame before import, keep verification and admission off the page thread, avoid extra UI copies and schedule no idle renders. Synchronous work in D3 can delay even Esc or the deadline. Compare the monotonic deadline again on return. Record phase times, longest frame gap and input response during continuous frame requests with a generated near-limit file in the release check. If the longest frame gap on the near-limit fixture exceeds the owner's limit (recommended 1 s, pending approval), stop for the owner. This is a hardware benchmark, never a hosted CI timing assertion.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Reason | Reconsider when |
|---|---|---|---|
| Checked handoff and expansion limits | Yes | A short file can repeat unbounded claims | Importer enforces equivalent limits |
| One open slot and generation | Yes | Late A can replace B or double memory | Cancellation includes cleanup |
| Adapter and sticky startup failure | Yes | A bad driver otherwise repeats failure per file | Engine isolates failures |
| Cache, automatic retry, fork, separate host | No | Retain memory or add recovery machinery | Owner requires hard crash containment or measurements show need |
| Tile retry change | No, pending owner approval | Existing two-timeout hint can survive successful viewer retry (`media_tile_preview.dart:97-101,117-125,157-159`) | Owner chooses to clear matching entries for pictures and models in `media_pane.dart:66`, `../capture_panels.dart:416` and `review_widgets.dart:580` |

## Risks / Trade-offs

- A clean import does not prove correct pixels. Compare known parts, silhouette, UVs and scale by eye. No automated Blender match: light differed and the robot reference lacked limbs (`docs/model-viewer-test.md:99-112`).
- Strict admission can refuse otherwise readable files. Show facts and allow saving. Owner can wait rather than accept that limitation. Do not raise capture limits.
- The spike reached 1,427.3 MiB private memory (`docs/model-viewer-test.md:74-81`). Compare repeated open, failed open and close against warm baselines, not immediate RSS drops.

### Verification and owner walk

Windows PR CI runs analysis, generated GLB fixtures, fake-clock state tests, focus and semantics, release packaging and extracted startup. Try a real release draw and distinguish a successful frame from a reported lack of GPU. A fallback card proves only fallback. Extend `.github/workflows/windows.yml:55-78` and `tool/model_pairs.ps1:1-21` to pair every approved PNG at native size, planned left, built right. Use the actual widgets, comparable invented data and a labelled test surface when CI cannot draw. Never paste planned pixels into built output. List every difference and all unverified live areas before the walk. No test reads prose. No private inputs or images in CI.

One owner-scheduled session, 15 minutes maximum, with the extracted CI ZIP and prepared public examples from `docs/model-viewer-test.md:29-45` plus generated fixtures. No uploads.

1. 0–3 min: launch offline. Check a picture at 1:1, then a prop, shared backdrop, orbit and facts toggle.
2. 3–6 min: Fox and RobotExpressive at rest. Check limbs, materials, tags, shading controls and missing-texture notice.
3. 6–9 min: coin and wall, grid scale, Shift+F, Home, Both if available, focus and review keys. Check whether lines from the back show through thin parts.
4. 9–12 min: dense scan and generated near-limit file. Page away during opening, close, reopen and inspect frame gaps and memory after repeated failures and closes.
5. 12–15 min: any owner-chosen files locally, then return to pictures. Record differences and stop at 15 minutes. Unchecked cases stay unverified.

## ADRs

- In force: ADR-009, 013, 015, 016, 019, 022 and 032 (`DESIGN.md:482-499,575-585,609-624,629-638,687-696,741-750,952-974`), with §13 storage verification. Keep image preview rules and model display distinct. Clarify the desktop GLB exception to `ROADMAP.md:643` MED-16 in the architecture's media section (`DESIGN.md:1779-1781`) during apply, without starting a milestone.
- To record: ADR-033, pending owner approval, limits the exceptions to ADR-016 (synchronous parts of import on the page thread) and ADR-009 (Flutter codecs for embedded model pictures) to checked desktop GLBs. Core validation, image previews, MCP and originals retain their rules. Record the D1 engine-wide risk and the hardware stop rule. Do not edit accepted ADRs.
