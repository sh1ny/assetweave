# Library storage delta

## MODIFIED Requirements

### Requirement: Open a compatible catalog

The core SHALL bootstrap a new or empty library through the current schema version. It SHALL probe an existing catalog read-only before opening it for writing. The core SHALL refuse to open an unsupported catalog or create a missing catalog in any non-empty directory.

AssetWeave SHALL create the catalog before it writes its own metadata files or directories inside a new library.

#### Scenario: Bootstrap and reopen
- **WHEN** the caller opens a new or empty library directory and later reopens it
- **THEN** the current schema starts at watermark zero and reopening preserves data
- **AND** the writable connection uses WAL, foreign keys, `synchronous=FULL`, a 5000 ms busy timeout, `trusted_schema=OFF`, and no extension loading
- **AND** SQLite is version 3.51.3 or newer with FTS5 available, and its `lower()` folds only ASCII A–Z

#### Scenario: Refuse an engine that folds non-ASCII letters
- **WHEN** the engine's `lower()` folds a non-ASCII letter
- **THEN** the core returns `SERVICE_UNAVAILABLE` without creating or migrating a catalog

#### Scenario: Recover an interrupted first open
- **WHEN** `catalog.sqlite` is at version 0 with no user schema objects and the folder holds neither `artwork` nor `staging`
- **THEN** the core migrates the catalog to the current schema without discarding any existing files

#### Scenario: Empty catalog beside existing content
- **WHEN** a version-zero catalog has no user schema objects but the folder contains `artwork` or `staging`
- **THEN** the core returns `SERVICE_UNAVAILABLE` without writing to the catalog

#### Scenario: Catalog missing beside existing files
- **WHEN** an existing non-empty directory has no `catalog.sqlite`, whether it contains `artwork`, `staging`, or unrelated data
- **THEN** the core returns `SERVICE_UNAVAILABLE` with a reason and does not create a catalog or touch the existing contents

#### Scenario: Existing catalog cannot be used
- **WHEN** the catalog is newer than supported, unversioned with user schema objects, or unreadable as SQLite
- **THEN** the core returns `SERVICE_UNAVAILABLE` without writing to that catalog

## ADDED Requirements

### Requirement: Preserve M1 data on upgrade

The core SHALL upgrade a shipped schema version 1 catalog in place. The update SHALL leave existing project data, project history, audit events, and the watermark unchanged. The core SHALL commit the new catalog structures and schema version in the same transaction.

The shipped `0001_v1.dart` migration SHALL remain unchanged. Later schema versions SHALL add new numbered migrations.

#### Scenario: Upgrade a populated M1 library
- **WHEN** a caller opens a schema version 1 library with projects and revision history
- **THEN** the original records, history, and watermark remain available and the caller can create an asset under an existing project

#### Scenario: Refuse a catalog with a missing table for its advertised version
- **WHEN** a catalog claims the current version but lacks a catalog table required by that version
- **THEN** the core returns `SERVICE_UNAVAILABLE` and does not change the catalog

### Requirement: Retain catalog records and their revision history

The catalog database SHALL prevent deletion or replacement of assets, slots, candidates and their revision rows. It SHALL keep record IDs, asset or slot ownership, candidate placement, and original creation or placement times immutable. Catalog edits SHALL append revision snapshots without rewriting prior snapshots.

#### Scenario: Append a revision while retaining the original
- **WHEN** a caller successfully edits an asset or slot, or changes candidate visibility
- **THEN** the prior snapshot is unchanged and the new revision can be read from history

#### Scenario: Reject purging, replacement, or identity edits
- **WHEN** a SQL write attempts to delete or replace a retained record or snapshot, including replacement via slot name identity or candidate placement, or to change an immutable identity field
- **THEN** SQLite rejects the write and the original rows and their history remain unchanged
