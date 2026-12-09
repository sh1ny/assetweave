# Artwork decisions

## MODIFIED Requirements

### Requirement: Expose decision results and histories through the core and app service

Decision results SHALL expose the written record and the matching typed decision. A review SHALL also return slot decision state if the reviewed candidate was selected before the review, and a selection decision only for `clear` or `replace`. No request or result SHALL expose clip or playback fields. Reads SHALL NOT write reviews, stage decisions, or selections. Results that record a selection SHALL include its post-commit export outcome, or `null` when the project has no game link.

#### Scenario: Return the audit reference for a committed selection write
- **WHEN** the app service selects a candidate or rejects the selected candidate with `clear` or `replace`
- **THEN** the result returns the updated slot decision state and its selection decision with the audit event ID
- **WHEN** a review keeps the selected candidate or reviews a candidate outside the selection
- **THEN** the review result has no selection decision

#### Scenario: Page decision history across changes and reopen
- **WHEN** a caller pages reviews for a candidate, selections for a slot, or stage decisions for an asset
- **THEN** entries are in ascending revision order with the previous and next values, audit event ID, actor, time, authority, and rationale
- **AND** each revision matches the corresponding catalog snapshot; unrelated catalog changes do not become decisions
- **AND** a query-bound continuation works across writes and library reopen under the shared keyset contract

#### Scenario: Reject an invalid history request
- **WHEN** the caller requests decision state or history for a missing parent, or reuses a history cursor for a different parent, history kind, or limit
- **THEN** the core returns `NOT_FOUND` for the missing parent or `INVALID_REQUEST` for the cursor mismatch without writing anything

#### Scenario: Return an export outcome without undoing selection
- **WHEN** a linked slot commits a selection but exporting it fails or finds a modified target
- **THEN** the result returns the committed decision, its audit event ID, and the export outcome
- **AND** the selection and its authority are committed before export starts
- **AND** the slot remains on the committed selection rather than rolling it back

#### Scenario: Keep a decision durable while waiting to export
- **WHEN** a selection commits but its post-commit export reaches the slot lock deadline
- **THEN** the asynchronous result contains the committed decision, its audit event ID, and `export.status = pending`
- **AND** another connection can read the durable selection before the result completes
