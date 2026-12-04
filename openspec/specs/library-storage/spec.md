# library-storage Specification

## Purpose
Let the app and MCP process share one local catalog without risking existing library data or recording a partial write.

## Requirements

### Requirement: Resolve the library path

The core SHALL resolve the first configured source in this order: explicit library path, `ASSETWEAVE_DATA_DIR`, the `library` field in `%APPDATA%/AssetWeave/library.json`, and `%LOCALAPPDATA%/AssetWeave`. Every source SHALL supply an absolute path. The core SHALL report an unusable selected source instead of opening a different library.

#### Scenario: Overrides and fallback
- **WHEN** more than one source is configured, or the higher-priority sources are absent
- **THEN** the core resolves the highest-priority configured source

#### Scenario: Unreadable or invalid pointer
- **WHEN** the bootstrap pointer is selected but cannot be read or does not contain an absolute library path
- **THEN** the core returns `SERVICE_UNAVAILABLE` without creating a catalog at the default path

#### Scenario: Explicit or environment path is relative
- **WHEN** the selected explicit path or `ASSETWEAVE_DATA_DIR` is relative
- **THEN** the core returns `SERVICE_UNAVAILABLE` without creating a directory or catalog

### Requirement: Open a compatible catalog

The core SHALL bootstrap schema version 1 for an absent catalog in a new or empty library directory. It SHALL probe an existing catalog read-only before opening it for writing. The core SHALL refuse to open an unsupported catalog or create a missing catalog in any non-empty directory.

AssetWeave SHALL create the catalog before it writes its own metadata files or directories inside a new library.

#### Scenario: Bootstrap and reopen
- **WHEN** the caller opens a new or empty library directory and later reopens it
- **THEN** schema version 1 starts at watermark zero and reopening preserves data
- **AND** the writable connection uses WAL, foreign keys, `synchronous=FULL`, a 5000 ms busy timeout, `trusted_schema=OFF`, and no extension loading
- **AND** SQLite is version 3.51.3 or newer with FTS5 available, and its `lower()` folds only ASCII A–Z

#### Scenario: Refuse an engine that folds non-ASCII letters
- **WHEN** the engine's `lower()` folds a non-ASCII letter
- **THEN** the core returns `SERVICE_UNAVAILABLE` without creating or migrating a catalog

#### Scenario: Recover an interrupted first open
- **WHEN** `catalog.sqlite` is at version 0 with no user schema objects and the folder holds neither `artwork` nor `staging`
- **THEN** the core migrates the catalog to version 1 without discarding any existing files

#### Scenario: Empty catalog beside existing content
- **WHEN** a version-zero catalog has no user schema objects but the folder contains `artwork` or `staging`
- **THEN** the core returns `SERVICE_UNAVAILABLE` without writing to the catalog

#### Scenario: Catalog missing beside existing files
- **WHEN** an existing non-empty directory has no `catalog.sqlite`, whether it contains `artwork`, `staging`, or unrelated data
- **THEN** the core returns `SERVICE_UNAVAILABLE` with a reason and does not create a catalog or touch the existing contents

#### Scenario: Existing catalog cannot be used
- **WHEN** the catalog is newer than supported, unversioned with user schema objects, or unreadable as SQLite
- **THEN** the core returns `SERVICE_UNAVAILABLE` without writing to that catalog

### Requirement: Commit an audited mutation

Each successful mutation SHALL commit the domain write, revision snapshot, one immutable audit event, and a watermark increment of exactly one in the same transaction. The new watermark SHALL be the audit event ID. The audit event SHALL use the core instance's actor and the mutation's single timestamp. Any failure SHALL leave all these values unchanged.

#### Scenario: Audit and revision commit together
- **WHEN** a caller creates or updates a project and another connection reads it
- **THEN** that connection observes the new current row, its corresponding revision and audit event, and the incremented watermark together
- **AND** the audit event holds the before and after values, with a null before value on creation

#### Scenario: Failure rolls back the transaction
- **WHEN** a mutation fails after it allocates an event ID and writes a domain row and revision
- **THEN** the caller receives an error and the domain row, revision history, audit history, and watermark remain as they were before the mutation

#### Scenario: Records and history cannot be purged
- **WHEN** an operation attempts to delete a project or rewrite or delete an audit event or project revision in SQLite
- **THEN** SQLite rejects the operation and retains the original records

### Requirement: Return a bounded error envelope

Core errors SHALL serialize as `{error: {code, message, ...}}`. The only optional fields are `issues`, `expectedRevision`, `current`, `alternatives`, `alternativesTruncated`, `alternativesQuery`, and `watermark`. Unset fields SHALL be omitted; a conflict can explicitly report `current: null`. Unexpected failures SHALL return a generic `SERVICE_UNAVAILABLE` without a stack trace, SQL, or local path.

#### Scenario: Encode a validation error
- **WHEN** a validation error is serialized
- **THEN** the envelope includes `INVALID_REQUEST`, a message, and issue objects with dotted `path` and `message` fields, with no fields for unrelated error types

#### Scenario: Hide internal error details
- **WHEN** an unexpected storage failure contains a local path or SQL
- **THEN** the returned error uses the generic message and exposes neither detail

#### Scenario: Write lock is unavailable
- **WHEN** a write cannot acquire the SQLite write lock before the busy timeout
- **THEN** the core returns `SERVICE_UNAVAILABLE` with the message `The library is busy; nothing was changed.`
- **AND** the catalog and its watermark remain unchanged by the attempted write
