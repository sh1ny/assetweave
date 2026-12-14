# library-storage Specification

## Purpose
Let the app and MCP process share one local catalog without risking existing library data or recording a partial write.

## Requirements

### Requirement: Resolve the library path

The core SHALL select the first configured source: explicit path, `ASSETWEAVE_DATA_DIR`, `%APPDATA%/AssetWeave/library.json`, then `%LOCALAPPDATA%/AssetWeave`. It SHALL report a non-absolute or unusable selection without falling back. The pointer, the environment override, and project-bound MCP launches SHALL require an existing catalog. Explicit wizard creation at the override path SHALL require an existing, empty, eligible folder.

#### Scenario: Overrides and fallback
- **WHEN** more than one source is configured, or the higher-priority sources are absent
- **THEN** the core resolves the highest-priority configured source

#### Scenario: Unreadable or invalid pointer
- **WHEN** the bootstrap pointer is selected but cannot be read or does not contain an absolute library path
- **THEN** the core returns `SERVICE_UNAVAILABLE` without creating a catalog at the default path

#### Scenario: Explicit or environment path is relative
- **WHEN** the selected explicit path or `ASSETWEAVE_DATA_DIR` is relative
- **THEN** the core returns `SERVICE_UNAVAILABLE` without creating a directory or catalog

#### Scenario: Do not recreate a saved library
- **WHEN** an open uses the bootstrap pointer or `ASSETWEAVE_DATA_DIR`, a project-bound MCP launch names the library explicitly, or a desktop owner reopens its catalog, and the folder or catalog no longer exists
- **THEN** the core returns `SERVICE_UNAVAILABLE` with a path-free missing-library reason and creates no library, catalog, or coordination files
- **AND** neither the pointer nor the default directory changes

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

### Requirement: Check the Windows library location before opening

The core SHALL check every Windows library open before creating the library directory or opening SQLite, even after a preview. It SHALL NOT write during the check and SHALL use the canonical directory for library I/O. It SHALL refuse unsafe volumes or paths, unavailable parents, and locations in the ZIP root, using Windows case-insensitive comparisons. A refusal SHALL return path-free `SERVICE_UNAVAILABLE` without fallback. The core SHALL NOT inspect or change permissions.

#### Scenario: Open a canonical fixed-drive location
- **WHEN** a caller selects a permitted folder with an existing parent on a fixed drive, using a path with redundant segments
- **THEN** the core opens the canonical location and creates a catalog there if needed

#### Scenario: Refuse unsafe volume paths
- **WHEN** the selected path is a drive or volume root, UNC share, device path, or on a mapped, removable, or otherwise non-fixed volume
- **THEN** the core refuses the location before opening or writing a catalog

#### Scenario: Refuse an unavailable parent or non-directory target
- **WHEN** the selected library's parent is missing, is a file, or cannot be read, or the selected library is an existing file
- **THEN** the core refuses the location and does not create the parent or a catalog

#### Scenario: Protect both executables' install directory
- **WHEN** the canonical library location is the install root or a folder inside it, for either executable in the ZIP layout
- **THEN** the core refuses the location but accepts a permitted sibling with the same name prefix

#### Scenario: Check the effective directory behind an alias
- **WHEN** an existing directory or parent accessed through a Windows alias leads to a forbidden location
- **THEN** the core refuses the location and does not write through the alias

#### Scenario: Normalize dot segments before checking a forbidden directory
- **WHEN** a selected path with `..` segments normalizes to a forbidden directory
- **THEN** the core refuses it without creating or opening a catalog

#### Scenario: Refuse a location with no canonical drive-letter path
- **WHEN** the effective directory cannot be canonicalized to a drive-letter path, including a fixed volume that has no drive-letter path
- **THEN** the core refuses the location before opening or writing a catalog

### Requirement: Check Windows sync roots

The Windows check SHALL refuse folders equal to or inside a registered `SyncRootManager` root or a folder named by `OneDrive`, `OneDriveConsumer`, or `OneDriveCommercial`. When sync-root discovery is incomplete, the check SHALL still refuse any known sync root. For a location that passes its other checks and does not match a known root, it SHALL return a non-blocking warning with no local path. It SHALL NOT treat an empty successful enumeration as incomplete.

#### Scenario: Refuse all known sync roots
- **WHEN** a candidate is a known sync root or its descendant, including a case variant or a root found before an enumeration failure
- **THEN** the core refuses the location but does not refuse a permitted sibling with the same name prefix

#### Scenario: Report an incomplete check without blocking a permitted folder
- **WHEN** registry discovery is incomplete and a candidate passes all location rules that can be checked
- **THEN** the result permits the candidate and carries a warning that registered sync roots could not all be checked

#### Scenario: Check roots without resolving remote ones
- **WHEN** a configured root is UNC or on a non-fixed drive, or a fixed-local root cannot be read
- **THEN** the check keeps any lexical match, does not resolve UNC or non-fixed-drive roots, and treats the unreadable fixed-local root as incomplete

#### Scenario: Report no warning after an empty successful enumeration
- **WHEN** sync-root discovery completes and finds no roots, and a candidate passes all other location rules
- **THEN** the check permits the candidate without a warning

### Requirement: Refuse unsafe content roots at open

On Windows the core SHALL inspect the requested library directory before canonicalization and SHALL refuse a reparse point at that directory. It SHALL also refuse a reparse point or non-directory at `staging` or `artwork` in the canonical library. Refusal SHALL occur before SQLite opens or library data is changed and return path-free `SERVICE_UNAVAILABLE`. Missing store directories SHALL NOT block open. (PROF-8, SEC-3.)

#### Scenario: Open with unused or existing content roots
- **WHEN** a caller opens a permitted library with absent or ordinary content directories
- **THEN** the catalog opens normally

#### Scenario: Refuse an alias before opening its target
- **WHEN** the requested library itself is a Windows junction or symlink to a permitted folder
- **THEN** the core refuses it without creating or changing a catalog at the target

#### Scenario: Refuse an unsafe store directory
- **WHEN** either content root is a junction, symlink, other reparse point, or non-directory
- **THEN** the core refuses the library without following the entry or modifying its target

### Requirement: Exclude other processes during migration

A schema-changing open SHALL take an exclusive per-library migration lock for no longer than the migration work and recheck the schema under that lock. It SHALL obtain exclusive SQLite access before changing the schema and commit the migration and version together. No process SHALL hold either lock after startup. A blocked upgrade SHALL return path-free `SERVICE_UNAVAILABLE` without changing the catalog.

#### Scenario: Another opener finishes the migration first
- **WHEN** two processes open a library that needs migration and one completes the migration before the other takes the migration lock
- **THEN** the second process opens the migrated catalog without rerunning the migration

#### Scenario: Another process is still migrating
- **WHEN** another app or MCP process is attempting to open a catalog during a coordinated migration
- **THEN** it waits within the migration-lock deadline, then checks the committed catalog before opening it
- **AND** if the wait expires, it returns `SERVICE_UNAVAILABLE` without a path and does not change the catalog or break the lock

#### Scenario: A legacy process remains connected
- **WHEN** an older app or MCP process, including one that predates the migration lock, still has the catalog open during a schema-changing upgrade
- **THEN** the upgrade fails with `SERVICE_UNAVAILABLE` and tells the caller to close other AssetWeave app or MCP processes and try again, without showing a path
- **AND** the catalog remains usable at the old version and a new open can migrate after the other process exits

#### Scenario: A migrator dies before commit
- **WHEN** a process dies before it commits a migration
- **THEN** a later opener can acquire the same lock and recover the last committed schema without deleting the lock file or accepting a partial migration

#### Scenario: Share a current schema
- **WHEN** the app and MCP processes support the catalog's current schema
- **THEN** they can read each other's commits and continue to serialize writes with `BEGIN IMMEDIATE`
- **AND** the migration lock is available to another process after both opens return

#### Scenario: Survive a transient SQLite startup conflict
- **WHEN** an ordinary WAL checkpoint or recovery temporarily makes the SQLite probe or attachment busy and finishes within the existing startup busy budget
- **THEN** the same open attempt opens the catalog without returning a refusal or starting a migration

### Requirement: Fail closed on unsupported platforms or invalid locks

An open SHALL use only the selected library. On an unsupported platform or when a required lock cannot be read, opened, or used safely, the core SHALL return path-free `SERVICE_UNAVAILABLE`. It SHALL NOT break a live lock or write to an unsupported library.

#### Scenario: Use a permitted location on Windows
- **WHEN** a caller opens a permitted Windows library and the required coordination files are absent or valid
- **THEN** the core opens that canonical library without changing its location

#### Scenario: Refuse unsupported platforms before opening storage
- **WHEN** a caller attempts to open a library outside Windows
- **THEN** the core returns `SERVICE_UNAVAILABLE` without creating a catalog or coordination files

#### Scenario: Refuse malformed migration coordination state
- **WHEN** migration needs a lock and the lock file or its directory has an unexpected type or the lock file is not empty
- **THEN** the core reports `SERVICE_UNAVAILABLE`, leaves that state untouched, and does not migrate

#### Scenario: Refuse malformed migration state on a compatible catalog
- **WHEN** a process opens a supported current schema and finds a migration lock that is non-empty, not a regular file, or cannot be opened
- **THEN** it returns path-free `SERVICE_UNAVAILABLE` without opening a normal catalog connection or changing that state

### Requirement: Report structured library location checks

The core SHALL supply machine-readable outcomes for the library location checks in preview. An accepted preview SHALL identify incomplete sync discovery without reporting it as a pass. A refusal SHALL identify the failed check and SHALL NOT claim success for checks it did not complete.

#### Scenario: Identify a qualified location and incomplete sync discovery
- **WHEN** a preview accepts a local location with complete or incomplete sync discovery
- **THEN** it reports the completed location checks and distinguishes a sync pass from an incomplete result

#### Scenario: Identify the failed check without inferring later results
- **WHEN** a preview refuses a location before completing all checks
- **THEN** it returns the failing check and the path-free reason, with later checks not checked
