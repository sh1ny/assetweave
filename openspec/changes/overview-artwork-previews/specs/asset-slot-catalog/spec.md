# asset-slot-catalog

## MODIFIED Requirements

### Requirement: Read catalog overview metadata for a bounded window

A project overview read SHALL return the project asset count, complete slot and selection counts for up to 50 requested assets, each asset's first selected artwork, and selection previews for a caller-chosen number, at most 24, of its leading slots in catalog order. An asset overview read SHALL return the asset slot count, shown and hidden candidate counts and selected artwork for up to 50 requested slots. A requested slot with no selection, and a requested asset with no selection in any slot, SHALL also return its newest candidate that is neither hidden nor rejected, if one exists, in a field separate from the selection. Both SHALL read a catalog snapshot and SHALL NOT read artwork bytes or write the catalog.

#### Scenario: Count records beyond the loaded page and resolve a hidden selection
- **WHEN** a caller requests summaries for a catalog window and a visible asset has more slots than the app has loaded, including a selection whose placement is hidden
- **THEN** the asset's counts cover all its slots, its representative artwork comes from the first selected slot in catalog order, and requested slot summaries identify their selected artwork even if its placement is hidden
- **AND** an empty slot has zero candidates and no selection, and a damaged image does not change any count
- **AND** the slot selection previews distinguish a slot with no selection from a selected slot and do not change totals

#### Scenario: Return the newest eligible candidate where nothing is selected
- **WHEN** a slot has no selection, its newest candidate is hidden, its second newest is rejected, and older candidates are neither
- **THEN** the slot summary has no selection and names the newest of the older candidates, with its artwork and recorded name
- **AND** if no slot of the asset has a selection, the asset summary names the most recently placed eligible candidate across all its slots, including slots the caller did not request
- **AND** candidates placed at the same time are ordered by ID, as in the slot grid

#### Scenario: Return no fallback when it does not apply
- **WHEN** a slot has a selection, or every candidate in a slot is hidden or rejected, or a slot is empty
- **THEN** that slot summary names no unselected candidate
- **AND** an asset with a selection in any slot names no unselected candidate, and the slot selection previews stay empty for slots with no selection

#### Scenario: Reject an invalid overview window without returning partial counts
- **WHEN** a caller supplies more than 50 records, asks for more than 24 previews per asset, or supplies an ID outside the requested parent
- **THEN** the first two return `INVALID_REQUEST` and the third returns `NOT_FOUND`, without partial summaries or a watermark change
