# GLB facts

## Triage

Paths starting with `media/`, `capture/` or `content/` below are relative to `packages/assetweave_core/lib/src/`.

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The console calls core at `packages/assetweave_core/lib/src/catalog_media_operations.dart:240-244`. The app requests tiles through `apps/assetweave_app/lib/src/media/media_thumbnails.dart:19-35`. |
| T2 State | Yes | The approved tile and viewer have several outcomes (`docs/design/glb-facts/design-note.md:65-79`). |
| T3 Concurrency | Yes | Workers can expire in the queue or during a read (`media/media_worker.dart:23-45`). |
| T4 Boundaries | Yes | Model facts cross the member wire boundary (`media/media_wire.dart:107-125`). |
| T5 Volume | Yes | File size alone cannot bound repeated references. |
| T6 Risk | Yes | Capture accepts files supplied by callers (`capture/capture_input.dart:89-93`). |

TIER: FULL

## Context

See `proposal.md` for scope. Capture defaults the member label to the basename (`capture/capture_input.dart:224-226`). Only PNG sequences allow multiple members (`openspec/specs/artwork-capture/spec.md:10-14`). A member fits in 32 MiB, an entire capture in 128 MiB (`content/content_manifest.dart:9-10`).

`MediaReader.describe` verifies the whole artwork before ordered image checks (`media/media_reader.dart:28-43,183-216`). Verification can return the requested original in the same pass (`media/media_reader.dart:149-157,279-290`). Image inference checks signatures before hints (`media/media_runtime.dart:164-194`). The asset grid special-cases opaque files (`apps/assetweave_app/lib/src/capture_panels.dart:859-888`).

The approved look and words in `docs/design/glb-facts/mockup.html`, its 40 screenshots and `design-note.md` at `fe014d9` are binding. The note governs where examples disagree. Use the owner's approved amendments only. The proposals below are pending owner approval, not permission to change the mockup.

## Decisions

### D1: Read only the fields needed for facts

- **Choice:** Write a narrow GLB 2 envelope and accessor reader in core, pending owner approval. Use Dart typed views, strict UTF-8 and `decodeContentJson` for syntax and duplicate keys (`content/canonical_json.dart:4-31`). Use `vector_math_64` from `vector_math` 2.4.4 for matrices and quaternions. Make the locked transitive package direct in core (`pubspec.lock:632-639`, `packages/assetweave_core/pubspec.yaml:7-20`).
- **Rejected:** A general importer or a wrapper that must first independently parse the same input. It would either trust unchecked fields or repeat the security checks and allocations below.
- **Reversal cost:** medium. A replacement must pass the same fixture tests.
- **Important:** yes, this handles untrusted input and depends on a source review rather than a runtime trial.
- **Chosen by:** agent

#### What was checked

The reader needs a console-safe Dart 3.14.3 library that accepts verified bytes, rejects ambiguous structure before expansion, exposes the original transforms and accessors and never loads resources. No setting in core adds GLB support (`packages/assetweave_core/pubspec.yaml:7-20`, `media/media_runtime.dart:164-194`). A separate validator executable adds a deployment dependency and still leaves the measurements to core. `image` is useful for images, not scene data. `petitparser` would require writing a JSON grammar we already have.

Package evidence comes from pub.dev release archives and manifests, not code to copy. Dates are release dates. The first four are pure Dart, fit the SDK and had no open GitHub issues at inspection. Pub's advisory endpoint returned no entries for those four, `scene3d`, `gltf` or `vector_math`. This is not a vulnerability assessment. MIT and BSD permit commercial use with notices. Recheck the locked dependency and ship its BSD notice.

| Package and maintainer | Evidence and missing requirement |
|---|---|
| [glb_stream 0.1.0](https://pub.dev/packages/glb_stream), Akihiko Komada, 2026-05-15, BSD-3, no dependencies | `lib/src/parser.dart:43-65,69-100` yields version and length without enforcing them, calls `jsonDecode` before exposing JSON and expects BIN next. A wrapper must inspect chunks and duplicate keys first. It offers no accessor reader. |
| [gltfx 0.1.0](https://pub.dev/packages/gltfx), dartgfx, 2026-03-26, MIT, gpu_types | `lib/src/parser/glb.dart`, `Glb.parseHeader` and `_ChunkLayout.from` accept extra bytes and do not enforce JSON first or alignment. The JSON pass loses duplicate keys. `Transform.fromJson` chooses matrix over simultaneous TRS and narrows values to float32 before checks. Even the lazy callback needs independent structural validation. |
| [gg_gltf 0.0.1](https://pub.dev/packages/gg_gltf), Inlavigo, 2024-06-21, MIT, collection, path, json_annotation | `lib/gg_gltf.dart:9-33` exports JSON types, no binary envelope, skin, animation or texture reader. |
| [mesh3d 0.1.1](https://pub.dev/packages/mesh3d), Junior Carlini, 2026-08-28, MIT, archive, xml | `lib/src/reader_glb.dart:71-110` skips non-triangle-list modes and returns parts, losing rig and clip data. |
| [scene3d 0.25.0](https://pub.dev/packages/scene3d), Brandon DeRosier, 2026-12-19, MIT | Its internal `lib/src/importer/src/gltf/glb.dart:18-77` decodes JSON during the chunk walk and accepts trailing bytes. Pulls in scene, shader and asset hooks for a console reader. |
| [gltf 0.0.1](https://pub.dev/packages/gltf), Khronos, 2016-07-22, and [Validator](https://github.com/KhronosGroup/glTF-Validator) 2.0.0-dev.3.11 | Pub requires Dart below 2. The upstream Apache-2.0 manifest still requires below 3 and pulls in isolate, args and YAML. Its issue tracker includes CLI error reporting problems. |
| [gltf_loader 0.4.1](https://pub.dev/packages/gltf_loader), [flutter_scene_importer 0.12.0](https://pub.dev/packages/flutter_scene_importer), [three_js_advanced_loaders 0.3.1](https://pub.dev/packages/three_js_advanced_loaders) | All three manifests require Flutter, despite the first package's pure Dart description. They fail the console requirement before licence or security selection. |

Changing a package would mean maintaining another version of the envelope, duplicate-key checks and resource rules. None removes the need to walk the verified data. Do not fork or copy one. Follow the [glTF 2.0 specification](https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html), especially scenes, geometry, skins, animation and binary layout.

### D2: Compute on demand from the captured name

- **Choice:** After image inference, recognise a single final model suffix on `sourceName` with `path`, ignoring case but not a lone leading dot. Keep unnamed or renamed `.bin` files opaque. Carry a model hint in app list projections from member zero, not in the capture kind. Use existing verification and decode admission. Keep only the visible result, not a model cache.
- **Rejected:** Sniffing every unrelated opaque tile breaks the no-read rule. Persisting facts adds a migration, invalidation and backfill without replacing verification. A fresh request can re-read any pre-change capture.
- **Reversal cost:** low
- **Important:** yes, the suffix decides which tiles show facts. Pending owner approval.
- **Chosen by:** agent

Reconcile the final-suffix rule with `model-file-names` when it lands. That plan changes default export names, not model eligibility. Never use an exported path, trust the suffix as proof of bytes or broaden the reader to all export suffixes. Image hints still apply even where export only checks magic. Keep `media_preview`, original access, compare, save and export free of model scans.

For a model hint, use whole-artwork verification with original ordinal zero. Feed those bytes to the existing probe. If it finds an image, stay on the image path. Otherwise submit a model request to the same decode queue, extending its input and result types rather than adding a pool. Keep model failures separate from image eligibility. For a visible model tile share the same inspection path, returning only summary, warning titles and state to Flutter. Rows need only the hint. Route opaque model tiles around the `FILE` shortcut. Use the existing two-wide queue (`apps/assetweave_app/lib/src/media/media_thumbnails.dart:32-57`).

### D3: Report measurable facts, not estimates

- **Choice:** Use the scene and limits in `specs/artwork-media/spec.md`. Keep independently knowable facts when compressed, sparse or external data prevents a measurement. Pending owner approval: the limit message below, "Not checked" for unavailable measurements beyond influences, and one-based "Mesh 1", "Clip 1", "Texture 1" and "Material 1" for unnamed entries. Use "None" only for absence.
- **Rejected:** Reporting totals across all scenes double counts alternatives. Using accessor extrema as world bounds can overstate rotated geometry. Refusing the whole model for one unavailable stream hides useful facts.
- **Reversal cost:** medium
- **Important:** yes, users and agents act on these counts.
- **Chosen by:** agent

#### Reading rules

1. Check magic, version 2, exact length, aligned and contained chunks, one nonempty JSON first and at most one BIN second. Skip well-formed unknown trailing chunks. Check asset version and minimum version. Reject malformed UTF-8, duplicate keys, invalid field types, non-finite math and broken references used by a fact. Do not claim to validate unrelated glTF features.
2. Before any typed access, check nonnegative bounded integers, component type, shape, alignment, stride, count and the last element against the declared view, buffer and BIN excluding padding. Compare by remaining length before multiplication. Validate index values and primitive cardinality. A missing required field is damage, not zero. Never resolve a URI, including a data URI. For inaccessible compressed or external streams keep declared topology counts only where the declaration supplies them. Treat sparse streams as unavailable for scans. For unsupported instancing or visibility semantics mark affected totals and size unchecked rather than reporting one instance. Reject cycles, repeated children, multiple parents and duplicate scene roots. Walk iteratively.
3. List placements in mesh index then node index order. Use node name, else mesh name, for roles. Exclude exact collision prefixes and `LOD<number>_` above zero even if no sibling exists. Group levels for Unreal only with a common parent and base and at least two distinct levels. Count each primitive's POSITION count once per placement, including seam splits. For triangles use index count if present, else POSITION count. Divide lists by three, subtract two for strip or fan, count submitted triangles including degenerates. Other valid modes add vertices only.
4. Scan actual referenced positions for bounds. With `KHR_mesh_quantization`, accept its integer position and morph delta types and convert normalized values to floats before any transform. Compose parent times local column-major matrix or TRS, never both. Apply initial morph deltas with node weights overriding mesh weights, reading deltas only for targets with a nonzero initial weight. An unreadable target at weight zero does not affect size. Skin in world space with the weighted joint-world times inverse-bind matrices, identity for absent binds. Do not apply a skinned mesh node twice. Ordinary meshes use their world transform. Report axis spans X, Z, Y, not origin offsets. A missing required stream makes the entire dependent measurement unchecked. Show the rest-pose label and clip caveat for skins.
5. Count distinct referenced skins and the union of joint node IDs. Count morph targets once per included mesh definition, not per primitive. Scan each included skinned POSITION record once per placement, not per repeated index. Pair every consecutive JOINTS and WEIGHTS set, check joint ranges and finite nonnegative weights, convert normalized unsigned values, do not judge weight sums, and count distinct positive joints. For size, divide by the sum when it is positive. If a vertex has no positive weight, mark size unchecked and keep every other fact. If any set cannot be inspected suppress the whole influence judgement. A second set alone proves nothing.
6. List file materials and texture entries. Merge core material slots by texture index, resolve the image from `texture.source`, else from `extensions.EXT_texture_webp.source`, and inspect only bounded embedded PNG, JPEG and WebP headers for dimensions. Use the existing `image` package's header reading where it allocates no pixels. Sort by longest side, then file order, unknown last. Do not claim a largest dimension if one is unknown. For each file animation use the latest time across referenced samplers, starting playback at zero. Read strictly increasing nonnegative float seconds rather than trusting JSON extrema. Preserve file order. Keep numbers unrounded on the wire and format metres and seconds to two decimals in the app.

### D4: Keep model results separate from preview results

- **Choice:** Add the optional member object in `specs/mcp-stdio/spec.md`. Filter warnings using the artwork owner's registered link (`packages/assetweave_core/lib/src/game_project_registry.dart:141-147,465`, `packages/assetweave_core/lib/src/game_project_paths.dart:13`). Pending owner approval: in Godot projects retain plain names and declarations, use "Names" and omit Unreal verdicts, warning text, counts and related notes.
- **Rejected:** A new tool duplicates verification. Suppressing only the panel leaks advice in badges, extension rows and agent output. Removing names and extensions loses file facts.
- **Reversal cost:** medium
- **Important:** yes, the wire contract and visible labels change.
- **Chosen by:** agent

Use lowercase formats `glb`, `gltf`, `fbx`, `blend`. The model states and omission rules are in the MCP delta. `limit` carries `metric`, `observed`, `maximum`.

`facts` includes `triangles`, `vertices`, `sizeMetres` (width, depth, height), `restPose`, `bones`, `skins`, `morphTargets`, `maxInfluences`, `verticesOverFour`, `meshes` (name, role, triangles, vertices, morphTargets), `clips` (name, seconds), `textures` (name, slots, width, height), `materials` (names), `names` (collision, sockets, LODs) and `extensions` (name, required). Use null for unchecked quantities, zero or empty lists for known absence, null size with no geometry for absent bounds.

`warnings` holds kind, title, text, examples and remaining count. Send no arbitrary extras. Keep the existing untrusted-data treatment. Use "3D model (glTF)", "No facts for .gltf" and "No facts for .gltf files" with the approved FBX explanation.

### D5: Qualify Unreal advice

- **Choice:** Pending owner approval, keep the six titles and use the exact replacements below for predictions. Follow the 5.9 source notes at `docs/design/glb-facts/design-note.md:90-106`. Use exact case and the listed prefixes. Suggest only `UXC_` to `UCX_`, `SOCKT_` to `SOCKET_` and a final `_LOD<number>` to a leading `LOD<number>_`, with a nonempty base. Count these misspellings as ordinary names. Preserve file order within a kind. Put required extensions first, then other kinds in first occurrence order.
- **Rejected:** A fuzzy spell checker would mark intentional names. Categorical import claims exceed the evidence. Hiding every prediction would drop approved warnings.
- **Reversal cost:** low
- **Important:** yes, the evidence is source only and the copy differs from the approved examples.
- **Chosen by:** agent

| Kind | Proposed text for the approved example |
|---|---|
| Required | Unreal 5.9 may refuse this file because it requires EXT_texture_webp. Export the textures as PNG or JPEG. |
| Used | Unreal 5.9 may ignore this extension, so the material can look different there. |
| Influences | Up to 6 bones move one vertex in `Guard_Body` and `Guard_Gloves`. Unreal 5.9 may read only the first 4 influences. |
| Collision | `UXC_Crate_01` may import as a visible mesh. Did you mean `UCX_Crate_01`? |
| Socket | `SOCKT_WeaponR` may not become a socket. Did you mean `SOCKET_WeaponR`? |
| LOD | `Crate_LOD1` may import as a separate mesh. Try `LOD1_Crate` with another level under the same parent. |

Use "Listed by Unreal 5.9", "Unreal 5.9 may refuse it" and "Unreal 5.9 may ignore it" in Extensions. Replace the typo note with "The total includes Crate_LOD1 and UXC_Crate_01 because their names don't match the LOD or collision patterns." For other unsupported requirements use "Unreal 5.9 may refuse this file. Export without the required extension." For non-material optional uses say "Unreal 5.9 may ignore this extension. Check the result after import." Do not recommend texture conversion for unrelated extensions. Match the note's support list by exact identifiers, not by namespace. Count a required name only once, never again as used.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Facts | Rendering and export | medium | yes | user |
| D1 | Reader | Bounded core reader | General importer | medium | yes | agent |
| D2 | Lifetime | Named files on demand | Sniff all or persist | low | yes | agent |
| D3 | Measurements | Scene and checked values | All scenes or estimates | medium | yes | agent |
| D4 | Delivery | Member object and filtered advice | Separate tool or panel-only filter | medium | yes | agent |
| D5 | Warnings | Qualified examples | Unverified certainty | low | yes | agent |

## Assumptions

- A1: The approved source notes describe the target Unreal 5.9 build. No local import is authorised. D5 depends on this. Later the owner should import synthetic examples for all six kinds, compare logs, mesh visibility, sockets, grouped levels and retained weights, then correct any prediction that differs.
- A2: The budgets fit the approved 64-bone, 42-clip character by arithmetic: 8,064 tracks need about 258,000 JSON values and 1.9 MB of JSON. The track sizes are estimates. No local timing or package trial is authorised. D1 and D3 need CI fixtures, not a speed assertion.

## Carried constraints

- C1: Inspection never grants preview access or follows a reference. Kind: invariant. Destination: spec: specs/artwork-media/spec.md → Requirement: Inspect preserved models without previewing them
- C2: Limit expansion as well as input. Kind: invariant. Destination: spec: specs/artwork-media/spec.md → Requirement: Bound model work in either process
- C3: Unavailable measurements do not become guesses. Kind: deliberate gap. Destination: spec: specs/artwork-media/spec.md → Requirement: Count the selected scene and inspect file resources
- C4: Filter by artwork owner, not current app selection. Kind: invariant. Destination: spec: specs/artwork-media/spec.md → Requirement: Explain likely Unreal import problems by kind
- C5: Keep model facts additive. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Return model facts with media descriptions
- C6: A cube never represents rendered pixels. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Show a model instead of an image placeholder

## Diagrams (FULL)

```mermaid
flowchart LR
  Flutter --> CoreClient --> MediaReader
  MCP --> MediaReader
  MediaReader --> ContentStore
  MediaReader --> MediaRuntime --> Worker
```

```mermaid
stateDiagram-v2
  [*] --> Reading
  Reading --> Ready
  Reading --> Refused
  Reading --> Damaged
  Reading --> Timeout
  Timeout --> Reading: retry or next visibility
```

```mermaid
sequenceDiagram
  Caller->>Core: describe model
  Core->>Store: admit and verify
  Store-->>Core: verified bytes
  Core->>Queue: start deadline and submit
  Queue->>Worker: transfer on admission
  Worker-->>Queue: bounded facts or refusal
  Queue-->>Core: result or timeout
  Core-->>Caller: owner-specific result
```

```mermaid
flowchart LR
  GLB --> Envelope --> JSON --> References
  Envelope --> BIN --> Views
  References --> Views --> Measurements --> Description
  References --> Declarations --> Description
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation | Authority |
|---|---|---|---|---|
| Original and link | Existing store and registry respectively | Library | Verify bytes and read current link | Registered digest and project row |
| Slot and deadline | Media queue | Submission through exit | Expiry removes queued work or stops worker | Queue ticket |
| Views and accumulators | Worker | One scan | Discard on exit | Verified input |
| Display and expansion | Current tile or sheet | Visible request | Drop on disposal or identity change | Current request only |

## Failure & Visibility (FULL)

| Component | Failure | Recovery and retry | Who sees it |
|---|---|---|---|
| Store | Verification refused or damaged | Preserve existing busy or damage result. Reverify on next request. | App and agent |
| Reader | Bad data or budget | Return typed refusal. Same bytes give no reason to retry. | Tile, sheet and agent |
| Worker | Death, saturation or expiry | Discard partial output. Safe explicit retry or next visibility. | App and agent |
| Client | Disposed or restarted | Drop reply. A new request starts clean. | Current caller only |

## Resource Bounds (FULL)

Use the limits in `specs/artwork-media/spec.md`. Before JSON allocation count structural values and keys outside escaped strings with a bounded nonrecursive scan, stopping at the first excess. Count depth including the root. Reject invalid syntax with the existing decoder. Never truncate a name. The 256 KiB output cap bounds text. Charge escaped UTF-8 incrementally before joining strings or expanding references.

Count each placement, primitive, index, sampled attribute element, joint set, morph delta, time and image header byte visited, including repeats. Charge before looping or allocating. Use constant scratch per sample, bounded joint sets and iterative node arrays. Never materialise a vertex list or an expanded scene. Stop at the first overrun. Where the full count is unknown say "Reading would exceed the limit of {maximum} {metric}. The original is kept." Otherwise substitute actual count, unit and cap in the approved limit message. Above 32 MiB capture refuses the file as today. There is no model tile.

A header-only check of 178 files found 152 within the existing member limit. The largest was 104,953,696 bytes, 71,399,264 over that limit. The largest eligible member left 2,602,132 bytes. The following maxima are independent. None of the new header limits excluded a file.

| Metric | Highest observed | Remaining |
|---|---:|---:|
| JSON bytes | 363,040 | 3,831,264 |
| Values and keys | 42,227 | 482,061 |
| Depth | 7 | 57 |
| Nodes | 1,666 | 14,718 |
| Accessors | 1,008 | 31,760 |
| Buffer views | 1,008 | 31,760 |
| Other array | 252 | 3,844 |
| Mesh placements | 1,622 | 2,474 |

Header estimates reached 1,999,222 visits for placements, indices, positions, weight and joint streams and sampler times, leaving 6,389,386 before other work. Estimated mesh, texture, material and clip rows reached 156,070 bytes, leaving 106,074 before other fields. These are not full scan or output measurements. The check read no BIN data and measured no deadlines. Use only synthetic fixtures in CI.

| Resource | Bound and action | At 10× and 100× |
|---|---|---|
| Tile requests | Visible tickets only, cancel unstarted work on exit. Build expanded rows lazily. | Scrolling discards old requests, not a library scan. |
| Verification and decode | Two active and 16 queued each per process (`media/media_worker.dart:23-47`, `media/media_runtime.dart:82-101`). Queue verification before reading. Hold verification until the decode reply. | The 19th concurrent request is busy. No queued verification buffers. |
| File and transfer | One verified member per active verification. Create one transferable copy only on decode admission, at most two worker inputs. No BIN copy inside the worker. | At most 64 MiB verified plus 64 MiB transferred per process for models. Reject larger members at capture. |
| JSON, lists, output | Bound before expansion as above. Worker returns only the bounded object. No model cache. | Large arrays, repeat visits or text hit a named limit, not proportional retained memory. |

The eight-second media deadline includes queueing, transfer and scanning, not filesystem verification. Do not kill verification with live handles (`media/media_worker.dart:144-160`). A stopped decoder keeps its slot until exit (`media/media_worker.dart:49-73`). Keep scanning off Flutter and the console loop. Do not promise an end-to-end filesystem deadline. For scale, 100 MB cannot enter through capture. Hypothetically hashing it reads 100 MB and a transferable copy costs another 100 MB of memory traffic plus up to 100 MB extra storage. One million float XYZ positions, two float VEC4 weight sets and two byte VEC4 joint sets require 52 MB of attribute reads before indices, morphs or repeats. Time grows with visits, not just file length. This is arithmetic, not a benchmark.

## Flow & State Gaps (FULL)

Publish one complete result. Ignore stale artwork, generation and link replies, including after paging or a Godot link change. Core gives the app the warnings and the owner's engine, and the app hides warnings for Godot. On a link change, the app rereads only the link and reapplies that rule to the result it holds. It does not verify or scan again. `media_describe` still filters in core. Viewer opens and retries still verify the whole artwork. Restart loses only ephemeral reads. Sharing a digest does not share the owner's warning policy.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Consequence without it | Reconsider when |
|---|---|---|---|
| Structural and visit guards | Yes | Tiny references can multiply work or index outside a view. | A library enforces all checks before allocation. |
| Existing admission, expiry and stale-ticket checks | Reuse | A stopped scan could block navigation or paint a different tile. | Media scheduling changes. |
| Persistent facts, model cache, background indexing, automatic retry loop | No | Repeat views pay for another scan but never show stale facts. | CI work counts and real usage justify added state. |

## Risks / Trade-offs

- The mockup numbers are invented. For example `guard_v4` includes an ordinary suffix LOD in its list (`docs/design/glb-facts/mockup.html:185-187`). Use consistent generated counts for correctness and comparable visual data. Do not special-case the fixture.
- A large valid file may time out. Preserve the original and let the user retry. Never weaken a bound to fit a screenshot.

## ADRs

- In force: ADR-005, 009, 015, 016 and 020 (`DESIGN.md:412-419,482-495,609-636,704-714`). Keep the adapter, image rules, unavailable-content policy, isolate boundary and tool count.
- To record during apply: none. The new data belongs to the existing description and does not change image reason codes or storage.
