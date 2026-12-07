# desktop-workbench Specification

## Purpose

Let a Windows user browse and create projects in the same library as an agent without reloading the app.

## Requirements

### Requirement: Lay out the Windows workbench

The app SHALL keep the native title bar and a 960 × 640 minimum window. It SHALL show a toolbar, projects, content, an inspector, and a status bar. Project, asset, slot, artwork and source labels and notes SHALL render as inert text.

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

### Requirement: Pick or drop files into a capture draft

The workbench SHALL list assets under the active project and named slots under the active asset. The native picker and Explorer drop SHALL open the form without saving. The app SHALL keep one draft per opening asset or slot row and append files when that row already has a draft. Drafts and retry IDs SHALL exist only in memory. The app SHALL NOT write a pending-operation record. (CAP-34, CAP-36, UI-12, UI-40–52, ADR-023.)

#### Scenario: Open, return to and add to a destination draft
- **WHEN** the user selects a slot and picks files with Ctrl+O, navigates to another destination, then drops files back onto the first slot
- **THEN** the first draft retains its fields, order and slot; the added files follow the existing files
- **AND** nothing is stored until Capture is submitted

#### Scenario: Retain separate drafts after editing the slot field
- **WHEN** the user changes a draft's Slot field to a different slot and later reopens either slot row
- **THEN** the original row's draft retains the changed placement field and the other row's draft is unchanged

#### Scenario: Cancel the open capture draft
- **WHEN** the user presses Cancel or presses Escape with no made-from picker open
- **THEN** the app discards only the open row's draft and retry ID and returns focus to Capture artwork
- **AND** navigating away or choosing Back to the asset leaves the draft in memory

#### Scenario: Restart with a draft open
- **WHEN** the user restarts AssetWeave with a draft or retry left open
- **THEN** the draft and its retry ID are gone, and the app left no pending-operation record

#### Scenario: Refuse a drop without a destination or during capture
- **WHEN** the user drags files over a project row, a content pane with no asset selected, or a target while capture is running
- **THEN** the app shows the corresponding drop refusal and changes neither draft nor library

#### Scenario: Skip folders and shortcuts without losing files
- **WHEN** an Explorer drop contains folders, including folders on network shares, or shortcuts alongside ordinary files
- **THEN** the draft lists the ordinary files in drop order and the notice identifies skipped entries by name only
- **AND** checking folder attributes does not block the workbench

### Requirement: Submit ordered files with sourced capture details

The form SHALL support reorder, remove and label rename, kind detection and override, a slot from the destination asset, and optional notes. Nonblank prompt, model and producer fields SHALL become `known` claims sourced from `app`. Producer SHALL accept free text and suggest values from recent captures on the asset. The made-from picker SHALL page projects, assets and artwork, and offer hidden artwork on request. Selections SHALL become artifact inputs. (CAP-34–35, UI-40–52.)

#### Scenario: Capture one ordered sequence with facts and an input
- **WHEN** the user reorders a sequence, fills in prompt, model and producer, chooses a made-from artwork from another project, and submits for a slot
- **THEN** the core commits the file order, claims, input and unreviewed candidate with no selection change
- **AND** the form clears files, name, notes and prompt, retains slot, kind, model, producer and inputs, and offers Clear them and Back to the asset

#### Scenario: Browse a later project and asset page
- **WHEN** the made-from picker opens and the user loads another project page, selects a project, and loads another asset page
- **THEN** the app fetches one page at a time for the visible scope and lists artwork only for the chosen asset

#### Scenario: Suggest producers from recent captures on the destination asset
- **WHEN** the user opens a draft with recent producer claims on its destination asset
- **THEN** suggestions come from a bounded page of its recent artwork and the Producer field still accepts free text

#### Scenario: Correct invalid fields without sending a command
- **WHEN** the user submits an invalid draft, including a duplicate member label, an oversize or empty member, excessive size or count, invalid name, or wrong number of members for its kind
- **THEN** the app leaves the draft in place, marks the failing field or file, focuses the first problem and does not send an invalid capture
- **AND** a several-files mismatch offers Use PNG sequence or Capture N separately

#### Scenario: Explain an unreadable source
- **WHEN** the core reports an unreadable source, including an unavailable cloud placeholder
- **THEN** the form marks its member, keeps the draft, and suggests making a cloud file available locally without displaying its path

### Requirement: Present capture progress and preserve safe retry

The form SHALL wait 400 ms before showing progress. It SHALL display Check files, Read, Copy and Save, per-file progress, and a wait message after 5 seconds without source data. Read and Copy each count for half of byte progress. The app SHALL disable edits and drops during a capture. It SHALL disable Stop once copying starts. An unchanged retry SHALL reuse the same operation ID; an edit or Capture as new SHALL use a new ID.

#### Scenario: Follow reading, copying and a stall
- **WHEN** a slow capture begins, progresses from pre-hash into copy, then a source stalls
- **THEN** the progress bar does not regress, the wait message names only the file, and Stop is unavailable from the beginning of copy
- **AND** a stalled source failure keeps the draft and marks the member by its ordinal

#### Scenario: Recover from an unknown outcome without duplicating artwork
- **WHEN** the core host exits after submission but before its reply, and the user retries the unchanged draft after the host is available
- **THEN** the form first says the outcome is unknown and retains the draft
- **AND** retry uses the same operation ID, so a prior commit is reported without creating a duplicate

#### Scenario: Retry after a core host exits before publishing
- **WHEN** the core host exits while reading sources before publication and the app reconnects to the same library
- **THEN** an unchanged same-ID retry is not reported as already running because of the exited host, and it can commit normally

#### Scenario: Use a new operation after an edit
- **WHEN** the user edits a file or detail after a retryable failure, or chooses Capture as new after a conflict
- **THEN** submission uses a fresh operation ID instead of replaying the old request

### Requirement: Close the window without leaving an unobserved write

When the user closes the window during capture, the app SHALL request Stop before copying. After copying starts, the app SHALL remain responsive and display Finishing capture until the active operation replies. It SHALL NOT start another batch member after a close request.

#### Scenario: Close while reading
- **WHEN** the user closes the window while an operation is reading sources before copying
- **THEN** the operation stops without registering artwork and the window closes

#### Scenario: Close while copying
- **WHEN** the user closes the window while an operation is copying
- **THEN** the window remains responsive with Finishing capture until the operation returns, then closes

#### Scenario: Close during a separate-file batch
- **WHEN** the user closes the window while member 4 of 9 is copying
- **THEN** the app waits for member 4's result and closes without starting or capturing members 5–9

### Requirement: Capture multiple files as separate artwork

Capture N separately SHALL submit one operation per ordered file, sharing the capture details and using each file's name stem as its artwork name. The app SHALL validate the derived names before it starts a batch, show batch position and stop the batch at its first unsuccessful operation.

#### Scenario: Refuse a batch whose derived name is invalid
- **WHEN** any file in a Capture N separately batch has an empty, overlong or otherwise invalid derived name
- **THEN** no operation in the batch is submitted, the app marks the file, and the draft is unchanged

#### Scenario: Save each file from a batch exactly once
- **WHEN** the user captures a set of PNGs separately with the same made-from artwork
- **THEN** each PNG is saved under a distinct operation with its own artwork name and the chosen input

#### Scenario: Resume after partial batch failure
- **WHEN** a later operation fails after earlier operations commit
- **THEN** the app states how many artworks were saved, retains the failed and remaining files, and does not repeat the committed prefix
- **AND** an unchanged retry reuses only the failed member's operation ID

### Requirement: Show committed artwork without taking focus

The asset view SHALL show artwork newest first and show newly committed agent captures with their actor, a temporary tint, and a New tag. While a draft is open, it SHALL keep the form in place and show the arrival count on the asset row. It SHALL group agent arrival announcements within two seconds and SHALL NOT show operations that have not committed.

#### Scenario: Add committed agent artwork to a visible asset
- **WHEN** the watcher discovers an agent commit on the selected asset
- **THEN** the artwork appears in order with the Agent label, a tint, and a New tag without moving the selection or scroll position

#### Scenario: Keep a draft through an external capture
- **WHEN** an agent starts capture while a draft is open and later commits on that asset
- **THEN** nothing is shown for the uncommitted operation; after commit the asset row shows the arrival without moving focus or changing the draft

#### Scenario: Do not announce a local commit as an agent arrival
- **WHEN** the watcher discovers a capture that this app has already reported as saved
- **THEN** the watcher does not add an Agent label, a second New tag or an arrival announcement

#### Scenario: Keep the current view when refresh fails
- **WHEN** refreshing the artwork list fails after a watcher notification
- **THEN** the app preserves the form, selection and scroll position and reports that the library is busy or unavailable

### Requirement: Show the read-only library check at startup

After its first successful open per launch, the workbench SHALL start one reconciliation scan without delaying browse or capture. The notice SHALL show counts only and use amber only if artwork is damaged. Dismissal SHALL last until the app closes, and the status bar SHALL reopen the notice. The notice SHALL NOT identify entries or offer repairs. (CS-13.)

#### Scenario: Show and reopen a counts-only notice
- **WHEN** the scan reports incomplete staging, published orphans, or unavailable artwork
- **THEN** the workbench shows and can reopen the counts and explanations on every start with findings, without revealing paths or IDs
- **AND** leftover-only results are neutral and results with damaged artwork are amber

#### Scenario: Keep a slow, clean or failed scan from blocking capture
- **WHEN** the scan is pending, finishes cleanly, or cannot complete
- **THEN** the workbench remains usable and shows Checking library, no notice, or a neutral failure notice, respectively
