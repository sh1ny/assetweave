## MODIFIED Requirements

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

## ADDED Requirements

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
