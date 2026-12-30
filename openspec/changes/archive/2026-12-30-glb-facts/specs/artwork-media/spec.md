## ADDED Requirements

### Requirement: Inspect preserved models without previewing them

For a single member with a final `.glb`, `.gltf`, `.fbx` or `.blend` suffix, case insensitive, the app and console SHALL use the same verified model description when image inference does not apply. Only GLB gets facts. Model reads SHALL NOT follow references, decode textures, change originals or confer preview eligibility. This applies to old and new captures.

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
