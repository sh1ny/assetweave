## MODIFIED Requirements

### Requirement: Bound decode work and report the limit

Before allocation, media SHALL cap axes at 8192 px, PNGs and artwork at 20,971,520 px each, and GIFs at 4,194,304 px per frame, 64 frames and 16,777,216 px per GIF. Each GIF frame counts its logical screen. Each process SHALL admit at most two active and 16 queued decodes, with an eight-second queue-plus-decode deadline. Saturated verification SHALL read no bytes and report `decode-limit`/`busy` for all `describe` members or as the thumbnail or MCP preview outcome. (MED-3–4, MED-8–10, SEC-8.)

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

#### Scenario: Display a full-size still and bound the next member
- **WHEN** a valid 5472 × 3072 PNG is first in a sequence followed by an equally large PNG
- **THEN** the first has a thumbnail and a full-resolution view and the second reports `aggregate`
- **WHEN** a valid PNG is 5120 × 4096 or 5121 × 4096
- **THEN** the first fits an empty budget and the second reports `size` before raster allocation

### Requirement: Describe the verified artwork in captured order

`describe` SHALL verify all preserved members before reporting preview eligibility in ordinal order, with format, reason, and known dimensions and frame count. Confirmed eligible pixels consume the running budget. An unresolved busy predecessor SHALL block later eligibility that depends on its cost. Playback SHALL be `encoded` only when eligible ordinal 0 is a GIF with positive delays on all frames; otherwise it is `unconfigured`. V1 SHALL NOT return durations or FPS. (MED-8, MED-11, MED-19–22.)

#### Scenario: Describe every member of a bounded sequence
- **WHEN** an artwork has six valid 2048 × 2048 PNG members
- **THEN** ordinals 0–4 are available, ordinal 5 is `decode-limit` with detail `aggregate`, and playback is `unconfigured`

#### Scenario: Do not bypass the budget after a predecessor times out
- **WHEN** the worker for ordinal 1 of a six-file 2048 × 2048 sequence reaches its injected deadline before returning eligibility
- **THEN** ordinal 5 reports `decode-limit` with detail `busy`, not an available preview
- **AND** a complete later inspection reports ordinal 5 as `aggregate`

#### Scenario: Refuse all member previews after full verification fails
- **WHEN** one preserved member no longer matches the registered capture
- **THEN** all member results are `missing-or-corrupt`, with no available preview
- **AND** an earlier successful decode does not override verification

#### Scenario: Distinguish ordinal-zero GIF timing without returning timings
- **WHEN** an eligible GIF with all positive delays is ordinal 0, an eligible GIF there has a zero or missing delay, or a timed GIF only appears at a later ordinal
- **THEN** only the first description reports `encoded`, and the others report `unconfigured`
- **AND** eligible GIFs report their frame count without durations or FPS

### Requirement: Bound model work in either process

Model inspection SHALL respect the 128 MiB member cap, 4 MiB JSON cap, depth 64, 524,288 JSON values and keys combined, 16,384 nodes, 32,768 accessors, 32,768 buffer views, 4,096 entries per other top-level array, 4,096 mesh placements, 8,388,608 element visits and 256 KiB of model output. It SHALL report the first exceeded limit and no partial summary. The shared decode limits apply, including eight seconds for queue and execution together.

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

## ADDED Requirements

### Requirement: Limit texture expansion before drawing

The viewer SHALL admit up to 167,772,160 embedded texture pixels, counting every texture decode including repeated sources. It SHALL also admit up to 134,217,728 encoded picture bytes, counting the selected picture once per texture entry and each unselected embedded picture once. It SHALL retain the 4096-pixel axis limit and protect inspection and original access from drawing failures.

#### Scenario: Admit ten 4K textures
- **WHEN** a supported 128 MiB model contains ten 4096 × 4096 texture entries within all other limits
- **THEN** the viewer can draw it and sharing one entry across material slots does not increase its cost

#### Scenario: Refuse before graphics allocation
- **WHEN** another entry adds one pixel or a compressed texture exceeds an axis limit
- **THEN** no import starts, available facts remain visible and the page says "This model is too large to show in 3D"

#### Scenario: Refuse repeated encoded pictures
- **WHEN** texture entries or overlapping views reuse a large encoded picture with small dimensions, so that the encoded total exceeds 134,217,728 bytes while the pixel total is within its limit
- **THEN** no import starts, available facts and the original remain available and the page says "This model is too large to show in 3D"
