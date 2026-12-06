# MCP startup delta

## MODIFIED Requirements

### Requirement: Report content reconciliation on startup

On Windows the console SHALL run core reconciliation after a successful open and before the ready banner. It SHALL write non-zero category counts only to stderr, with no paths, IDs, or input values. Discovery SHALL NOT wait for reconciliation, and tools SHALL be able to respond after the library opens while reconciliation is running. The console SHALL skip reconciliation on non-Windows and after a failed open. (CS-13.)

#### Scenario: Report preserved evidence before the ready banner
- **WHEN** the selected library opens and reconciliation finds an incomplete stage, a published orphan, or unavailable registered content
- **THEN** stderr reports the non-zero counts before the ready banner and stdout contains only JSON-RPC
- **AND** catalog tools remain available

#### Scenario: Clean or refused library
- **WHEN** reconciliation finds no entries or the library fails to open
- **THEN** no reconciliation counts are written and the console still prints its ready banner

#### Scenario: Start on non-Windows
- **WHEN** the console starts on non-Windows
- **THEN** it does not scan or print reconciliation diagnostics, MCP discovery stays available, and catalog calls report `SERVICE_UNAVAILABLE`

#### Scenario: The library opens but the scan fails
- **WHEN** the selected library opens but the console cannot complete reconciliation
- **THEN** stderr reports the scan failure without paths, IDs, input values, or counts
- **AND** the ready banner still appears and catalog tools remain available

#### Scenario: A tool response does not wait for reconciliation
- **WHEN** the library opens but the startup scan has not yet finished
- **THEN** a catalog tool can return its result before the scan completes
- **AND** the console reports the scan result only to stderr when it completes
