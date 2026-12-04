# Library storage delta

## MODIFIED Requirements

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
