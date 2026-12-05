# Spec Delta

## ADDED Requirements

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
