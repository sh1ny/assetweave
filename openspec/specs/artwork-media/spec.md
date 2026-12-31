# artwork-media Specification

## Purpose
Describe and preview captured PNG and GIF artwork without changing the preserved files or interpreting unsupported content.

## Requirements

### Requirement: Infer and validate supported image formats

Media reads SHALL prefer PNG magic, then GIF magic, then PNG and GIF media type or extension. Other content SHALL be `unsupported`. PNG and GIF validation SHALL check the full image, including later GIF frames. An inferred format that fails grammar or pixel decoding SHALL be `invalid-image`. (MED-1–5, MED-8, SEC-8–9.)

#### Scenario: Magic wins over a conflicting label
- **WHEN** a PNG has a GIF label or a GIF has a PNG label
- **THEN** the validated format follows the bytes and the read reports the actual format and dimensions

#### Scenario: Later corruption invalidates a GIF
- **WHEN** the logical screen and first GIF frame are valid but a later frame contains corrupt LZW data
- **THEN** no preview becomes available, even for the first frame
- **AND** the reason is `invalid-image`

#### Scenario: Reject damaged and unsupported inputs distinctly
- **WHEN** an image fails its PNG CRC, zlib, or GIF block checks, or an opaque file has no image magic or hint
- **THEN** the damaged image is `invalid-image` and the opaque file is `unsupported`
- **AND** neither result provides a preview

### Requirement: Bound decode work and report the limit

Before allocation, media SHALL cap axes at 8192 px, frames at 4,194,304 px, GIFs at 64 frames, and artwork at 16,777,216 px. Each GIF frame counts its logical screen. Each process SHALL admit at most two active and 16 queued decodes, with an eight-second queue-plus-decode deadline. Saturated verification SHALL read no bytes and report `decode-limit`/`busy` for all `describe` members or as the thumbnail or MCP preview outcome. (MED-3–4, MED-8–10, SEC-8.)

#### Scenario: Accept an image at the size boundary
- **WHEN** a valid 2048 × 2048 PNG is within the remaining pixel budget
- **THEN** size and per-frame limits do not prevent it from being previewed

#### Scenario: Distinguish size, frames and aggregate limits
- **WHEN** an image exceeds the axis or per-frame cap, a GIF exceeds 64 frames, or a member exceeds the remaining pixel budget
- **THEN** its reason is `decode-limit` with detail `size`, `frames`, or `aggregate`, respectively, and header dimensions when known

#### Scenario: Charge the GIF logical screen for every encoded frame
- **WHEN** a GIF has a 2048 × 2048 logical screen and five encoded frames with smaller rectangles
- **THEN** its pixel cost is calculated from five logical screens and it returns `decode-limit` with detail `aggregate`

#### Scenario: Refuse busy work without freeing a live decode slot
- **WHEN** both decode slots are held and the queue is full, then the injected deadline expires on one active and one queued request
- **THEN** additional submission and both expired requests return `decode-limit` with detail `busy`
- **AND** the active decoder is stopped and its slot is not reused until its exit is confirmed
- **AND** the expired queued request does not start after another slot opens

#### Scenario: Refuse verification work before reading files
- **WHEN** both verification slots and all queue positions are held by gated work and another caller requests a description, thumbnail, or MCP preview
- **THEN** the result reports `decode-limit` with detail `busy` without reading artwork bytes
- **AND** all description members report `busy` and the description does not claim integrity was checked

### Requirement: Describe the verified artwork in captured order

`describe` SHALL verify all preserved members before reporting preview eligibility in ordinal order, with format, reason, and known dimensions and frame count. Confirmed eligible pixels consume the running budget. An unresolved busy predecessor SHALL block later eligibility that depends on its cost. Playback SHALL be `encoded` only when eligible ordinal 0 is a GIF with positive delays on all frames; otherwise it is `unconfigured`. V1 SHALL NOT return durations or FPS. (MED-8, MED-11, MED-19–22.)

#### Scenario: Describe every member of a bounded sequence
- **WHEN** an artwork has five valid 2048 × 2048 PNG members
- **THEN** ordinals 0–3 are available, ordinal 4 is `decode-limit` with detail `aggregate`, and playback is `unconfigured`

#### Scenario: Do not bypass the budget after a predecessor times out
- **WHEN** the worker for ordinal 1 of a five-file 2048 × 2048 sequence reaches its injected deadline before returning eligibility
- **THEN** ordinal 4 reports `decode-limit` with detail `busy`, not an available preview
- **AND** a complete later inspection reports ordinal 4 as `aggregate`

#### Scenario: Refuse all member previews after full verification fails
- **WHEN** one preserved member no longer matches the registered capture
- **THEN** all member results are `missing-or-corrupt`, with no available preview
- **AND** an earlier successful decode does not override verification

#### Scenario: Distinguish ordinal-zero GIF timing without returning timings
- **WHEN** an eligible GIF with all positive delays is ordinal 0, an eligible GIF there has a zero or missing delay, or a timed GIF only appears at a later ordinal
- **THEN** only the first description reports `encoded`, and the others report `unconfigured`
- **AND** eligible GIFs report their frame count without durations or FPS

### Requirement: Verify only the required content for a thumbnail

`thumbnail` SHALL check that registered metadata matches the preserved descriptor and return the first member in capture order that verifies and passes decode. Each attempt SHALL use the full pixel budget. If an attempted decode is `busy`, the walk SHALL stop and return `decode-limit`/`busy`. Uninspected members are not certified. An unavailable thumbnail SHALL carry its reason, known dimensions, and decode-limit detail if applicable. (MED-8, MED-12.)

#### Scenario: Return the first eligible member
- **WHEN** an earlier member is unsupported and a later member is eligible
- **THEN** the thumbnail identifies the first eligible member and returns a verified preview of it

#### Scenario: Separate thumbnail eligibility from full artwork integrity
- **WHEN** the first member has a valid preview but a later preserved file is damaged
- **THEN** the thumbnail is available and the full description is `missing-or-corrupt`
- **AND** if the descriptor itself disagrees with registration the thumbnail is `missing-or-corrupt`

#### Scenario: Report why no thumbnail could be shown
- **WHEN** a saved image's header exceeds the per-frame cap and it has no other members
- **THEN** the thumbnail is unavailable with reason `decode-limit`, detail `size`, and the header dimensions

#### Scenario: Do not skip a temporarily busy member
- **WHEN** ordinal 0 reaches its injected decode deadline and ordinal 1 would otherwise be eligible
- **THEN** the thumbnail reports `decode-limit` with detail `busy` and does not attempt or return ordinal 1

### Requirement: Serve exact eligible previews independently of original access

MCP previews SHALL verify the whole artwork, apply the ordered budget, and return exact eligible PNG or GIF bytes. The viewer SHALL fully verify on open, candidate or artwork change, Try again, and commits that change the open artwork record. Other commits SHALL NOT trigger verification. The viewer SHALL re-verify the current member before rendering, and draw GIF frame 0 at its offset on a transparent logical screen, honoring the transparent index and ignoring the background colour.

#### Scenario: Preview and original contain the same bytes
- **WHEN** a captured still PNG or GIF passes verification and decode
- **THEN** the preview bytes equal the captured bytes and have an image media type

#### Scenario: Show only the first GIF frame on a transparent canvas
- **WHEN** an eligible GIF has a first frame offset within a larger logical screen, a transparent index, and a global background colour
- **THEN** the still has the logical-screen dimensions; pixels outside the frame rectangle and at the transparent index are fully transparent
- **AND** no later frame is composited

#### Scenario: Read a refused preview as an original
- **WHEN** a byte-exact preserved member fails decode, exceeds a preview budget, or is opaque
- **THEN** no preview bytes are returned, but the verified original remains available

#### Scenario: Exclude unavailable predecessors from the budget
- **WHEN** an earlier member verifies but fails image validation and a requested later member fits the remaining budget
- **THEN** the earlier member consumes zero pixels and the later member can be previewed

#### Scenario: Refuse an intact member when another stored member is damaged
- **WHEN** member 3 fails verification and an agent requests the preview and original of intact member 0
- **THEN** the preview result is `missing-or-corrupt` and original access returns `CONTENT_UNAVAILABLE`

#### Scenario: Re-verify the current file before drawing it
- **WHEN** the viewer described an intact sequence and the current member changes before its display read
- **THEN** the viewer gets `missing-or-corrupt` and draws no bytes from that member

#### Scenario: Ignore unrelated commits when verifying an open viewer
- **WHEN** an unrelated catalog commit arrives while the viewer is open
- **THEN** the desktop updates affected grid and inspector records without fully verifying the displayed artwork again
- **AND** opening another candidate or artwork, choosing Try again, or changing the open artwork's record triggers full verification

### Requirement: Inspect preserved models without previewing them

For a single member with a final `.glb`, `.gltf`, `.fbx` or `.blend` suffix, case insensitive, the app and console SHALL use the same verified model description when image inference does not apply. Only GLB gets facts. Inspection SHALL NOT follow references, decode textures, change originals or confer image preview eligibility. This applies to old and new captures. Desktop 3D display is a separate read.

#### Scenario: Describe an old opaque capture
- **WHEN** a verified `body.GLB` with a different artwork title contains glTF 2.0 data
- **THEN** it has model facts, no image preview and the same original, digest and capture record

#### Scenario: Keep existing image and non-model behaviour
- **WHEN** a PNG is named `body.glb`, a model is named `body.bin` without an image hint, or a PNG sequence includes a model label
- **THEN** the PNG remains an image, the BIN remains unsupported and the sequence keeps its ordered image checks without model facts

#### Scenario: Distinguish invalid data from lost content
- **WHEN** the verified bytes have a bad chunk length, duplicate JSON key, cycle, invalid index or out-of-range view
- **THEN** the result is unreadable without facts and the original remains available
- **AND** if the stored bytes instead fail verification, the result is `missing-or-corrupt` without model data even after an earlier success

### Requirement: Bound model work in either process

Model inspection SHALL respect the 32 MiB member cap, 4 MiB JSON cap, depth 64, 524,288 JSON values and keys combined, 16,384 nodes, 32,768 accessors, 32,768 buffer views, 4,096 entries per other top-level array, 4,096 mesh placements, 8,388,608 element visits and 256 KiB of model output. It SHALL report the first exceeded limit and no partial summary. The shared decode limits apply, including eight seconds for queue and execution together.

#### Scenario: Read a fully animated character
- **WHEN** a GLB has 64 joints and 42 clips, with separate translation, rotation and scale tracks for every joint and one output accessor and buffer view per track
- **THEN** it is ready with 64 bones and 42 clips and exceeds no limit

#### Scenario: Accept the boundary and explain excess
- **WHEN** an otherwise valid document has exactly 16,384 empty nodes or one more
- **THEN** the first passes that check and the second reports nodes, 16,385 and 16,384 without a crash or a partial count

#### Scenario: Stop repeated work
- **WHEN** small repeated references would exceed the visit budget, or the queue fills or the deadline fires
- **THEN** repeated work stops with a visit limit, expiry reports a retryable timeout, and saturated verification keeps the existing `decode-limit`/`busy` result with no model data. Neither is reported as damage
- **AND** expired queued work never starts and a stopped worker retains its slot until exit

### Requirement: Count the selected scene and inspect file resources

The reader SHALL count placed primitives in the default scene, otherwise the first scene, otherwise parentless roots. It SHALL list collision and higher LOD placements but exclude them from geometry totals and bounds. It SHALL report transformed width, depth and height in metres at rest, rig and influence counts, mesh roles, materials, texture slots and dimensions, clip names and seconds, special names and extension declarations.

#### Scenario: Count instances, not index entries or unused meshes
- **WHEN** three nodes place a four-vertex indexed quad with six indices and other nodes place `UCX_Box_01` and `LOD1_Box`
- **THEN** the total is six triangles and twelve vertices, the two excluded placements remain in the list and an unused mesh adds nothing
- **AND** four-element strips and fans each contribute two triangles, lines and points none

#### Scenario: Check rest pose and weights
- **WHEN** a skin uses two sets of four joint slots with six distinct positive influences on one vertex and two zero weights
- **THEN** the maximum is six and one vertex exceeds four, and size uses the initial joint transforms and inverse bind matrices without playing a clip

#### Scenario: Size WebP textures without decoding them
- **WHEN** a GLB requires `EXT_texture_webp` and its textures name embedded WebP images only through that extension
- **THEN** each texture reports its width and height and no pixels are decoded

#### Scenario: Measure quantized positions
- **WHEN** the same box is stored once with float positions and once with normalized 16-bit positions and a compensating node scale
- **THEN** both report the same size within quantization error

#### Scenario: Never substitute a guess for missing data
- **WHEN** required vertex data is compressed without a usable fallback or an image is external
- **THEN** dependent measurements are `Not checked`, no unchecked influence warning appears and the reader opens no URI
- **AND** independent facts remain available and an absent rig or clip list is empty, not unchecked

### Requirement: Explain likely Unreal import problems by kind

Outside Godot-linked projects the reader SHALL group Unreal 5.9 warnings by unsupported required extension, unsupported optional extension, more than four positive bone influences, collision typo, socket typo and LOD typo. Required extensions come first. Each row SHALL name up to three examples and count the rest. The warnings describe source-based predictions, not tested imports.

#### Scenario: Distinguish optional anisotropy from a requirement
- **WHEN** a GLB uses `KHR_materials_anisotropy` without requiring it
- **THEN** the reader SHALL keep the declaration without an optional warning
- **AND** if the file requires it, alone or in both lists, the reader SHALL include it once in the required warning outside Godot projects

#### Scenario: Group names without changing totals
- **WHEN** a model requires WebP, uses dispersion, and has four names starting with `UXC_`
- **THEN** it has three warning kinds, WebP first, and one collision row with three examples and one more
- **AND** the misspelt meshes count as visible and WebP does not also count as an optional warning

#### Scenario: Follow the artwork owner
- **WHEN** the same file belongs to a Godot-linked project and an unlinked project
- **THEN** only the unlinked project gets Unreal warnings and both get identical geometry and extension declarations

### Requirement: Open only checked GLB bytes in 3D

The desktop SHALL pass only the verified member bytes that AssetWeave's reader checked for total length, every chunk length and ready facts. It SHALL bound work and expanded resources before import, including unused data. It SHALL NOT retrieve external resources. No other consumer gains access to 3D through inspection, export, original reads or image previews.

#### Scenario: Display a captured model offline
- **WHEN** the viewer opens a supported single GLB with embedded pictures
- **THEN** only the checked bytes reach 3D, and `media_describe` still gives dimensions in metres without pixels or renderer data

#### Scenario: Change the member after inspection
- **WHEN** the stored bytes change before the display read, even at the same length
- **THEN** verification fails, the page reports stored damage and no model opens
- **AND** changing the path after the read cannot substitute bytes in the renderer

#### Scenario: Reject harmful work before it starts
- **WHEN** a chunk runs past EOF, the reader times out, or an unused mesh or tiny compressed image would exceed a display budget
- **THEN** the renderer receives nothing and the intact original remains available
- **AND** a display budget refusal preserves ready facts and shows "This model is too large to show in 3D" without Try again, not stored damage

#### Scenario: Admit the approved character
- **WHEN** a generated GLB matches the approved character's five texture sets, shared ORM slots, 64 joints, 42 clips and four skinned primitives
- **THEN** it passes the display budgets and reaches import, counting one texture decode for a texture used in two material slots
