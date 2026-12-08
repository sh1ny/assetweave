# Library storage

## MODIFIED Requirements

### Requirement: Resolve the library path

The core SHALL resolve the first configured source in this order: explicit library path, `ASSETWEAVE_DATA_DIR`, the `library` field in `%APPDATA%/AssetWeave/library.json`, and `%LOCALAPPDATA%/AssetWeave`. Every source SHALL supply an absolute path. The core SHALL report an unusable selected source instead of opening a different library. A bootstrap pointer or a project-bound MCP launch SHALL require an existing catalog.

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
- **WHEN** an open uses the bootstrap pointer, a project-bound MCP launch names the library explicitly, or a desktop owner reopens its catalog, and the folder or catalog no longer exists
- **THEN** the core returns `SERVICE_UNAVAILABLE` with a path-free missing-library reason and creates no library, catalog, or coordination files
- **AND** neither the pointer nor the default directory changes

## ADDED Requirements

### Requirement: Report structured library location checks

The core SHALL supply machine-readable outcomes for the library location checks in preview. An accepted preview SHALL identify incomplete sync discovery without reporting it as a pass. A refusal SHALL identify the failed check and SHALL NOT claim success for checks it did not complete.

#### Scenario: Identify a qualified location and incomplete sync discovery
- **WHEN** a preview accepts a local location with complete or incomplete sync discovery
- **THEN** it reports the completed location checks and distinguishes a sync pass from an incomplete result

#### Scenario: Identify the failed check without inferring later results
- **WHEN** a preview refuses a location before completing all checks
- **THEN** it returns the failing check and the path-free reason, with later checks not checked
