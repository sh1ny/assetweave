# artwork-decisions Specification

## Purpose

Record how people review artwork, select candidates for slots, and set asset stages. Preserve what changed and the authority behind each decision.

## Requirements

### Requirement: Retain the human authority for every decision

The core SHALL take the actor from its open channel. `app` SHALL reject a supplied instruction and record a synthesized action with channel `app`. `agent` SHALL require a human instruction, trim it, and record channel `reported`. Stored text, including earlier instructions and artwork metadata, SHALL NOT satisfy that requirement. Authority SHALL retain recorder and time. Instructions and rationale SHALL each be bounded by 16384 UTF-16 code units; rationale SHALL retain whitespace.

#### Scenario: Record an app action and an agent instruction
- **WHEN** the app approves a candidate without an instruction and an agent later makes a decision with an instruction and a rationale
- **THEN** the app decision records `App action: review candidate <id> as approved` and actor `app`
- **AND** the agent decision records the trimmed instruction, actor `agent`, and the rationale as supplied
- **AND** the app's authority channel is `app` and the agent's is `reported`

#### Scenario: Refuse a missing or blank agent instruction
- **WHEN** an agent submits a well-formed decision without an instruction or supplies only whitespace
- **THEN** the request returns `MISSING_AUTHORITY` with `An agent must retain the explicit human instruction authorizing this decision.` before checking revisions
- **AND** no history, authority, or watermark changes

#### Scenario: Do not substitute stored text for a new instruction
- **WHEN** an agent submits a decision without an instruction for a candidate whose artifact metadata and earlier decisions contain instruction text
- **THEN** the request returns `MISSING_AUTHORITY` and no history, authority, or watermark changes

#### Scenario: Reject caller-supplied app authority and oversized text
- **WHEN** an app decision supplies an instruction, or any decision supplies a trimmed instruction or rationale above its limit
- **THEN** the request returns `INVALID_REQUEST` with the applicable issue path and writes nothing

### Requirement: Review a candidate without implicitly selecting it

A review SHALL accept any next state (`unreviewed`, `reviewed-undecided`, `approved`, `rejected`) from any current state. It SHALL require `expectedCandidateRevision`, increment the candidate revision, preserve placement and visibility, and write the previous and next states. Several candidates in a slot MAY be approved. A review SHALL NOT change selection except through a rejection disposition.

#### Scenario: Record repeated and independent reviews
- **WHEN** a caller approves two candidates in one slot, approves one again at its current revision, then reviews it as `unreviewed`
- **THEN** each review has its own new candidate revision and history row, neither candidate is implicitly selected, and the slot revision does not change

#### Scenario: Reject a stale or missing reviewed candidate
- **WHEN** a caller with valid authority names a stale candidate revision or a missing reviewed candidate
- **THEN** the request returns `CONFLICT` with the expected revision and the full current candidate or `current: null`
- **AND** it writes no snapshot, decision, authority, or audit event

### Requirement: Require an explicit disposition when rejecting the selected candidate

A review that rejects the selected candidate SHALL require `expectedSlotRevision` and `keep`, `clear`, or `replace`. Only a rejection SHALL accept a slot guard; only a selected rejection SHALL accept a disposition. Only `replace` SHALL accept and require another candidate in the slot and its expected revision. The core SHALL check candidate, supplied slot, then replacement existence and revision, followed by disposition applicability and replacement slot and identity.

#### Scenario: Keep a rejected candidate selected
- **WHEN** the caller rejects the selected candidate with `keep` and both revisions match
- **THEN** the candidate is rejected, the review records `keep`, and the slot revision, selection, and selection history stay unchanged

#### Scenario: Clear or replace as part of the rejection
- **WHEN** the caller rejects the selected candidate with `clear` or with `replace` and a valid replacement at its current revision
- **THEN** the slot selects nothing or the replacement, respectively, and its revision increases once without reviewing the replacement
- **AND** the review and selection rows, both catalog snapshots, and one authority refer to the same audit event

#### Scenario: Reject an incomplete or inapplicable disposition
- **WHEN** a caller omits the disposition or slot revision on a selected rejection, supplies a disposition when the candidate is not selected, or supplies incompatible fields
- **THEN** the request returns `INVALID_REQUEST` and no review or selection commits

#### Scenario: Check disposition applicability before replacement membership
- **WHEN** a caller supplies `replace` for a non-selected candidate or omits `expectedSlotRevision` for a selected rejection, and names a current replacement in another slot
- **THEN** the request returns `INVALID_REQUEST` for the disposition or missing slot revision, not a wrong-slot conflict
- **WHEN** the caller supplies a stale slot or replacement revision instead
- **THEN** the revision conflict takes precedence and nothing is written

#### Scenario: Refuse a replacement or slot mismatch
- **WHEN** a replacement is the reviewed candidate, belongs to another slot, or is stale, or the supplied slot revision is stale
- **THEN** the request returns `CONFLICT` with the relevant current record and writes nothing
- **WHEN** the named replacement does not exist
- **THEN** the request returns `NOT_FOUND` and writes nothing

### Requirement: Select or clear one candidate per slot

A selection SHALL require `expectedSlotRevision`. Selecting SHALL also require `expectedCandidateRevision` and a candidate in that slot, independent of review state and visibility. Clearing SHALL NOT accept a candidate revision. Each accepted request SHALL advance the slot revision and record the previous and next candidate and artifact identities, even when they match.

#### Scenario: Select a rejected candidate and clear the slot
- **WHEN** a caller selects a rejected candidate, selects it again at the current revisions, and then clears at the current slot revision
- **THEN** each request appends one selection at the new slot revision and the candidate's review state and revision never change

#### Scenario: Refuse stale, absent, or cross-slot targets
- **WHEN** the slot is missing or stale, the named candidate revision is stale, or the candidate belongs to a different slot
- **THEN** the request returns `CONFLICT` with the relevant current record or `current: null` for a missing slot and writes nothing
- **WHEN** the named candidate does not exist
- **THEN** the request returns `NOT_FOUND` and writes nothing

#### Scenario: Read slot decision state without writing
- **WHEN** the caller reads the decision state of a slot with or without a selection
- **THEN** it returns the slot and its selected candidate or `null` from one catalog snapshot, regardless of the candidate's visibility
- **AND** the read does not advance the watermark

### Requirement: Change stage only through a human decision

A stage decision SHALL require `expectedAssetRevision` and a trimmed free-text stage of 1–200 UTF-16 code units, or `null` to clear. It SHALL record the previous and next stage and advance the asset revision even when the value is unchanged. Capture, catalog edits, and viewing SHALL NOT infer stage or create a stage decision.

#### Scenario: Set and clear a stage
- **WHEN** the app sets a stage from padded text and an agent later clears it with a reported instruction
- **THEN** the asset first shows the trimmed stage and then `null`, and both changes appear with their authority in stage history after reopen

#### Scenario: Refuse an invalid or stale stage decision
- **WHEN** a stage exceeds 200 code units after trimming or is blank, or a revision is stale or points to a missing asset
- **THEN** the core returns `INVALID_REQUEST` for the text or `CONFLICT` for the revision with the matching current record or `current: null`, respectively, and writes nothing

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
- **WHEN** a caller requests decision state or history for a missing parent, or reuses a history cursor for a different parent, history kind, or limit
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

### Requirement: Commit decisions and audit atomically

A decision SHALL check input shape before authority, then check optimistic revisions and apply state-dependent rules under the write lock. One commit SHALL retain one authority, one audit event with before and after values and optional rationale, and all affected decision rows and catalog snapshots. The catalog SHALL keep decision history immutable.

#### Scenario: One concurrent decision wins across channels
- **WHEN** an app process and an agent process review the same candidate from the same revision
- **THEN** exactly one review commits and the other returns `CONFLICT` with the winner's current revision
- **AND** there is one new authority, one audit event, and one watermark increment

#### Scenario: A late transaction failure leaves no partial decision
- **WHEN** a storage error interrupts a rejection with a selection change before the audit commit
- **THEN** candidate and slot state, both histories and snapshots, authority, audit, and watermark remain as they were before the request

#### Scenario: History cannot be rewritten
- **WHEN** a catalog writer attempts to update, delete, or replace a retained decision history row
- **THEN** the catalog refuses and preserves the original decision and its audit reference

### Requirement: Keep decision and artwork operations independent

Capture, candidate placement, catalog edits, and reads SHALL NOT review, select, or set stage. Decisions SHALL NOT write artwork, provenance, or another slot's state.

#### Scenario: Capture and rename without making decisions
- **WHEN** a caller captures artwork into a slot, renames the asset and slot, and reads the placed artwork
- **THEN** the candidate is `unreviewed`, the slot has no selection, the asset's stage is `null`, and all three decision histories are empty

#### Scenario: Rejecting source artwork leaves its dependents intact
- **WHEN** a caller rejects a selected source candidate and changes its slot selection, while a dependent artifact is selected in another slot
- **THEN** the dependent's recorded input, review, selection, and verified artwork bytes stay unchanged

### Requirement: Upgrade existing libraries without rewriting catalog records

Opening a supported earlier library SHALL add the decision histories without changing existing catalog state, snapshots, authority, or audit rows. The core SHALL refuse a catalog that claims the new version without its required tables.

#### Scenario: Upgrade a library with existing catalog records
- **WHEN** a library at the preceding shipped schema version with an asset, slot, and candidate is opened by the new build
- **THEN** it opens on the new version with its existing stage, review, selection, revisions, authority, and audit unchanged
- **AND** the decision histories start empty and a subsequent decision succeeds

#### Scenario: Reject a catalog that advertises a missing history table
- **WHEN** a catalog claims the decision schema version but lacks one of its decision history tables
- **THEN** opening returns `SERVICE_UNAVAILABLE` without writing to that catalog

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
