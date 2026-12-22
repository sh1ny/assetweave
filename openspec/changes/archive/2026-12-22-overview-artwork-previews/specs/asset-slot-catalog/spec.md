# asset-slot-catalog

## ADDED Requirements

### Requirement: Return the newest eligible candidate where nothing is selected

In a catalog overview read, a requested slot with no selection, and a requested asset with no selection in any slot, SHALL also return its newest candidate that is neither hidden nor rejected, if one exists, in a field separate from the selection.

#### Scenario: Return the newest eligible candidate where nothing is selected
- **WHEN** a slot has no selection, its newest candidate is hidden, its second newest is rejected, and older candidates are neither
- **THEN** the slot summary has no selection and names the newest of the older candidates, with its artwork and recorded name
- **AND** if no slot of the asset has a selection, the asset summary names the most recently placed eligible candidate across all its slots, including slots the caller did not request
- **AND** candidates placed at the same time are ordered by ID, as in the slot grid

#### Scenario: Return no fallback when it does not apply
- **WHEN** a slot has a selection, or every candidate in a slot is hidden or rejected, or a slot is empty
- **THEN** that slot summary names no unselected candidate
- **AND** an asset with a selection in any slot names no unselected candidate, and the slot selection previews stay empty for slots with no selection
