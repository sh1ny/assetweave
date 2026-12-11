# Slot footprints

## ADDED Requirements

### Requirement: Keep a game-size footprint for each slot

The library SHALL store a width and height in whole tiles for each slot, defaulting to 1 × 1. An explicit revision-guarded footprint edit SHALL store both integers together, from 1 to 64 inclusive. The edit SHALL NOT change the slot's selection, decisions, or export target.

#### Scenario: Edit and reopen one slot's footprint
- **WHEN** a caller saves a 1 × 2 footprint and later reopens the library
- **THEN** that slot has a 1 × 2 footprint, other slots retain their own footprints, and the slot's revision, selected candidate and export target are unchanged
- **AND** the changed save records one `slot-footprint` audit event and advances the watermark once

#### Scenario: Do not write identical settings or let a first save overwrite another
- **WHEN** two callers read the default footprint at revision 0 and one commits an edit
- **THEN** the other caller receives `CONFLICT` if it submits revision 0; the slot revision is unchanged
- **AND** repeating the stored dimensions with the current revision leaves the revision, audit and watermark unchanged

#### Scenario: Reject invalid or stale footprint edits
- **WHEN** width or height is below 1 or above 64, or the observed footprint revision is stale
- **THEN** the core returns `INVALID_REQUEST` or `CONFLICT`, respectively; neither dimension is saved, the watermark does not advance, and no export starts
