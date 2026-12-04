# Project catalog delta

## MODIFIED Requirements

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
