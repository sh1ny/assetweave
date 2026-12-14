# project-catalog Specification

## Purpose
Give both AssetWeave adapters the same project records, revision history, and paging contract.

## Requirements

### Requirement: Create and read projects

The core SHALL create projects with a canonical UUID v4, revision 1, and matching UTC creation and update timestamps at millisecond precision. Project names SHALL be trimmed and use 1–200 UTF-16 code units. Duplicate names are allowed. Notes SHALL use at most 16384 UTF-16 code units and retain whitespace. The core SHALL read projects by ID.

#### Scenario: Create and get by ID
- **WHEN** a caller creates projects with the same trimmed name and reads each by ID
- **THEN** each has a different ID, starts at revision 1, and returns its own notes without trimming

#### Scenario: Invalid project input
- **WHEN** a caller sends an unknown key, a blank or oversized name, or oversized notes
- **THEN** the core returns `INVALID_REQUEST` with validation issues and writes nothing

#### Scenario: Missing project read
- **WHEN** a caller gets a project or requests its history by a valid ID that does not exist
- **THEN** the core returns `NOT_FOUND`

#### Scenario: Replay a desktop setup project creation
- **WHEN** desktop setup creates a project using its reserved canonical UUID v4 and repeats the same creation at revision 1
- **THEN** the first call writes one audited project at that UUID and the second returns that record
- **AND** replay does not add another revision, audit record, or watermark advance

#### Scenario: Refuse replay over a changed project
- **WHEN** a reserved ID is invalid, an existing row at the ID has different values or has advanced beyond revision 1, or an MCP caller supplies a reserved ID
- **THEN** that call returns `INVALID_REQUEST` for invalid input or `CONFLICT` for an existing different or modified row
- **AND** no project, revision, or watermark changes

### Requirement: Update projects at the expected revision

A project update SHALL provide a positive `expectedRevision` and at least one of `name` or `notes`. Each successful update SHALL keep the ID and creation time, increment the revision, and record a snapshot even when the submitted values are unchanged. The core SHALL validate input before checking the revision inside the write transaction.

#### Scenario: Apply a partial or unchanged update
- **WHEN** the current revision matches and a caller sends only a name or only notes, including an unchanged value
- **THEN** the update preserves the omitted field and advances the revision and its history

#### Scenario: Reject a stale revision
- **WHEN** another caller updates the project before a write with an older `expectedRevision`
- **THEN** the writer receives `CONFLICT` with its `expectedRevision` and the full `current` record
- **AND** the stale write adds no history and does not advance the watermark

#### Scenario: Reject an update to a missing project
- **WHEN** a caller updates a valid project ID that does not exist
- **THEN** the core returns `CONFLICT` with its `expectedRevision` and `current: null`, and writes nothing

#### Scenario: Validate before checking the revision
- **WHEN** an update has a stale revision and the body is invalid
- **THEN** the caller receives `INVALID_REQUEST`, not `CONFLICT`

### Requirement: Page through projects and project history

Project lists SHALL sort by SQLite `(lower(name), name, id)` ascending with ASCII-only `lower()` and binary tie-breaks, and project history by revision ascending. History SHALL return typed snapshots with actor and time and with authority and rationale when present. Both lists SHALL return `{items, nextCursor, watermark}` from one read snapshot, accept limits 1–50 with a default of 20, and return a null cursor at the end.

#### Scenario: Read a bounded page
- **WHEN** more matching rows exist than the requested limit, including projects with case variants and duplicate names
- **THEN** the page returns exactly the limit with a continuation cursor, ordered by lowercase name, then original name, then ID
- **AND** the last page returns a null cursor

#### Scenario: Do not fold non-ASCII letters
- **WHEN** a caller pages over `Éz`, `éA` and `éa`
- **THEN** the project order is `Éz`, `éA`, `éa`

#### Scenario: Read immutable history during writes
- **WHEN** a caller reads project history and another connection appends a revision between pages
- **THEN** the caller sees each revision after the cursor exactly once, in ascending order, with its original snapshot, actor, and timestamp

#### Scenario: Reject an invalid page limit
- **WHEN** the limit is below 1, above 50, or not an integer
- **THEN** the core returns `INVALID_REQUEST` with an issue for `limit`

#### Scenario: Reject a malformed or mismatched cursor
- **WHEN** the cursor is malformed, exceeds 65536 characters, or belongs to the former binary project order or a different query, project, or limit
- **THEN** the core returns `INVALID_REQUEST` with the message `Invalid continuation cursor.`

### Requirement: Continue paging across writes

A continuation cursor SHALL be plain base64url keyset data bound to the query identity and limit. It SHALL encode the last sort key, not the watermark, and SHALL need no signing key. The same cursor SHALL work on a reopened connection. The core SHALL not promise snapshot isolation across pages.

#### Scenario: Resume after restarting and inserting a row
- **WHEN** a caller closes the library between pages and another connection inserts a project after the cursor position under the lowercase name order
- **THEN** the reopened library can continue with the same cursor and include the new project

#### Scenario: Rename across the cursor position
- **WHEN** one unread project is renamed to sort before the cursor and a previously read project is renamed to sort after it
- **THEN** continuing from the cursor skips the first and returns the second again
- **AND** a refresh from the first page sees both projects in their new positions
