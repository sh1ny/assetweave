# artifact-provenance Specification

## Purpose
Record sourced claims about captured artwork, distinguish missing evidence from evidence of absence, and keep every claim revision when a caller corrects it.

## Requirements

### Requirement: Record one sourced assertion per field

Capture SHALL record claims at revision 1 in the artifact's audit event, with at most one assertion per trimmed field. Fields and source kinds SHALL use 1–200 UTF-16 code units; source detail is optional and limited to 16384. A claim SHALL be `known` with a JSON value, including null, or `unknown` or `absent` without a value. JSON values SHALL use finite IEEE 754 binary64 numbers, valid Unicode strings, and at most 64 nested objects or arrays. (PRV-1–2, PRV-4, CAP-8, AUD-6.)

#### Scenario: Preserve the supplied claim and its source
- **WHEN** a capture records `prompt`, `model`, `producer`, or another valid field
- **THEN** the claim keeps its state, JSON value when known, and source, and records the capture actor, time, and revision 1
- **AND** when source detail was not supplied, the core leaves it out instead of returning null

#### Scenario: Reject invalid or repeated claims without a partial batch
- **WHEN** two claims in one capture have the same trimmed field or a claim has an invalid source, state or value
- **THEN** capture returns `INVALID_REQUEST` before staging and records none of the claims or other capture data

#### Scenario: Use the manifest's binary64 number rules
- **WHEN** a caller captures a claim containing the integer `9007199254740993`
- **THEN** claim reads return `9007199254740992`, the IEEE 754 binary64 value
- **AND** retrying an otherwise identical capture with `1` where the input used `1.0` does not change the fingerprint

### Requirement: Read current claims and immutable history

The core SHALL read the current assertion by ID or by artifact and field. A field without an assertion on an existing artifact SHALL return `not-recorded` without creating a row. Claim pages SHALL sort by field then ID; revision pages SHALL sort in ascending revision and preserve actor, time, state, source and the normalized JSON value. (PRV-3, PRV-6–7.)

#### Scenario: Distinguish known null, unknown, absent and not recorded
- **WHEN** a caller reads a known null, an unknown claim, an absent claim and an unrecorded field on the same artifact
- **THEN** each is distinguishable and the unrecorded field does not appear in the stored claim list

#### Scenario: Read provenance after content loss
- **WHEN** an artifact's published artwork is unavailable
- **THEN** claim reads and revision history still return the stored values and their sources

#### Scenario: Refuse an unknown artifact or assertion
- **WHEN** a caller reads or lists claims for a canonical artifact ID that does not exist, or asks for history of a missing assertion
- **THEN** the core returns `NOT_FOUND`, not `not-recorded`

#### Scenario: Continue claim and revision pages in order
- **WHEN** a caller pages the claims for one artifact and the revisions for one assertion
- **THEN** continuation returns the next fields in field and ID order and the next revisions in ascending order
- **AND** using the claims cursor for a different artifact returns `INVALID_REQUEST`

### Requirement: Correct a claim without rewriting its prior revisions

A correction SHALL require the current assertion revision, preserve the artifact and trimmed field, and append an audited revision. It can replace state, value and source but SHALL use at most 256 KiB of canonical UTF-8 claim JSON. It SHALL NOT change artifact visibility or candidate and decision data. A stale or missing assertion SHALL return `CONFLICT` with the expected revision and current claim or `current: null`. (PRV-5–7, AUD-2–3.)

#### Scenario: Correct a state and its evidence
- **WHEN** a caller changes a known claim to unknown, or changes the value and source of a known claim at the current revision
- **THEN** the assertion retains its ID and field, its current revision advances, and history still returns the previous claim unchanged

#### Scenario: Refuse stale revisions and field renames
- **WHEN** a caller sends a stale revision, or the current revision with a different normalized field
- **THEN** the core returns `CONFLICT` or `INVALID_REQUEST`, respectively, and leaves the claim, its history, and the watermark unchanged

#### Scenario: Refuse a correction for a missing assertion
- **WHEN** a caller supplies a canonical assertion ID that does not exist
- **THEN** the core returns `CONFLICT` with the expected revision and `current: null`, and writes nothing

#### Scenario: Refuse an invalid correction before checking the revision
- **WHEN** the correction contains non-finite numbers, invalid Unicode, more than 64 levels of JSON containers, or more than 256 KiB of canonical UTF-8 claim JSON
- **THEN** the core returns `INVALID_REQUEST` without changing the assertion, its history, or the watermark
