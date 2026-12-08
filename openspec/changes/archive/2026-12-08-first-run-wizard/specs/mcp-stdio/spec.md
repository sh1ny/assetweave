# MCP stdio

## MODIFIED Requirements

### Requirement: Open the selected library for the agent

The console SHALL follow `library-storage` resolution. A failed open SHALL allow discovery and return path-free `SERVICE_UNAVAILABLE` from every tool. A launch using `ASSETWEAVE_DATA_DIR` or `--project` SHALL require an existing catalog. The `--project` option SHALL accept a canonical project UUID and SHALL NOT filter projects, replace a tool argument, or grant authority.

#### Scenario: Select a library by explicit path or environment
- **WHEN** a configured absolute `--library` path and `ASSETWEAVE_DATA_DIR` point to different test libraries
- **THEN** the child uses only the explicit library
- **AND** the child uses the environment library if no explicit path is supplied

#### Scenario: Refuse unsafe startup paths without writing
- **WHEN** the selected explicit or environment path is relative, or its parent does not exist
- **THEN** no directory or catalog is created, the tools remain discoverable, and calling any of them returns `SERVICE_UNAVAILABLE`
- **AND** neither the diagnostics nor the error exposes the selected path

#### Scenario: Project arguments stay explicit
- **WHEN** a process starts with a valid `--project` binding and the client calls `catalog_project`
- **THEN** the tool reads the requested `projectId`, even when it differs from the binding
- **AND** a missing `projectId` returns `INVALID_REQUEST`

#### Scenario: Reject invalid console arguments
- **WHEN** the console receives an unknown option, an option without its required value, or a malformed `--project` UUID
- **THEN** it prints usage to stderr and exits nonzero without starting MCP or opening a library

#### Scenario: A project-bound launch cannot create an empty catalog
- **WHEN** the wizard's registered command passes `--library` and `--project` but the catalog has been removed or its folder has moved
- **THEN** discovery succeeds, tool calls return a path-free missing-library error, and the original path gains no catalog or coordination files
- **AND** a deliberate unbound launch with an explicit eligible new library can still initialize it

#### Scenario: An environment override cannot create an empty catalog
- **WHEN** an MCP launch selects `ASSETWEAVE_DATA_DIR` and that folder is missing or has no catalog
- **THEN** discovery succeeds, tool calls return a path-free missing-library error, and the launch does not create any library or catalog at that path or fall back to another source
