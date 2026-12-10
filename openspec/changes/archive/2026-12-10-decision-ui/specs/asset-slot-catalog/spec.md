# Catalog overview reads

## ADDED Requirements

### Requirement: Read catalog overview metadata for a bounded window

A project overview read SHALL return the project asset count, complete slot and selection counts for up to 50 requested assets, each asset's first selected artwork, and selection previews for a caller-chosen number, at most 24, of its leading slots in catalog order. An asset overview read SHALL return the asset slot count, shown and hidden candidate counts and selected artwork for up to 50 requested slots. Both SHALL read a catalog snapshot and SHALL NOT read artwork bytes or write the catalog.

#### Scenario: Count records beyond the loaded page and resolve a hidden selection
- **WHEN** a caller requests summaries for a catalog window and a visible asset has more slots than the app has loaded, including a selection whose placement is hidden
- **THEN** the asset's counts cover all its slots, its representative artwork comes from the first selected slot in catalog order, and requested slot summaries identify their selected artwork even if its placement is hidden
- **AND** an empty slot has zero candidates and no selection, and a damaged image does not change any count
- **AND** the slot selection previews distinguish a slot with no selection from a selected slot and do not change totals

#### Scenario: Reject an invalid overview window without returning partial counts
- **WHEN** a caller supplies more than 50 records, asks for more than 24 previews per asset, or supplies an ID outside the requested parent
- **THEN** the first two return `INVALID_REQUEST` and the third returns `NOT_FOUND`, without partial summaries or a watermark change
