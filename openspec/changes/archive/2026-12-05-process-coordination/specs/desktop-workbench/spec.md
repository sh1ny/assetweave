# Desktop workbench delta

## ADDED Requirements

### Requirement: Keep one desktop instance per library

The Windows app SHALL hold a kernel-owned app lock for its canonical library until its window closes, even if the catalog is unavailable or the catalog host restarts. A launch that confirms an owner SHALL NOT show another window. It SHALL request focus of that owner; if it cannot publish the request, it SHALL exit nonzero with a path-free diagnostic. MCP and opens of other libraries SHALL NOT be blocked by the app lock.

#### Scenario: Focus the workbench for the same library
- **WHEN** a second app launches against the same library, including through a different spelling of the path
- **THEN** the second app exits without showing a window, and the first app restores its window if minimized and requests foreground focus
- **AND** the first app keeps its current selection and draft
- **AND** if Windows permits the contender to pass foreground permission, it grants it to the validated primary process only

#### Scenario: Focus request comes before the first window
- **WHEN** a second launch delivers a request after the first launch takes the app lock but before its window is ready
- **THEN** the first window handles the request once when ready, and the second launch never shows a window

#### Scenario: Focus metadata does not identify a live primary
- **WHEN** the app lock is held but foreground identity is absent, stale, malformed, or identifies a reused process ID
- **THEN** the contender does not grant foreground permission to any process
- **AND** a valid focus request can still reach the owner without showing another window

#### Scenario: The existing workbench cannot open its catalog
- **WHEN** the primary app shows its unavailable alert or loses its catalog host and a new app launches against the same library
- **THEN** the new app targets the primary window without showing its own
- **AND** an explicit retry in the primary can reopen the catalog without contending for its own app lock

#### Scenario: Defer a newer desktop launch to the existing owner
- **WHEN** a newer desktop launches while an older desktop that supports app coordination owns the library
- **THEN** the newer launch hands off focus and exits without opening or migrating the catalog

#### Scenario: Start desktop windows for distinct libraries
- **WHEN** each launch selects a different permitted library
- **THEN** both workbenches can open

#### Scenario: A previous desktop owner has exited
- **WHEN** the app exits normally or dies while holding the app lock
- **THEN** a later launch can own the library without removing the retained lock file

#### Scenario: Cannot deliver focus to a confirmed owner
- **WHEN** the launch confirms that the app lock is held but cannot publish its focus request
- **THEN** it exits nonzero with a path-free diagnostic and never shows a second window

#### Scenario: App lock is unusable without a confirmed owner
- **WHEN** the app lock is non-empty, is not a regular file, or cannot be opened
- **THEN** the app does not open the catalog or change the coordination state and shows the existing unavailable alert with a path-free reason

#### Scenario: Ignore a malformed focus request
- **WHEN** the primary sees an oversized, malformed, unpublished, unsupported, or non-regular request instead of a valid focus request
- **THEN** the request does not activate the window

#### Scenario: A focus request cannot be removed
- **WHEN** the primary can read a valid focus request but cannot remove it
- **THEN** the primary does not activate the window for that request unless it can remove it

## MODIFIED Requirements

### Requirement: Receive the core library location result

The desktop app SHALL run the location check in a background isolate before reading or writing library settings. The app SHALL use the canonical library path. A refusal without a confirmed owner SHALL use the existing unavailable state with the core's path-free reason. The app SHALL NOT show an empty catalog or automatically reopen a failed library. The existing Try again control SHALL initiate a new open. Display of a non-blocking location warning belongs to the first-run wizard.

#### Scenario: Refuse a forbidden path on desktop startup
- **WHEN** the desktop core host opens a forbidden library path
- **THEN** the app receives the refusal from the background isolate and uses the existing unavailable state rather than showing an empty catalog

#### Scenario: Use the canonical path for desktop startup
- **WHEN** the desktop core host opens a permitted library using a path with redundant segments
- **THEN** the app receives the canonical library path and opens the project catalog

#### Scenario: Retry after an upgrade blocker exits
- **WHEN** opening for an upgrade fails because another process has the catalog open, that process exits, and the user clicks Try again
- **THEN** the original alert describes closing other AssetWeave processes without a path and the explicit retry can load the upgraded catalog

#### Scenario: Do not substitute an empty catalog
- **WHEN** a catalog is missing next to library content, is unsupported, or the location is refused and no other owner is confirmed
- **THEN** the app shows the unavailable alert instead of offering to create a project, and waits for the user's retry

#### Scenario: Repeat an open that fails before ownership
- **WHEN** no live owner is confirmed and the app cannot claim the library because the existing catalog is unsupported or the app lock is unusable
- **THEN** the existing alert appears without a new lock, and another launch can display the same refusal alert without opening the catalog
