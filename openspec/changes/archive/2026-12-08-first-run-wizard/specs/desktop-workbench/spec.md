# Desktop workbench

## MODIFIED Requirements

### Requirement: Receive the core library location result

The desktop app SHALL run the location check in a background isolate before reading or writing library settings. The app SHALL use the canonical library path. A refusal without a confirmed owner SHALL show the unavailable state and the core's path-free reason, with the selected path shown separately when known. The app SHALL NOT show an empty catalog or automatically reopen a failed library. Check again SHALL retry the open; Run setup SHALL open the Library step.

#### Scenario: Refuse a forbidden path on desktop startup
- **WHEN** the desktop core host opens a forbidden library path
- **THEN** the app receives the refusal from the background isolate and uses the unavailable state rather than showing an empty catalog

#### Scenario: Use the canonical path for desktop startup
- **WHEN** the desktop core host opens a permitted library using a path with redundant segments
- **THEN** the app receives the canonical library path and opens the project catalog

#### Scenario: Retry after an upgrade blocker exits
- **WHEN** opening for an upgrade fails because another process has the catalog open, that process exits, and the user clicks Check again
- **THEN** the original alert describes closing other AssetWeave processes without a path and the explicit retry can load the upgraded catalog

#### Scenario: Do not substitute an empty catalog
- **WHEN** a catalog is missing next to library content, is unsupported, the saved library has disappeared, or the location is refused and no other owner is confirmed
- **THEN** the app shows the unavailable alert instead of offering to create a project, and waits for the user's retry or setup action

#### Scenario: Repeat an open that fails before ownership
- **WHEN** no live owner is confirmed and the app cannot claim the library because the existing catalog is unsupported or the app lock is unusable
- **THEN** the unavailable alert appears without a new lock, and another launch can display the same refusal alert without opening the catalog

#### Scenario: Keep workbench context while unavailable
- **WHEN** a library that was open becomes unavailable before the workbench can refresh it
- **THEN** the shell keeps its navigation context and shows the reason, the selected path where known, and the last successful open where known
- **AND** Check again can recover the same selection, or Run setup can choose a library explicitly

#### Scenario: Recover an unavailable environment-selected library
- **WHEN** the active `ASSETWEAVE_DATA_DIR` library cannot open
- **THEN** the alert explains that the user must clear or change the override and reopen AssetWeave to choose a different library
- **AND** Check again retries the overridden path without creating a catalog, while Run setup opens the Library step with that folder selected

### Requirement: Show the read-only library check at startup

After the first successful open of each library session, the workbench SHALL start one reconciliation scan without delaying browse or capture. The notice SHALL show counts only and use amber only if artwork is damaged. Dismissal SHALL last until the app closes or switches library, and the status bar SHALL reopen the notice. The notice SHALL NOT identify entries or offer repairs. (CS-13.)

#### Scenario: Show and reopen a counts-only notice
- **WHEN** the scan reports incomplete staging, published orphans, or unavailable artwork
- **THEN** the workbench shows and can reopen the counts and explanations on every start with findings, without revealing paths or IDs
- **AND** leftover-only results are neutral and results with damaged artwork are amber

#### Scenario: Keep a slow, clean or failed scan from blocking capture
- **WHEN** the scan is pending, finishes cleanly, or cannot complete
- **THEN** the workbench remains usable and shows Checking library, no notice, or a neutral failure notice, respectively

#### Scenario: Check a switched library
- **WHEN** the user switches to another library after the first library's check reported findings
- **THEN** the previous counts disappear, one new scan starts for the new library, and its notice reflects only that library

## ADDED Requirements

### Requirement: Show the selected project's game connection

The app SHALL show the selected game's type, name, and live connection status in the header. If there is no linked game, the header SHALL offer setup. It SHALL retain a missing game's link and allow an explicit relink without searching for a replacement.

#### Scenario: Show a connected project
- **WHEN** the app opens a project with a reachable saved game folder
- **THEN** the chip shows the type, name, and connected status

#### Scenario: Start a connection
- **WHEN** the app has no linked selected project and the user activates Connect a game project
- **THEN** setup opens at the Game project step, using the selected project if there is one

#### Scenario: Notice a moved game folder
- **WHEN** the saved folder cannot be reached during a status read
- **THEN** the chip reports disconnected without removing or changing the link
- **AND** the disconnected chip opens the Game project step for explicit relink; a later status read reports connected once the safe folder is restored or the user relinks it

### Requirement: Offer explicit repair for stale agent registrations

After opening a library, the app SHALL inspect saved targets against a usable bundled MCP executable without writing. A banner SHALL offer Repair and Dismiss for stale registrations. Repair SHALL act on saved, still-matching targets and display failed files and reasons in the same banner. It SHALL NOT offer repair to an unusable executable.

#### Scenario: Repair a moved installation
- **WHEN** the user starts AssetWeave from a new install path and the app finds a stale saved registration
- **THEN** the config stays unchanged until the user presses Repair
- **AND** repair changes only the executable path and refreshes the banner to show the result

#### Scenario: Dismiss or repair after a target changed
- **WHEN** the user dismisses the banner, or a stale file is changed to another binding, removed, or becomes unwritable before repair
- **THEN** dismissal writes nothing and clears the offer for this open
- **AND** explicit repair leaves the changed target untouched, reports its file and reason in the banner, and still repairs other eligible targets

#### Scenario: Refuse repair for a missing bundled executable
- **WHEN** the bundled MCP executable is missing or not a regular file during inspection or explicit repair
- **THEN** the app reports the installation problem and does not create an offer or write a config pointing to that executable
