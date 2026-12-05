# desktop-workbench Specification

## Purpose

Let a Windows user browse and create projects in the same library as an agent without reloading the app.

## Requirements

### Requirement: Lay out the Windows workbench

The app SHALL keep the native title bar and a 960 × 640 minimum window. It SHALL show a toolbar, projects, content, an inspector, and a status bar. M1 SHALL only expose working project and shell controls; later milestone areas are noninteractive. Project names and notes SHALL render as inert text.

#### Scenario: Resize across the approved breakpoints
- **WHEN** the inner width crosses 1280 or 1680 logical pixels
- **THEN** the navigation width changes from 240 to 256 to 272 pixels, and the inspector changes from a 320 pixel overlay to a 304 pixel dock to a 360 pixel dock

#### Scenario: Close the compact inspector with Escape
- **WHEN** the user opens the compact inspector and presses Escape
- **THEN** the overlay closes and keyboard focus returns to the Inspector toolbar control

#### Scenario: Open a project with markup in its notes
- **WHEN** a user opens a project with markup in its name or notes
- **THEN** they see the literal text, and the title bar uses the selected project name

### Requirement: Apply theme and stage choices independently

The app SHALL use the approved palettes and default to Follow Windows with the matching checker. It SHALL save the toolbar theme and any explicit stage backdrop independently in the library's settings file, without writing the catalog. A user choice before those settings are read SHALL apply at once, override the file for that choice, and be saved when the library opens. An explicit backdrop SHALL stay fixed when the theme changes.

#### Scenario: Switch theme with no explicit backdrop
- **WHEN** the user switches from dark to light before picking a backdrop
- **THEN** the chrome changes to light and the stage changes from dark checker to light checker

#### Scenario: Keep an explicit backdrop through theme changes and restart
- **WHEN** the user picks any explicit backdrop and changes theme or reopens the app
- **THEN** the stage keeps that backdrop, and the theme choice is restored separately, with the catalog watermark unchanged

#### Scenario: Choose a preference before the library opens
- **WHEN** the user chooses a theme or backdrop before settings are available and the file then supplies other values
- **THEN** the user's choice applies immediately and persists after open, while the other preference loads from the file

### Requirement: Browse the project catalog in place

The app SHALL use the core's library and project order. It SHALL load 50 projects per page and offer Load more only with a continuation. Selection is by project ID and starts empty. Exact duplicate names in the list SHALL show creation date and the first eight ID characters rather than update date.

#### Scenario: Follow keyboard focus and select a project
- **WHEN** the user tabs or cycles panes with F6 or Shift+F6 and uses the list arrows or Home and End
- **THEN** focused controls show a 2 pixel ring with a 2 pixel offset, the list acts as one tab stop, and keyboard selection opens the same details as a click

#### Scenario: Refuse to present an unreadable library as empty
- **WHEN** the library or initial project query fails
- **THEN** the app shows an alert and Try again, not the no-projects state

#### Scenario: Reload from the start when Load more rejects a cursor
- **WHEN** the core rejects the project continuation cursor
- **THEN** the app reloads from the first page and does not append rows using the invalid cursor

### Requirement: Create a project in the content pane

The New project control and Ctrl+N SHALL open an inline form with Name focused. Validation SHALL use the core's trimming and UTF-16 limits; duplicate names are allowed. The app SHALL preserve notes verbatim, present field issues next to their fields, and keep the draft on failure. Ctrl+Enter submits and Escape cancels. The app SHALL NOT resubmit a failed or unknown-outcome create without a user submit.

#### Scenario: Create and select a valid project
- **WHEN** the user submits a valid name and notes
- **THEN** the form closes, the created project is selected, and a live region announces its creation

#### Scenario: Keep a draft through validation and contention
- **WHEN** Name is blank or over 200 trimmed code units, Notes exceeds 16,384 code units, or core rejects a save
- **THEN** the app shows field or save errors, preserves the draft, leaves the watermark unchanged, and focuses the first invalid field when applicable
- **AND** invalid form input makes no save attempt and a storage error does not cause a second save attempt

#### Scenario: Preserve the draft when the host exits during a save
- **WHEN** the core host exits before returning the result of an in-progress save
- **THEN** the app keeps the draft, shows “The project may have been created. Check the list before saving again.” and does not retry the write

### Requirement: Refresh projects after an external write

After a committed external catalog change, the app SHALL refresh the displayed project list and selected record without a restart, discarding neither its loaded depth nor a form draft. Newly displayed projects from the change SHALL appear in order with a New tag, a temporary tint, and a live announcement, without changing selection or naming an actor.

#### Scenario: Refresh a loaded list after an agent creates a project
- **WHEN** an agent creates a project within the loaded list's sort range while the app is open
- **THEN** the project appears at its sorted position, the app announces it, and the saved selection and any draft stay put
- **AND** if the arrival is above the viewport, a button scrolls to it on demand

#### Scenario: Receive the first project in an empty library
- **WHEN** an agent adds the first project to an open, empty catalog
- **THEN** the app shows Pick a project without automatically opening the new project

#### Scenario: Skip the arrival announcement for a local create
- **WHEN** the app creates a project and its watcher then observes that same commit
- **THEN** the app announces the creation once and does not give the project a New tag or announce it as an arrival

#### Scenario: Detect a commit between refreshed pages
- **WHEN** an agent commits a project after the first page of a refresh but before the remaining pages finish
- **THEN** the app announces the project exactly once, in this refresh or the next one that shows it

#### Scenario: Recover after a refresh fails
- **WHEN** a transient library error prevents a refresh
- **THEN** the app shows the unavailable or busy status, keeps the current selection and draft, and retries the read without writing anything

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
