# Library storage delta

## ADDED Requirements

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
