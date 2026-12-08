# Desktop workbench delta

## ADDED Requirements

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

Grid thumbnails SHALL load on demand, at most two at a time per surface. While waiting, the stage SHALL stay transparent and show the loading tag only after one second. The thumbnail and viewer SHALL distinguish damaged stored bytes, an invalid image, unsupported data, exceeded size, frame or aggregate limits, and busy decoding without displaying unverified pixels. (UI-35, MED-8, MED-16.)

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

The viewer SHALL open at Fit on double-click or Enter, replace the grid in the content pane, and focus the stage. In candidate scope it SHALL navigate previous and next in grid order. Esc or Back SHALL restore the prior view, current candidate, loaded pages and scroll. A made-from link SHALL open in artwork scope with no candidate actions or previous and next. (UI-2, UI-4, UI-7, UI-80–98.)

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

The viewer SHALL support Fit, 1:1 and whole-number zoom steps. Fit SHALL use the largest whole multiple that fits above 1:1 and a smooth fractional shrink below 1:1. Scaling at 1:1 and above SHALL use nearest-neighbour filtering. A viewer SHALL share the remembered backdrop with the grid and SHALL pan by pointer, wheel or keyboard. (UI-80–98.)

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
