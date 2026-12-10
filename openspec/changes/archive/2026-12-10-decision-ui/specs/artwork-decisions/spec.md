# Artwork decision history ordering

## ADDED Requirements

### Requirement: Page decisions newest first on request

Decision histories SHALL support an opt-in descending revision order for candidate reviews, slot selections and asset stage history. Cursors SHALL be bound to the order as well as the existing owner, kind and limit. Default order and existing ascending cursors SHALL remain unchanged.

#### Scenario: Continue from the newest decisions after another write
- **WHEN** a caller reads a newest-first page and another decision for the same record commits before the caller continues
- **THEN** the first page starts at the latest revision it read, and the next page contains only older revisions, once each, with the same decision metadata as ascending history
- **AND** a fresh first page includes the new decision

#### Scenario: Refuse a cursor from the opposite order
- **WHEN** a caller submits a newest-first cursor to an ascending query or submits an ascending cursor to a newest-first query
- **THEN** the core returns `INVALID_REQUEST` without writing any records

### Requirement: Suggest stages recently entered in the library

The core SHALL offer a read-only list of up to 20 distinct non-null stages recently set in the library, newest first. It SHALL draw suggestions from at most the 50 newest stage decisions. The app SHALL still accept free text, independent of the suggestion list.

#### Scenario: Suggest distinct recent stages across assets
- **WHEN** different assets have recent stage decisions with repeated values, clears and more than 20 distinct values
- **THEN** the read returns at most 20 distinct stage values, each ordered by its latest occurrence within the 50-decision window
- **AND** the watermark is unchanged

#### Scenario: No suggestion before any stage is set
- **WHEN** the library has no recent non-null stage decisions
- **THEN** the read returns an empty list and the stage editor still accepts a valid new value
