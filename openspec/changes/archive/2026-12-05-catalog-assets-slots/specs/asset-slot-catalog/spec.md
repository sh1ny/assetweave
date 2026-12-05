# Asset and slot catalog delta

## Purpose

Let both AssetWeave adapters organize a project's artwork into assets and named slots while keeping placement, visibility, review, and selection independent.

## ADDED Requirements

### Requirement: Create and read assets within a project

An asset SHALL belong to one existing project and SHALL never move to a different project. Creation SHALL assign a canonical UUID v4, revision 1, equal UTC creation and update timestamps at millisecond precision, and no stage. Duplicate names are allowed. The core SHALL support direct reads by asset ID.

#### Scenario: Create two assets with the same name
- **WHEN** a caller creates two assets with the same name under one project and reads them by ID
- **THEN** the records have different IDs, the same project ID, revision 1, and no stage

#### Scenario: Reject creation for an unknown project
- **WHEN** the caller supplies a canonical project ID that does not exist
- **THEN** the core returns `NOT_FOUND` and leaves the watermark unchanged

### Requirement: Validate names and notes before catalog writes

Asset and slot names SHALL be trimmed and use 1–200 UTF-16 code units. Notes SHALL use at most 16384 UTF-16 code units and retain whitespace. Updates SHALL supply a positive `expectedRevision` and at least one of `name` or `notes`. Clients SHALL NOT send unknown keys or modify immutable IDs, stage, or selection with a catalog edit.

#### Scenario: Omit notes on creation and preserve them on edit
- **WHEN** a caller creates an asset or slot without notes, then sets notes containing leading and trailing spaces
- **THEN** creation returns empty notes and the update retains the spaces

#### Scenario: Reject invalid input before the revision check
- **WHEN** a caller provides invalid input, such as a blank name, oversized notes, an unknown field, or no editable fields, and an outdated revision
- **THEN** the core returns `INVALID_REQUEST` with validation issues rather than a revision conflict and writes nothing

### Requirement: Identify slots by normalized name within an asset

A slot SHALL belong to an existing asset and retain its original trimmed name for display and sorting. Its identity SHALL be unique per asset after NFKC, ECMAScript whitespace trimming and collapsing, and default Unicode lowercasing with dotted I and final sigma handling. A slot SHALL start at revision 1 without a selection. The core SHALL support direct reads by slot ID.

#### Scenario: Create slots with the same identity in different assets
- **WHEN** two slots in different assets have names with the same normalized identity
- **THEN** both are created and neither has a selected candidate

#### Scenario: Preserve the existing Unicode lowercase behavior
- **WHEN** a caller creates slots whose names differ only by `İ` versus `i` plus combining dot, by `ΟΣ` versus `ος`, or by the uppercase and lowercase forms of `Ꭰ`, `Ა`, or `𐒰`
- **THEN** each pair conflicts on the same asset, but `İ` and unaccented `i` remain distinct

#### Scenario: Rename without changing the slot's identity
- **WHEN** a caller renames a slot at its current revision and the new name normalizes to the same identity
- **THEN** the rename succeeds and returns the new display name

#### Scenario: Reject a normalized duplicate within the same asset
- **WHEN** a slot is created or renamed to a different slot's normalized identity in the same asset, including through compatibility characters or internal whitespace
- **THEN** the core returns `CONFLICT` with the occupying slot as `current` and writes nothing

#### Scenario: Reject creation for an unknown asset
- **WHEN** the caller supplies a canonical asset ID that does not exist
- **THEN** the core returns `NOT_FOUND` and leaves the watermark unchanged

### Requirement: Revise assets and slots without changing ownership or decisions

A successful asset or slot edit SHALL preserve its parent, creation time, and stage or selection. At the expected revision, the core SHALL increment the revision and write a full snapshot even when the submitted values are unchanged. A supplied name or notes replaces the prior value; an omitted field remains unchanged.

#### Scenario: Apply a partial or unchanged edit
- **WHEN** the expected revision matches and the edit supplies an unchanged name or updates notes only
- **THEN** the returned revision and history advance while any omitted value, stage, or selection remains unchanged

#### Scenario: Reject stale and missing records on edit
- **WHEN** the expected revision is stale or the canonical record ID does not exist
- **THEN** the core returns `CONFLICT` with `expectedRevision` and the full `current` record or `current: null`, respectively, and writes nothing

### Requirement: Place a whole artifact without a review or selection

Placement SHALL accept an existing whole artifact and an existing destination slot, no matter which asset or project owns the artifact. The candidate SHALL start at revision 1, visible and unreviewed. Placement SHALL record candidate history and SHALL NOT change the artifact owner, slot revision, or selection. The same artifact SHALL be placed at most once in a slot, even if the existing candidate is hidden.

#### Scenario: Place an artifact from a different project
- **WHEN** a caller places an artifact owned by another project in a slot with an existing selection
- **THEN** the original owner and slot selection and revision stay the same, and the new candidate is visible and unreviewed at revision 1

#### Scenario: Reject duplicate placement even when the candidate is hidden
- **WHEN** a caller attempts to place the same artifact again in the same slot after hiding its candidate
- **THEN** the core returns `CONFLICT` with the existing candidate as `current` and adds no revision or watermark increment

#### Scenario: Reject placement without an existing destination or artifact
- **WHEN** the destination slot or registered artifact does not exist, including before any artifact can be registered
- **THEN** the core returns `NOT_FOUND` and no catalog or audit data changes

### Requirement: Hide and unhide candidates without purging them

Candidate visibility changes SHALL use the expected candidate revision and write an audited revision, even if visibility already matches. They SHALL preserve the candidate ID, placement, review and slot selection. Slot candidate pages SHALL exclude hidden candidates by default and accept an option that includes them. Reads and history by ID SHALL remain available for hidden candidates.

#### Scenario: Hide and restore a candidate without moving it
- **WHEN** a caller hides a candidate, queries its slot with and without hidden candidates, then unhides it
- **THEN** the default list omits the hidden candidate until unhidden, the inclusive list and direct read still return it, and its history keeps all committed revisions
- **AND** the candidate stays in its original slot at the same placement time with the same review state

#### Scenario: Record an accepted visibility request with the same value
- **WHEN** a caller hides an already hidden candidate with its current revision
- **THEN** visibility stays hidden and the candidate revision, history, and watermark each advance once

#### Scenario: Reject visibility changes at a stale revision
- **WHEN** a caller sends a stale revision to hide or unhide a candidate
- **THEN** the core returns `CONFLICT` with `expectedRevision` and `current` and does not change visibility or history

#### Scenario: Reject visibility changes for a missing candidate
- **WHEN** a caller supplies a canonical candidate ID that does not exist
- **THEN** the core returns `CONFLICT` with `expectedRevision` and `current: null`, and neither history nor the watermark advances

### Requirement: Page through the catalog and its histories

Assets ordered by `(name, id)` SHALL be listable across projects or for one project. Slots SHALL use `(name, id)` within an asset. Candidates SHALL use `(placedAt, id)` within a slot, including rejected and formerly selected candidates unless hidden. Asset, slot, and candidate histories SHALL use ascending revision and return typed snapshots with actor and time and with authority and rationale when present. Pages SHALL follow the `project-catalog` keyset contract.

#### Scenario: Page using the raw display names
- **WHEN** a caller pages a project-filtered asset list or an asset's slot list over names with different capitalization and equal raw asset names
- **THEN** the page order uses each raw name and sorts ties by ID, and the asset list excludes assets in other projects

#### Scenario: Page a candidate history across a write and reopen
- **WHEN** a caller loads a candidate history page and another connection changes that candidate's visibility before the caller reopens the library
- **THEN** the cursor still works and returns the later revision with its original actor, time, and snapshot

#### Scenario: Reject cursors used with different filters
- **WHEN** a caller reuses a cursor for another project, asset, slot, history record, page size, or hidden-record filter
- **THEN** the core returns `INVALID_REQUEST` instead of returning a page for another query

#### Scenario: Read a missing catalog record
- **WHEN** a caller gets an asset, slot, or candidate, or requests its history by a canonical ID that does not exist
- **THEN** the core returns `NOT_FOUND`
