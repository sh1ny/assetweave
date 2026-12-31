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

### Requirement: Browse and refresh the slot candidate grid

The content pane SHALL show the active slot's candidates newest first, with shown and hidden counts. Each displayed tree slot SHALL show its shown count. The grid SHALL offer Load more, three tile sizes, the shared backdrop, and the empty, all-hidden, and read-failure states. Clicking a tile SHALL make it current without opening it. Hidden candidates SHALL be excluded by default. (UI-2, UI-4, UI-7, UI-10, UI-20–35.)

#### Scenario: Browse, inspect, and continue by keyboard
- **WHEN** the user chooses a slot and moves around the grid using arrows, Home or End, then loads more
- **THEN** the grid consumes one Tab stop, the inspector follows the current tile, the continuation adds rows in order, and navigation changes no catalog records
- **AND** an unreviewed tile has no Unreviewed badge, while its accessible label and inspector identify that state

#### Scenario: Distinguish all hidden, empty, and a failed page
- **WHEN** a slot has only hidden candidates, a slot truly has none, or its initial page fails
- **THEN** the respective state offers Show hidden, Capture artwork…, or Try again, and never substitutes the empty state for a refusal

#### Scenario: Keep the visible anchor and loaded depth across agent capture
- **WHEN** a new agent capture is committed into a loaded slot and the app refreshes that scope
- **THEN** the candidate appears where it sorts with a New tag, tint, and grouped announcement, while the current candidate and visible anchor stay put
- **AND** Load more follows the refreshed continuation without omitting or duplicating candidates
- **AND** an unhide or an older artwork newly encountered in paging does not announce a capture
- **AND** each shown tree count agrees with the current catalog counts

#### Scenario: Coalesce refresh while keeping the loaded range
- **WHEN** two more watcher notifications arrive while a refresh is held before replying
- **THEN** at most one follow-up refresh runs and rows still in scope through the last loaded key do not disappear

#### Scenario: Fence late catalog reads
- **WHEN** the slot, hidden filter, or active library changes during a page request
- **THEN** the old result cannot replace the current page or reset selection, scrolling, or drafts

### Requirement: Load images only when visible and show why previews fail

For images, grid thumbnails SHALL load on demand, at most two at a time per surface. While waiting, the stage SHALL stay transparent and show the loading tag only after one second. The thumbnail and viewer SHALL distinguish damaged stored bytes, an invalid image, unsupported data, exceeded size, frame or aggregate limits, and busy decoding without displaying unverified pixels. (UI-35, MED-8, MED-16.)

#### Scenario: Display a sprite crisply in a larger tile
- **WHEN** an eligible image becomes visible on a tile
- **THEN** its thumbnail is requested, and it fits at the largest whole-pixel scale within the tile padding or shrinks smoothly below 1:1, retaining only the resized display pixels for a large image
- **AND** a sequence or GIF identifies its file or frame count and the tile shows its recorded name

#### Scenario: Distinguish a busy preview from a damaged stored copy
- **WHEN** a requested preview times out or content no longer verifies
- **THEN** the busy preview offers Try again in the viewer and retries once when its tile next becomes visible
- **AND** damaged content has a warning and disables saving, while the busy preview keeps original access

#### Scenario: Scrolling away does not start offscreen work
- **WHEN** the user navigates away or scrolls pending tiles out of view
- **THEN** unstarted work for those tiles does not run and a late result cannot paint an unrelated tile

### Requirement: Open and navigate scoped artwork without changing decisions

The viewer SHALL open at Fit for images or on the model stage with facts for models on double-click or Enter, replace the grid in the content pane, and focus the stage. In candidate scope it SHALL navigate previous and next in grid order. Esc or Back SHALL restore the prior view, current candidate, loaded pages and scroll. A made-from link SHALL open in artwork scope with no candidate actions or previous and next. (UI-2, UI-4, UI-7, UI-80–98.)

#### Scenario: Open a candidate and return to it
- **WHEN** the user opens a current tile, presses Page Down or Page Up, and presses Escape
- **THEN** the candidate viewer follows the grid order and returns to the grid with the viewed candidate current, focused, and in view
- **AND** opening and navigation do not review or select the artwork for the slot

#### Scenario: Inspect a hidden input from another project
- **WHEN** the user follows a made-from row naming hidden artwork owned by a different project
- **THEN** the viewer opens that artwork with its owner and no slot navigation or visibility controls
- **AND** Escape restores the prior grid or viewer without losing its state

#### Scenario: Validate the serialized navigation state
- **WHEN** the app reconstructs the active project, asset, slot, artwork, candidate, scope or inspector tab from serialized navigation keys with invalid values
- **THEN** the invalid values are dropped and no write is made or later-milestone view activated

### Requirement: Fit, zoom and pan the still viewer

For images, the viewer SHALL support Fit, 1:1 and whole-number zoom steps. Fit SHALL use the largest whole multiple that fits above 1:1 and a smooth fractional shrink below 1:1. Scaling at 1:1 and above SHALL use nearest-neighbour filtering. A viewer SHALL share the remembered backdrop with the grid and SHALL pan by pointer, wheel or keyboard. (UI-80–98.)

#### Scenario: Fit a sprite and pan a zoomed image
- **WHEN** a user opens a small sprite, zooms above the viewport size, and pans with keyboard or pointer
- **THEN** Fit and zoom use integer steps at or above 1:1, and visible position indicators follow the clamped pan
- **AND** changing candidates retains zoom mode and backdrop but recenters pan

#### Scenario: Shrink a large image and return to one-to-one
- **WHEN** the image is larger than the available stage
- **THEN** Fit shrinks it smoothly and reports the fraction, while 1:1 returns to one image pixel per logical pixel

#### Scenario: Show GIFs as stills and step through sequence files
- **WHEN** the user opens an animated GIF or a PNG sequence
- **THEN** the GIF shows frame 1 and its frame count with no playback or frame controls
- **AND** the sequence opens on file 1, steps by ordinal, and shows the reason for an unavailable member without misrepresenting other members

### Requirement: Change placement visibility without making a decision

The app SHALL allow hiding or unhiding the current candidate using its expected revision. Hide SHALL keep the record, omit it from a grid that excludes hidden records, and offer Undo. A candidate hidden in its viewer SHALL remain open. No visibility action SHALL review, select, or delete artwork. (UI-7, UI-11, UI-126, ADR-018.)

#### Scenario: Hide and undo from the viewer or grid
- **WHEN** the user hides a visible candidate and the write succeeds
- **THEN** counts are updated, the next candidate becomes current if the removed row was in the grid, and an open viewer retains the hidden candidate with Unhide
- **AND** Undo uses the accepted revision and restores visibility without changing review or selection

#### Scenario: Recover from a stale visibility action
- **WHEN** another caller revises a candidate before Hide, Unhide, or Undo reaches the core
- **THEN** the workbench reports that nothing changed and offers Reload rather than resubmitting

### Requirement: Read artwork facts and correct an existing assertion

The inspector SHALL display Facts and, in candidate scope, Placement. Facts SHALL show inert provenance and source text, captured information, files and full hashes on copy, and read-only made-from links. An existing Prompt, Model or Producer SHALL be correctable inline with its expected revision; Made at and not-recorded fields SHALL be read-only. (PRV-8–12, UI-11–12, UI-99–109, UI-125–126.)

#### Scenario: Read provenance, files, and placement even after content loss
- **WHEN** the user inspects an artwork with known, unknown, absent and not-recorded facts or unavailable image data
- **THEN** those states remain distinct, recorded facts identify their evidence and revision, made-from rows retain capture order, and file labels, sizes, preview states and hashes remain readable
- **AND** Placement identifies the destination, whole artwork, actor, time, visibility, revision and absence of an implicit selection or approval

#### Scenario: Submit an inline correction and keep prior history
- **WHEN** a user changes an existing claim to a nonempty value, Unknown or None and saves
- **THEN** a new app-sourced revision is recorded, the old revision remains unchanged, and the app announces the save and restores focus
- **AND** a draft survives tab and view switches for the running app but is not written to local settings

#### Scenario: Refuse invalid correction values
- **WHEN** the user submits a blank value, a Model or Producer over 200 characters, or a correction exceeding 256 KiB
- **THEN** the form retains the draft and identifies the failing field without recording a revision

#### Scenario: Choose how to handle a concurrent correction
- **WHEN** the assertion changes while the user is editing
- **THEN** the stale write saves nothing, the conflict shows the latest value and revision, and the draft stays available
- **AND** Use latest revision discards the draft, while Adopt revision keeps it and updates the base without automatically saving

### Requirement: Save intact originals through native dialogs

Save original as… SHALL use a native save dialog for a single file or a folder picker for a sequence, preserving exact verified bytes regardless of decode eligibility. A single existing file SHALL be replaced atomically only after native confirmation. A sequence SHALL keep captured names, refuse invalid or colliding targets before writing, and never overwrite. The app SHALL refuse targets within the library. (UI-125, MED-15.)

#### Scenario: Save exact originals independent of renderability
- **WHEN** the user selects a destination for an intact but unpreviewable file or an intact sequence
- **THEN** the chosen file or all sequence files are written byte-for-byte, and sequence members use their captured names

#### Scenario: Refuse a sequence before writing any file
- **WHEN** a sequence contains an unusable Windows name, names that resolve to the same destination, or an existing destination entry
- **THEN** no output member is written, no file is overwritten or renamed, and an alert in the viewer explains the refusal
- **AND** the user can choose another folder after a collision with an existing entry

#### Scenario: Replace one file only after native confirmation
- **WHEN** the user confirms an existing single-file destination in the Windows Save dialog
- **THEN** the app atomically replaces it with the verified bytes
- **AND** cancellation or failure before replacement leaves the prior file intact

#### Scenario: Refuse a destination inside the library
- **WHEN** the selected file or folder resolves inside the current library
- **THEN** nothing is written and the viewer shows a destination refusal

#### Scenario: Report partial publication without deleting completed files
- **WHEN** an I/O failure or a new destination collision interrupts a sequence after two files have been published
- **THEN** both completed files are retained, any conflicting file is unchanged, and the alert reports that two files were saved

#### Scenario: Cancel or encounter damaged preserved media
- **WHEN** the user cancels the native dialog or the artwork fails preserved-content verification
- **THEN** no output member is written, and damaged content shows the stored-copy warning without hiding facts or placement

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

### Requirement: Browse project assets and asset slots

A project SHALL show its assets, notes, revision and export summary in place of the milestone placeholders. An asset SHALL show its stage, notes, revision and slots before its existing Artwork grid and Capture artwork control. Rows SHALL open their asset or slot and show selection and export information where available. A refresh SHALL use grouped overview reads for row counts, selection previews and export summaries, with no per-row host read.

#### Scenario: Open a populated project and an asset
- **WHEN** a project with assets opens and the user activates an asset row
- **THEN** the project rows show stage, slot and selection counts, and export summary, and the asset page lists named slots with candidate counts, selection thumbnails or empty markers, and export status
- **AND** the existing artwork grid and Capture artwork control remain below Slots, including artwork captured without a slot and live agent arrivals

#### Scenario: Distinguish an empty overview from a failed read
- **WHEN** a project or asset loads with no children, is still loading, or its child list cannot be read
- **THEN** it shows the matching empty state with New asset or New slot, loading rows, or an alert with Try again, respectively
- **AND** a failure never shows a false zero count or replaces loaded rows with the empty state

#### Scenario: Keep overview rows when a summary fails
- **WHEN** an overview read cannot supply the counts or export status for the displayed records
- **THEN** the rows remain navigable and the unavailable summary is identified without showing zero slots, zero selections, or an up-to-date export count as a substitute

### Requirement: Create assets and slots from the inspector

Content, tree, and applicable inspector actions SHALL open the create form with Name focused. Name SHALL be the only required field. Asset notes are optional; the slot form SHALL show the default export hint and leave customization to slot details. Create SHALL use the existing core inserts without expected parent revisions. Ctrl+Enter submits and Escape cancels.

#### Scenario: Create and focus the new record
- **WHEN** the user submits a valid new asset or slot
- **THEN** the new record opens and its selected tree row receives focus, even if its sort key is outside the loaded page
- **AND** the slot opens on its empty candidate grid, with its create notice and the existing capture entry point

#### Scenario: Fix an invalid, duplicate, or failed create
- **WHEN** the name is blank or over 200 UTF-16 code units after trimming, the slot name collides after core normalization, or the insert fails
- **THEN** the app preserves the draft and shows a field issue, the existing slot with an Open action, or a save alert, respectively
- **AND** no automatic submission occurs and duplicate asset names remain valid

#### Scenario: Recover from an unknown create outcome
- **WHEN** the host exits before returning the result of a New asset or New slot submit
- **THEN** the app keeps the draft, says the record may have been created, and refreshes the parent's list before enabling Create again
- **AND** it sends no second insert without a new user submit

### Requirement: Review one placed candidate without changing the saved grid

The candidate viewer SHALL add viewing, review and slot selection cells, an IDs disclosure, the decision bar and a paged filmstrip around the existing still viewer. It SHALL open on Decisions and retain Facts and Placement. The grid and filmstrip SHALL show review and selection badges. Artwork-only views SHALL have no decision controls.

#### Scenario: Navigate alternatives and return to the same grid
- **WHEN** the user opens a tile, moves through the filmstrip by arrow and Enter or through candidates by Page Up and Page Down, and returns with Back or Esc
- **THEN** the viewer follows newest-first slot order with a marked current item and a Load more action only for a continuation
- **AND** the slot, hidden filter, tile size and loaded pages are restored, with the viewed tile current and the scroll anchor retained when that tile is already in view

#### Scenario: Keep viewing after a placement no longer matches
- **WHEN** the viewed candidate becomes hidden outside the active candidate scope or no longer identifies the viewed artwork in the active slot
- **THEN** the existing picture and applicable visibility controls remain available, an alert explains the mismatch, and Review and Select cannot submit for that view
- **AND** the user can choose another available alternative or go back to the slot

### Requirement: Record deliberate reviews and selections

Approve, Undecided and Reject SHALL save a review at the displayed revisions; A, U and R have the same behavior outside text fields and dialogs. Select is the primary action and S selects at once. The Decisions tab SHALL accept an optional rationale, reset a review to Unreviewed, and allow selection with a reason or an explicit clear. The app SHALL never supply an agent instruction.

#### Scenario: Select a candidate and undo that choice
- **WHEN** the user selects a candidate, including a rejected one, and activates the confirmation's Undo
- **THEN** Select records a selection without changing the review; Undo records a new selection for the previous candidate or an explicit clear when none was selected
- **AND** Undo uses the slot revision Select returned and the normal export or clear policy

#### Scenario: Refuse to overwrite a newer selection from Undo
- **WHEN** another caller changes the slot after Select commits and the user activates Undo
- **THEN** the newer selection remains and the app reports the stale Undo without recording a replacement or clear

#### Scenario: Keep keyboard review separate from writing a reason
- **WHEN** the user types A, U, R or S in a text field or while a dialog has focus
- **THEN** no shortcut submits a review or selection; Unreviewed remains available only through the Decisions tab

### Requirement: Ask what to do when rejecting the selection

Rejecting the selected candidate SHALL open a dialog with keep, clear and replace, optional rationale, and the most recent alternatives. Keep SHALL have initial focus. Replace SHALL use an explicit alternative and its revision. Cancel or Escape SHALL record nothing and restore focus. The dialog SHALL trap Tab while open.

#### Scenario: Choose a disposition for the selected candidate
- **WHEN** the user confirms keep, clear or replace
- **THEN** the selected candidate becomes Rejected, and the slot retains its selection, clears it, or selects the chosen alternative, respectively
- **AND** replacement lists show their review state, start with up to four items, preselect the first approved alternative when present, and allow the remaining items to be reached

#### Scenario: Cancel or reject when no other candidate exists
- **WHEN** the selected candidate has no available alternative, or the user dismisses the dialog
- **THEN** Replace is disabled if there is no alternative, and dismissal records neither a review nor a selection

### Requirement: Keep decision drafts and resolve conflicts explicitly

Every decision edit SHALL send its observed record revisions. Drafts SHALL be held per form in memory and survive tab and view switches. Conflict or save failure SHALL focus an alert and keep the draft. The user SHALL choose Use latest revision or Adopt revision N as base, keep my draft after a conflict. The app SHALL NOT retry without a user action.

#### Scenario: Keep or discard a draft after a competing write
- **WHEN** an external review, selection, replacement revision, or stage change makes the submitted edit stale
- **THEN** the old request saves and exports nothing, the alert shows the latest relevant value and revision and any recorded decision provenance, and Use latest revision discards the draft
- **AND** Adopt preserves a form draft for explicit Save; for an immediate action, the Adopt click itself retries with the current revision, reopening the rejection dialog when the disposition must be chosen or confirmed again

#### Scenario: Save after returning to an unchanged draft
- **WHEN** a user leaves a decision form and returns, corrects a validation error, or explicitly retries a save that the core did not commit
- **THEN** the unsaved fields remain scoped to that record and form, and only the user action sends the next request

### Requirement: Set a human stage and inspect decision history

The asset inspector SHALL show the stage and allow setting or clearing it with an optional reason. The workbench SHALL page candidate reviews, slot selections and asset stage history newest first. It SHALL distinguish app actions from agent-reported instructions using text and icons, render reasons and instructions inertly, and disclose each selected entry's audit fields.

#### Scenario: Record stage and open its audit entry
- **WHEN** the user sets a free-text stage or uses a stage used before in the library, then clears it and opens the audit record
- **THEN** the stage entries show the successive values newest first, who acted and when, with revision, rationale and audit event ID; the audit also shows Channel, Recorded by, and Action text or Instruction, plus a review disposition where applicable

#### Scenario: Notice a reported decision without losing a draft
- **WHEN** the watcher discovers a newly committed reported decision for the current review or selection
- **THEN** the changed cell, affected filmstrip item and matching history entry show an arrival tint and a grouped polite announcement without moving focus or replacing a draft
- **AND** the reported instruction appears verbatim with its label; initial history, a local app decision, and an older page do not announce an agent arrival
- **AND** when a burst spans more than one page, the displayed range has no gap or duplicate; Load more bridges any gap and rejoins the retained older pages

#### Scenario: Report a failed history page
- **WHEN** the current history cannot be read, including while a rationale or stage draft is open
- **THEN** the app offers Try again, keeps the draft and any readable rows, and does not display an empty history in place of the failure

### Requirement: Explain an export independently of its decision

The app SHALL show the current export state and Godot display path across the selected tile, grid, review and slot details where relevant. It SHALL distinguish an active attempt, pending, exported, failed, game file modified, cleared and not connected. A failed, pending, or blocked export SHALL NOT undo a committed selection. Only a current saved result can show an export as complete.

#### Scenario: Follow an export or a clear
- **WHEN** the current selection starts exporting and finishes, or the user clears it
- **THEN** the app shows the active progress followed by the exported path and time, or reports whether exported files stayed as stale or were removed
- **AND** it shows pending startup recovery and not connected separately, without treating either as success

#### Scenario: Retry a failed export without repeating Select
- **WHEN** an export fails for the current decision and the user presses Try again
- **THEN** the alert says the selection is saved, the affected tree row and status bar report attention, and the app retries export without recording a selection
- **AND** a result for an older selection, target or library does not replace newer feedback

### Requirement: Confirm before overwriting an edited game file

A blocked result from a current direct Select, including Select with this reason, SHALL open the edited game file dialog. Blocked agent, reject-and-replace, Undo or retry results, and dismissed dialogs, SHALL show a warning with Overwrite… instead. Keep and Escape SHALL leave the game file alone. The read-only preview SHALL be scoped to the blocked status and the dialog; the app SHALL NOT retain game bytes or use an absolute game path.

#### Scenario: Review the two images and confirm overwrite
- **WHEN** a current Select or Select with this reason encounters an edited game file and the preview is available
- **THEN** the dialog shows the game's current image and metadata alongside the selection, focuses Keep the file, and says the selection was saved
- **AND** only choosing Overwrite grants consent to retry the matching blocked export

#### Scenario: Dismiss or encounter a superseded preview
- **WHEN** the user keeps the file, the agent caused the block, or the blocked attempt or file changes while previewing
- **THEN** no stale consent overwrites a file; the app shows the current warning and lets the user reopen the dialog for the current blocked attempt
- **AND** an unavailable preview shows its unavailable state without changing the selection or saving game bytes

#### Scenario: Keep other blocked actions non-modal
- **WHEN** Reject and select another, Undo, or Try again encounters an edited game file
- **THEN** the app shows the passive warning and Overwrite… without opening a dialog

### Requirement: Edit a slot export target from slot details

Slot details SHALL distinguish a name-derived default from a custom export path below the linked game's export root. Change and Use default SHALL use the target's observed revision and leave unrelated slot fields unchanged. The app SHALL present unsafe-path, overlap and stale-revision failures without discarding the entered path until the user chooses to do so.

#### Scenario: Save a custom target and return to default
- **WHEN** the user saves a safe relative target and later uses the default
- **THEN** slot details display each accepted path and mode in turn, and the selection remains unchanged

#### Scenario: Refuse a conflicting or unsafe target
- **WHEN** the requested target overlaps another slot, escapes the export root, or uses a superseded target revision
- **THEN** the app leaves the saved target alone, names the other slot for an overlap when supplied, and keeps the draft with the relevant field or conflict alert

### Requirement: Mark candidates for comparison in one slot

The candidate grid and filmstrip SHALL offer compare checkboxes and X. Marks SHALL be transient and belong to the current slot. The grid SHALL show the count, Clear marks, and Compare N when at least two candidates are marked. Compare… or C in review SHALL include the viewed candidate. No action SHALL mark more than four candidates.

#### Scenario: Compare from the grid or review
- **WHEN** the user marks candidates and opens Compare from the grid or from review
- **THEN** Compare displays the marked candidates of that slot; the first marked candidate starts active from the grid and the viewed candidate joins the comparison and starts active from review
- **AND** opening, marking, and clearing do not write review or selection records

#### Scenario: Refuse a fifth mark
- **WHEN** the user attempts to add another candidate to four marks, including by entering Compare from an unmarked candidate
- **THEN** the four marks remain unchanged and the app says “Compare shows up to 4 candidates. Remove one first.” A request from review stays in review.

#### Scenario: Compare from review without any alternatives marked
- **WHEN** the user activates Compare… or C in review with no other candidate marked
- **THEN** review stays open and the app announces “Mark one or more alternatives in the filmstrip with X, then compare.”

#### Scenario: Leave or remove candidates from a comparison
- **WHEN** the user removes marks in Compare, changes slot, or presses Esc
- **THEN** explicitly removing marks keeps Compare open with two or more columns; with one eligible mark remaining it opens review of that candidate, and with no eligible mark remaining it returns to the grid
- **AND** changing slot clears the marks; Esc returns to the same grid with the active tile current and the filters and loaded range intact

#### Scenario: Drop a mark that leaves the active grid filter
- **WHEN** a marked candidate becomes hidden outside Compare and Show hidden is off, or Show hidden is turned off while hidden candidates are marked
- **THEN** the grid count and available compare candidates exclude the out-of-scope marks while keeping the other marks

### Requirement: Compare at one scale with an active candidate

Compare SHALL display two to four columns; four use two rows below 1280 logical pixels of window width. Columns SHALL share 1:1, zoom, pan and backdrop. Fit SHALL use the smallest Fit scale needed by any eligible still in its cell. Each column SHALL offer review and Select controls. Left, Right or a click changes the active column. A, U, R and S SHALL act only on the active column's candidate outside text fields and dialogs.

#### Scenario: Compare mixed image sizes
- **WHEN** the user compares a 32-pixel sprite with a 48-pixel sprite, changes modes or zoom, and pans
- **THEN** the larger sprite stays larger at the same scale, the scale line reads “Every column uses the same scale (6×), set by the largest candidate (48 px), so sizes compare truthfully.” at that scale and size, and all columns move together
- **AND** a still that cannot be previewed shows its failure without changing the others' scale or disabling its valid decisions

#### Scenario: Reject or select the active candidate
- **WHEN** the user changes the active column and presses R for a selected candidate or S for a different candidate
- **THEN** Reject uses the existing keep, clear, or replace dialog and Select uses the existing revision guards, export and Undo
- **AND** the app does not review or select a different candidate if the active placement becomes ineligible before submission

#### Scenario: Use a control in an inactive column
- **WHEN** the user clicks a review or Select control in an inactive column
- **THEN** that column becomes active and the action uses its displayed candidate and slot revisions
- **AND** the shared zoom and pan do not reset

#### Scenario: Preserve the target and feedback while a compare write runs
- **WHEN** a compare decision write or an in-flight export from Compare has not settled and the user tries to activate another column
- **THEN** the candidate stays active until the operation settles
- **AND** one strip below the stages shows the corresponding conflict, export feedback, completion or Undo; a blocked modified export still uses the existing dialog rule
- **AND** a column whose slot only shows the Export pending state can still be activated or removed

#### Scenario: Keep a column that becomes mismatched
- **WHEN** an external edit hides a marked candidate outside the active filter
- **THEN** Compare keeps its still and shows the placement mismatch instead of changing screens
- **AND** review and selection for that candidate stay disabled until it is eligible again or explicitly removed

#### Scenario: Re-scope a settled conflict when activating a column
- **WHEN** a decision conflicts on one compare column and the user activates another after it settles
- **THEN** the strip no longer offers Adopt for the previous candidate's conflict and no review or selection is recorded for the newly active candidate

#### Scenario: Keep Left and Right for activation on the focused stage
- **WHEN** the compare stage has focus and the user presses Left or Right
- **THEN** the active column changes and the shared pan is unchanged
- **AND** Up and Down pan the images together and Home re-centres them
- **AND** Shift+arrows pan all columns or the shared game-size stage by 160 logical pixels per press until the pan reaches its bounds, without changing the active column

#### Scenario: Do not target an undisplayed candidate through review-only shortcuts
- **WHEN** the user presses H, Page Up, Page Down, comma or period in Compare, then presses S
- **THEN** the active column, its still, the linked pan and candidate visibility stay unchanged before S
- **AND** S selects the active column's candidate, not an item outside the displayed columns

#### Scenario: Activate and mark through the compare filmstrip
- **WHEN** the user clicks or presses Enter on marked and unmarked filmstrip rows, then uses X on an unmarked row
- **THEN** only an already marked row can become active by click or Enter
- **AND** X adds a column without changing the active candidate if there is room; X on a marked row removes that mark

#### Scenario: Return to Compare after following a made-from link
- **WHEN** the user opens a made-from input from the compare inspector and goes Back from the artwork-only viewer
- **THEN** the artwork-only viewer has no candidate actions, and Back restores the same marked columns, active candidate, zoom and pan

#### Scenario: Remove the active column without losing its pending result
- **WHEN** the user uses X or the remove button on the active column while its decision write or in-flight export has not settled
- **THEN** its column stays active and the app announces that it cannot be removed while the action is pending
- **AND** once the action settles and the user removes that column, the right neighbour becomes active, or the left neighbour if it was last, without resetting zoom or pan, provided Compare still has at least two columns

### Requirement: View artwork at game size

G and the Game size segment SHALL open a tile grid for a candidate or all compared candidates with a saved game link. The exact contain scale SHALL fit each still within both footprint dimensions. Fractional upscales use nearest-neighbour; a large image shrinking into its footprint uses smooth filtering. The stage SHALL show the ground line, size tag and 3× detail inset.

#### Scenario: Check an intended size on the grid
- **WHEN** the slot footprint is 1 × 1 and the game tile size is 48 px
- **THEN** a square 48 px sprite is drawn at 1×, a square 32 px sprite is drawn 48 px wide with nearest-neighbour filtering, and a 1280 × 960 painted concept fits with smooth filtering
- **AND** comparing candidates shows numbered artwork on the same grid with a matching row of names and decision badges

#### Scenario: Keep proportions for a rectangular footprint
- **WHEN** a square sprite is shown in a 1 × 2 footprint at 48 px per tile
- **THEN** the sprite remains square and is 48 px wide

#### Scenario: Use saved settings without reading a disconnected game folder
- **WHEN** a saved game link is disconnected, or the project has no saved link
- **THEN** in the first case Game size uses the saved settings without checking the game folder; in the second the segment is disabled and G does not change modes

#### Scenario: Use the applicable still and follow the active candidate
- **WHEN** the user opens a sequence on a later still, enters single Game size and then opens Compare with a GIF and a sequence
- **THEN** single Game size keeps the current still, Compare uses the first still of each candidate, and switching the active compare candidate changes the 3× inset

#### Scenario: Show available media without inventing a reference
- **WHEN** the saved pin is None, unresolved, or refers to an empty slot
- **THEN** None and unresolved pins leave no space on the stage, and an empty reference slot shows its dashed footprint and label
- **AND** a pinned selection stands to the left on the same ground line, drawn at the exact contain scale within its own footprint, so a square sprite in a 1 × 2 footprint at 48 px per tile is 48 px wide
- **AND** its label, for example “Base body › Front 64”, appears under the sprite and not in the view bar
- **AND** changing that slot's selection updates the reference without changing the pin

#### Scenario: Show a refused preview of a pinned selection
- **WHEN** the pinned slot selects a GIF or sequence whose first still cannot be previewed
- **THEN** its footprint outline shows the actual preview failure label, not “nothing selected”

#### Scenario: Do not assume a scale after a settings read fails
- **WHEN** the game-size settings or footprint read fails
- **THEN** the stage shows a load error with Try again, draws no artwork at an assumed scale, and does not permit editing the unloaded fields

#### Scenario: Pan an oversized game-size row at true scale
- **WHEN** a sprite or compare row exceeds the viewport and the user pans to its far edge
- **THEN** the stage moves from its centred starting position to reveal the edge without changing the tile size or any artwork's drawn scale

### Requirement: Set game-size scale and choose a reference

Change… SHALL open the approved Game size popover. It SHALL offer tile size and Show next to, with None and a searchable list of the owning project's slots in tree order, grouped by asset. Tile size and pin SHALL apply together on Save. Footprint width and height SHALL be editable in the view bar. These edits SHALL NOT review, select, or export artwork.

#### Scenario: Choose a slot or None with the keyboard
- **WHEN** the user opens Change…, opens Show next to, and searches for part of an asset or slot name
- **THEN** search receives focus, Unicode case-insensitive matches retain their group, and None remains available
- **AND** a matched asset name includes all that asset's slots, while a matched slot name includes only that slot; This slot follows the same filter
- **AND** arrows and Home or End move without selecting, Enter picks a row, Escape closes the list before cancelling the popover, and Tab closes the list and moves to Save
- **AND** the stage changes only after Save or Ctrl+Enter, and the app announces the saved choice

#### Scenario: Explain no matches, only this slot, or an unavailable pin
- **WHEN** the picker has no search matches, only the viewed slot, or an unavailable saved reference
- **THEN** it keeps None available and shows the applicable message: “No slots match” with the search term, “Held 48 is the only slot in Darksail so far. Slots you add to any asset in Darksail show up here.”, or “Base body › Front 64 is no longer in Darksail, so no reference shows. Pick another slot or keep None.”
- **AND** a slot with no selection remains pinnable and the viewed slot is labelled This slot

#### Scenario: Refuse invalid sizing input
- **WHEN** tile size is outside 8 to 256 px or a footprint dimension is not a whole number from 1 to 64
- **THEN** the stage retains the committed values and the UI shows “Use a tile size from 8 to 256 px.” or “Use 1 to 64 tiles for each dimension.”
- **AND** Cancel discards both popover fields without saving

#### Scenario: Save both footprint fields explicitly and recover from a stale draft
- **WHEN** the user changes width and height and moves focus before pressing Enter or Ctrl+Enter
- **THEN** blur saves nothing and Enter or Ctrl+Enter submits the pair together
- **AND** a stale popover or footprint submit leaves the stage at the latest committed values and keeps the draft for Use latest revision or Adopt revision N as base, keep my draft
- **AND** Use latest discards the draft, and Adopt preserves it without resubmitting

#### Scenario: Keep depth and focus when refreshing the picker
- **WHEN** an external write lands while the picker shows multiple pages of a search
- **THEN** it refreshes through the loaded depth without resetting the search, keeping the active row and visible scroll anchor by slot ID when those rows still match

#### Scenario: Distinguish picker read failure from no matches
- **WHEN** the active picker query fails
- **THEN** it shows a read error with Try again rather than “No slots match”

#### Scenario: Type in the footprint fields without controlling the stage
- **WHEN** the user types digits, +, − or letter shortcuts with a footprint field focused
- **THEN** no shortcut changes the viewer's mode, zoom, marks or decisions

#### Scenario: Keep a footprint draft when the catalog refreshes
- **WHEN** the user types a footprint draft and an external settings or footprint write is observed, or the active compare column changes
- **THEN** the typed values stay while the stage uses the latest committed values
- **AND** Esc in a footprint field restores the committed dimensions without saving

### Requirement: Show the newest candidate where nothing is selected

A slot row or asset row with no selection SHALL show the newest candidate that is neither hidden nor rejected, if one exists, in a dashed frame with the words "Showing newest, not selected".

#### Scenario: Show the newest candidate when nothing is selected
- **WHEN** a slot has eligible candidates and no selection, and no other slot of its asset has a selection
- **THEN** the slot row shows the newest eligible candidate in a dashed frame, and its text names that candidate after "Showing newest, not selected"
- **AND** the asset row shows the newest eligible candidate of all its slots in a dashed frame, and its text says "Showing newest, not selected"
- **AND** the small slot pictures at the right of the asset row stay empty, and the selection counts stay at zero

#### Scenario: Follow a selection or a rejection
- **WHEN** the user or an agent selects a candidate, clears a selection, or rejects the candidate that a row is showing
- **THEN** after the refresh a selected picture has no dashed frame and no "not selected" words, a cleared slot shows its newest eligible candidate again, and a rejected candidate gives way to the next eligible one

#### Scenario: Show the empty box when no candidate is eligible
- **WHEN** a slot has no selection and every candidate in it is hidden or rejected, or it is empty
- **THEN** the slot row shows the empty box and "No selection", and never shows a hidden or rejected candidate
- **AND** an asset with no selected slot whose slots are all like this shows the empty box
- **AND** a slot whose selected candidate is hidden still shows that selection, without a dashed frame

### Requirement: Show artwork pictures on the asset page

The asset page’s Artwork grid SHALL show pictures on the shared backdrop, even for artwork without a slot. Model tiles SHALL show a model stand-in instead. Other opaque files SHALL use text tiles and SHALL NOT start preview reads. Loading, damaged and unsupported artwork SHALL each look different, and no tile SHALL show unverified pixels. Tiles and slot rows SHALL together load at most two pictures at a time, and a tile SHALL load only once it is in view.

#### Scenario: Show pictures for the visible tiles
- **WHEN** an asset page opens with PNG, GIF, PNG sequence and opaque artwork, some of it captured without a slot
- **THEN** each visible picture tile shows its artwork at the largest whole-pixel scale that fits, or smoothly shrunk below 1:1, and a sequence and an animated GIF are labelled as such
- **AND** the non-model opaque tile shows `FILE` with no preview read, and tiles that were never in view start none
- **AND** when the slot rows push the whole grid below the view, no tile starts a preview read until the user scrolls to the grid

#### Scenario: Tell loading, damaged and unsupported artwork apart
- **WHEN** one tile's preview is still loading after one second, another's stored copy no longer verifies, and another's data is not a supported image
- **THEN** the first shows the Loading tag on an empty backdrop, the second shows "Stored copy damaged" in the warning colours, and the third shows "No preview" in neutral colours
- **AND** a preview that timed out is requested once more when its tile is next shown

#### Scenario: Keep the grid in place when an agent captures artwork
- **WHEN** an agent commits artwork to the asset while the user has scrolled into the grid
- **THEN** the new tile appears first with its picture, tint and New tag, the page stays at the rows in view, and their tiles move along by the number of arrivals

### Requirement: Open artwork from the asset page

One click on an Artwork tile, or Enter or Space on the focused tile, SHALL open that artwork in the viewer in artwork scope, with no candidate actions or previous and next. Escape or Back SHALL return to the asset page with that tile focused and in view, or at the same scroll position with the grid focused if the tile is no longer loaded. Opening and viewing SHALL NOT review, select or change any record. Moving to another asset, a slot or the project page SHALL close the viewer.

#### Scenario: Open artwork without a slot and return
- **WHEN** the user scrolls the Artwork grid, clicks a tile whose artwork was captured without a slot, and then presses Escape
- **THEN** the viewer shows that artwork at Fit with its facts for images or on the model stage with its facts for models, and Escape restores the asset page with the same tile focused and in view
- **AND** the catalog watermark, the reviews and the selections are unchanged

#### Scenario: Open artwork by keyboard
- **WHEN** the user tabs into the Artwork grid, moves with the arrow keys, and presses Enter or Space
- **THEN** the grid takes one Tab stop, the focused tile is scrolled into view with a focus ring, and the viewer opens that tile's artwork

#### Scenario: Leave the asset while its viewer is open
- **WHEN** the user opens another asset, a slot or the project page from the navigation pane while artwork from this asset is open
- **THEN** the chosen page appears without the earlier artwork, and a late preview reply does not bring it back

#### Scenario: Refresh the open artwork after an outside change
- **WHEN** another process changes the open artwork's record, or captures new artwork to the asset, while the viewer is open from the asset page
- **THEN** the viewer stays on the same artwork and shows its current facts, and Escape returns to the opened tile if it is still loaded, even though its position in the grid has changed

#### Scenario: Return when the opened tile is no longer loaded
- **WHEN** the user opens the last tile of a full loaded page, an agent captures newer artwork or hides the opened one so that the refreshed page no longer holds it, and the user presses Escape
- **THEN** the page keeps its scroll position, focuses the grid at the first tile in view, and loads no further artwork

### Requirement: Show a model instead of an image placeholder

The app SHALL match the binding design in `docs/design/glb-facts/mockup.html`, screenshots and design note at `fe014d9`, including copy, type, spacing, colour, icons and sizes, except for owner-approved amendments. Model tiles SHALL use the outlined cube without a checker. The app SHALL request facts only for visible tiles, at most two reads per surface shared with pictures, and ignore stale results.

#### Scenario: Show the same model at different sizes
- **WHEN** a GLB with clips and warnings appears in the slot grid, artwork grid, filmstrip and rows
- **THEN** a large slot tile shows triangles, size, GLB with clip count and warning count, and an artwork tile replaces size with warnings and tags only GLB
- **AND** small tiles and filmstrip show triangles, rows show just the cube, and the dashed newest frame remains where applicable
- **AND** the tile announces the file, model, triangles, warning count and review state without announcing the cube

#### Scenario: Do not start a hidden read
- **WHEN** a waiting tile scrolls away or a late result belongs to another artwork
- **THEN** the waiting read never starts and the late result never replaces the current tile

### Requirement: Inspect a model in place

The slot grid Facts tab SHALL show the seven approved facts under "3D model", warning titles and "See all facts" for a ready model. The viewer SHALL show a scrollable facts column beside the model stage, without repeating the inspector section. It SHALL retain the approved 44 px view bar, surrounding controls and scope. No Unreal warnings, badges or announcements SHALL appear for a Godot link.

#### Scenario: Explain the anisotropy declaration
- **WHEN** an unlinked or non-Godot project shows optional `KHR_materials_anisotropy`
- **THEN** Extensions SHALL say "Read by Unreal 5.9" without adding a warning, count or badge
- **AND** a required declaration SHALL instead say "Unreal 5.9 may refuse it" with the required warning
- **AND** a Godot link SHALL hide both judgements and all Unreal warnings

#### Scenario: Read and expand the sheet
- **WHEN** the user chooses "See all facts"
- **THEN** the column opens even if hidden, with Triangles, Size, Materials, Textures, Bones and Clips in two columns, "None" for absent values, then warnings and Meshes, Rig, Clips, Textures, Materials, Names Unreal reads and Extensions, omitting absent Rig and Clips
- **AND** the first eight meshes and clips follow file order and textures run largest first. Each longer list expands independently with Show all and collapses with Show fewer

#### Scenario: Navigate without image controls
- **WHEN** focus moves from the stage into the facts
- **THEN** the column takes one Tab stop plus its buttons and scrolls with arrows, Home and End instead of turning the model
- **AND** it announces warnings, keeps Page Up and Page Down in candidate scope and omits the decision bar and filmstrip in artwork scope

#### Scenario: Distinguish slow, unsupported and damaged files
- **WHEN** a model read is pending, the tile has waited one second, or the reader refuses the model
- **THEN** the column shows six dashes and "Reading the model…" while pending, and the tile adds "Reading…" only after one second
- **AND** a refusal replaces the whole stage with the approved damaged data, size limit with actual counts, timeout with Try again, or format card for FBX, Blender or glTF
- **AND** tiles retain "Can't read", "Too large to read" and the timeout or busy retry on next visibility up to the existing limit. Only stored damage prevents saving

### Requirement: Turn one model beside its facts

The app SHALL match the binding design note, mockup and screenshots at `docs/design/model-viewer/` in `ff3c70e` for layout, colours, type, icons, words, states, input, motion and accessibility, except for individual owner-approved amendments. It SHALL show the counted placements at rest, without playing clips, and keep the original available.

The app SHALL match placements by order, not by name. Leaving out a mesh SHALL NOT by itself hide its children.

#### Scenario: Draw counted children of an excluded mesh
- **WHEN** an excluded collision mesh has two counted children with the same name
- **THEN** both children appear in their own positions and the collision mesh does not appear

#### Scenario: Frame the visible geometry
- **WHEN** a model includes LOD 0, higher LODs, collision, misspelt names and clips
- **THEN** only the geometry in the triangle total appears, with the grid at its lowest point, the 1.8 m figure, the rest pose clip count and no playback control
- **AND** the 5 cm coin opens framed alone, Shift+F includes the figure, and models at least 0.6 m across open with the figure

#### Scenario: Use the stage without changing a review
- **WHEN** the stage has focus
- **THEN** arrows turn 15°, Shift+arrows pan 32 px, drag turns, right, middle or Shift+drag pans, wheel or + and − zoom 25%, F frames, Home resets and W cycles Shaded, Wireframe, Both, then Shaded
- **AND** W skips disabled modes. Wireframe stays disabled with a reason for alpha cutouts or blending. Shaded remains usable
- **AND** subject to those restrictions, Wireframe and Both remain available when every drawn mesh with morph targets is skinned and all its effective rest weights are zero. Node weights override mesh defaults. Excluded LOD and collision meshes do not count
- **AND** any other drawn mesh with morph targets disables both line modes for the whole model. Their tooltip and accessible description say "Lines can't be shown on a model with morph targets". The next eligible model restores the preferred mode
- **AND** the View menu closes first on Esc, review keys keep their meanings and 1 and G do nothing
- **AND** hiding facts shows their warning count on the toggle and gives the stage the full width

#### Scenario: Move through pictures and models
- **WHEN** the reviewer changes the backdrop and shading, hides facts and the figure, turns off the grid and pages through a picture to another model
- **THEN** only the backdrop is shared with pictures, mapping checker to Neutral, and picture zoom and keys still work
- **AND** the model choices return until app exit, with a fresh camera, closed menu and facts scrolled to the top

#### Scenario: Avoid misleading output
- **WHEN** some ordinary textures cannot be shown but can safely be replaced
- **THEN** the model appears with the number of failed textures, without counting one failure twice
- **AND** if geometry cannot be drawn faithfully the page reports a failure instead of silently dropping parts. A known zero triangle count shows "Nothing to show in 3D" with the clip count, and the bone count only when the facts report one

#### Scenario: Refuse unsafe coordinates
- **WHEN** the triangles all share one point or a transform exceeds finite 32-bit range
- **THEN** the page preserves facts without starting 3D or offering a retry that would repeat the refusal
- **AND** the same "This model can't be shown in 3D" card appears for an unsafe texture format or unsupported weight set

### Requirement: Keep the page usable when 3D fails

The offline Windows app SHALL open at most one model at a time. While opening or after a reported 3D failure it SHALL dim the model controls in place, keep facts, review, navigation and saving usable and announce the state. It SHALL release model resources on failure, departure and replacement.

#### Scenario: Skip transient candidates
- **WHEN** a candidate stays current for 300 ms and its facts are ready
- **THEN** the page starts the display read when the previous open has settled, shows "Opening the model…" after 300 ms of waiting and announces "Model ready" on success
- **AND** earlier departures never start an import and late results after navigation never paint

#### Scenario: Wait behind a stale import
- **WHEN** an earlier import has not settled
- **THEN** the next model keeps its facts, is not reported as failed and says "3D is still busy with another model."
- **AND** its 30 s deadline starts only when its own display read starts

#### Scenario: Retry a reported failure
- **WHEN** graphics startup fails or drawing reports device loss
- **THEN** this and subsequent drawable models show "3D view can't start on this PC" until a successful Try again or restart
- **AND** a file-specific error or a 30 s open deadline instead shows "The 3D view couldn't open this model" for that file only, with Try again. A late success cannot replace that card

### Requirement: Show small sizes in centimetres

The facts column, inspector, slot and artwork tiles SHALL choose one unit by the longest unrounded side wherever they show size. The filmstrip SHALL omit size.

#### Scenario: Round only after choosing units
- **WHEN** the longest side is 0.9996 m or exactly 1 m
- **THEN** it reads "100.0" in centimetres or "1.00" in metres respectively, with one unit suffix for width × depth × height

#### Scenario: Keep a thin side distinct from zero
- **WHEN** a side of a sub-metre model is positive but under 0.05 cm
- **THEN** it reads "<0.1" instead of the flat side's "0.0". Metres retain two decimals, absent geometry reads "None" and unknown size reads "Not checked"
