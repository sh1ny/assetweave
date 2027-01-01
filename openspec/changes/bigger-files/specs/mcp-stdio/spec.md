## MODIFIED Requirements

### Requirement: Read exact originals and bounded display previews over MCP

`media_describe` SHALL return verified media facts and resource URIs. `media_original` SHALL return verified base64 up to 32 MiB in `structuredContent.data` only, with label and digest metadata in text. `media_preview` SHALL check ordinal existence, whole-artwork eligibility, then a 256 KiB cap and the PNG or GIF type. An unavailable preview SHALL be successful data with its reason and original URI. (MED-17–18, MCP-T.)

#### Scenario: Describe and read byte-exact image data
- **WHEN** a caller describes an artifact and requests an eligible member at or under 256 KiB
- **THEN** the preview and original base64 decode to the preserved bytes and the original's SHA-256 and count match the capture
- **AND** the preview has the validated image type and the original URI is distinct from its preview URI
- **AND** the original tool's text includes the label and digest but not another copy of base64

#### Scenario: Preserve precedence and original access for unavailable previews
- **WHEN** the requested ordinal is absent, any member of its artwork fails verification, its format is unsupported, or its eligible preview exceeds 256 KiB
- **THEN** a missing ordinal is `NOT_FOUND` before eligibility; otherwise unavailability is returned as data with a path-free reason
- **AND** damaged preserved artwork refuses the original with `CONTENT_UNAVAILABLE`, while original reads remain independent of preview eligibility and follow the original byte limit

#### Scenario: Report the decoded limit details in media descriptions
- **WHEN** a member is refused for size, frame count, cumulative pixels or a busy worker
- **THEN** `media_describe` reports `decode-limit`, `size`, `frames`, `aggregate`, or `busy` as applicable, and header dimensions when known

#### Scenario: Return facts instead of a large payload
- **WHEN** an agent requests an intact member larger than 33,554,432 bytes by tool or resource
- **THEN** after verifying the whole artwork, the tool returns successful data and the resource returns a JSON label only, with `status: unavailable`, `reason: too-large`, `artifactId`, `ordinal`, `byteCount`, `sha256`, `resourceUri` and a `label` directing the user to Save original as
- **AND** neither result contains encoding, base64, a blob or a local path, and neither buffers the whole member
- **WHEN** the requested member is exactly 33,554,432 bytes
- **THEN** both routes retain their exact byte responses

### Requirement: Discover templates and read original and preview resources

The console SHALL expose `assetweave://artifacts/{artifactId}/members/{ordinal}/original` and its `/preview` counterpart in `resources/templates/list`, not `resources/list`. A resource read SHALL validate the opaque UUID and ordinal `0..127` and follow the media tool limits and verification rules. Failures SHALL be JSON-RPC errors carrying the error envelope JSON. (MCP-R1–2, MCP-7–8.)

#### Scenario: Read the two resource forms
- **WHEN** a caller lists templates and reads an eligible preview and its original URI
- **THEN** template discovery returns both patterns, resource listing is empty, the verified original up to 32 MiB returns a base64 blob and JSON label with its digest, and the preview returns an image blob and a JSON availability label

#### Scenario: Return resource refusal or unavailability in the proper channel
- **WHEN** the caller requests a malformed resource parameter, an unavailable original, or a valid preview URI for an ineligible member
- **THEN** malformed parameters and missing or damaged originals use JSON-RPC errors, with malformed parameters saying "Use an opaque UUID and member ordinal 0..127."
- **AND** an ineligible preview returns a JSON unavailability label and original URI without an image blob
