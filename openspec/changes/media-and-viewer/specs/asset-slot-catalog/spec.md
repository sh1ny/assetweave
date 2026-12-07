# Asset and slot catalog delta

## ADDED Requirements

### Requirement: Read candidate counts and newest-first pages for a slot

The core SHALL return separate visible and hidden candidate counts for an existing slot without paging through its records or checking artwork bytes. A desktop candidate page SHALL be ordered by descending `(placedAt, id)` and SHALL follow the existing page and visibility rules. The default candidate order SHALL stay unchanged. (UI-10, UI-20–35, ADR-024.)

#### Scenario: Count all candidates independently of page size
- **WHEN** a caller reads a slot with 10 shown and 2 hidden candidates after loading only its first page
- **THEN** the counts are 10 shown and 2 hidden, while the page excludes hidden candidates unless requested
- **AND** hiding a shown candidate changes the counts to 9 and 3 without changing its placement or review

#### Scenario: Count a page of slot rows without reading artwork
- **WHEN** the desktop requests counts for the slot IDs in a visible navigation page
- **THEN** the bounded batch contains the counts for each requested slot, including zeros for an empty slot
- **AND** damage to a stored image does not change the counts

#### Scenario: Continue at a placement time tie after a write
- **WHEN** a newest-first page ends within a group of placements with equal timestamps and a different process adds a newer candidate
- **THEN** the continuation returns the remaining candidates in descending ID order within that timestamp, without repeating a row from the first page
- **AND** an ascending or differently filtered query refuses that cursor with `INVALID_REQUEST`

#### Scenario: Distinguish an empty slot from a missing slot
- **WHEN** a caller asks for counts on an empty existing slot and a canonical but unknown slot ID
- **THEN** the first returns two zeros and the second returns `NOT_FOUND`
