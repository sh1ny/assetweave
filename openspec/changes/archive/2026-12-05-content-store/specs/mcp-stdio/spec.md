# Spec Delta

## ADDED Requirements

### Requirement: Report content reconciliation on startup

On Windows the console SHALL run core reconciliation after a successful open and before the ready banner. It SHALL write non-zero category counts only to stderr, with no paths, IDs, or input values. The report SHALL NOT alter tool discovery or tool results. The console SHALL skip reconciliation on non-Windows and after a failed open. (CS-13.)

#### Scenario: Report preserved evidence before serving
- **WHEN** the selected library opens and reconciliation finds an incomplete stage, a published orphan, or unavailable registered content
- **THEN** stderr reports the non-zero counts before the ready banner and stdout contains only JSON-RPC
- **AND** catalog tools remain available

#### Scenario: Clean or refused library
- **WHEN** reconciliation finds no entries or the library fails to open
- **THEN** no reconciliation counts are written and the console still prints its ready banner

#### Scenario: The library opens but the scan fails
- **WHEN** the selected library opens but the console cannot complete reconciliation
- **THEN** stderr reports the scan failure without paths, IDs, input values, or counts
- **AND** the ready banner still appears and catalog tools remain available

#### Scenario: Start on non-Windows
- **WHEN** the console opens a catalog on non-Windows
- **THEN** it does not scan or print reconciliation diagnostics, and startup and catalog tool behavior are unchanged
