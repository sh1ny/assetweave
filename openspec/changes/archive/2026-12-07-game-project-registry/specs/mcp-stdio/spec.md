# Workspace information

## ADDED Requirements

### Requirement: Report the launched workspace without changing it

`workspace_info` SHALL take no arguments and return `{library:{schemaVersion,watermark},boundProject,gameProject,app:{version}}`. `boundProject` SHALL be the project selected by `--project`, or null if omitted. `gameProject` SHALL be `{engine,name,connected,exportRoot}` or null if unlinked. The tool SHALL write nothing and disclose no absolute game, library, or config paths as metadata. Other MCP tools SHALL NOT use `--project` as a default ID or an authorization check.

#### Scenario: Report a bound, connected game project
- **WHEN** MCP starts with a valid `--project` for a linked project and the client calls `workspace_info`
- **THEN** the tool returns the bound project record, the catalog schema version and watermark, the MCP implementation version, and the saved game's engine, name, and connected status
- **AND** the export root uses forward slashes and ends in `/`, for example `res://art/` for Godot and `art/` for a plain folder
- **AND** neither result form contains the absolute game folder, library path, or agent config targets

#### Scenario: Retain a disconnected game project in the response
- **WHEN** the saved game folder moves while MCP is running and the client calls `workspace_info`
- **THEN** the tool returns the linked game project with `connected: false` and does not change the library watermark

#### Scenario: Distinguish an omitted binding from a known unlinked project
- **WHEN** MCP starts without `--project`, or with a known project that has no game link
- **THEN** the unbound launch returns both project fields as null; the bound launch returns the project record and a null `gameProject`

#### Scenario: Report an unknown valid binding without hiding discovery
- **WHEN** MCP starts with a valid `--project` ID not found in the library
- **THEN** MCP still initializes, lists tools, and serves tools with explicit IDs
- **AND** `workspace_info` returns `NOT_FOUND` in the normal tool error envelope

#### Scenario: Reject workspace arguments and preserve library-open errors
- **WHEN** the caller passes an argument such as `projectId`, or calls with no arguments after a library-open failure
- **THEN** the tool returns `INVALID_REQUEST` for the extra argument on an open library, or the path-free `SERVICE_UNAVAILABLE` for the failed open, respectively

#### Scenario: Discover the read-only workspace tool
- **WHEN** an initialized client sends `tools/list`
- **THEN** `workspace_info` has no input properties, refuses additional properties, has `readOnlyHint: true`, and includes the untrusted-evidence suffix required by `Register strict tool contracts`
- **AND** it advertises the same data-or-error output envelope as the other tools
