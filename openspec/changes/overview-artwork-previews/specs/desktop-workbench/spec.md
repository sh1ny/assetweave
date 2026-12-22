# desktop-workbench

## MODIFIED Requirements

### Requirement: Browse project assets and asset slots

A project SHALL show its assets, notes, revision and export summary in place of the milestone placeholders. An asset SHALL show its stage, notes, revision and slots before its existing Artwork grid and Capture artwork control. Rows SHALL open their asset or slot and show selection and export information where available. A row with no selection SHALL show the newest candidate that is neither hidden nor rejected, if one exists, in a dashed frame with the words "Showing newest, not selected". A refresh SHALL use grouped overview reads for row counts, selection previews and export summaries, with no per-row host read.

#### Scenario: Open a populated project and an asset
- **WHEN** a project with assets opens and the user activates an asset row
- **THEN** the project rows show stage, slot and selection counts, and export summary, and the asset page lists named slots with candidate counts, selection thumbnails or empty markers, and export status
- **AND** the existing artwork grid and Capture artwork control remain below Slots, including artwork captured without a slot and live agent arrivals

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

#### Scenario: Distinguish an empty overview from a failed read
- **WHEN** a project or asset loads with no children, is still loading, or its child list cannot be read
- **THEN** it shows the matching empty state with New asset or New slot, loading rows, or an alert with Try again, respectively
- **AND** a failure never shows a false zero count or replaces loaded rows with the empty state

#### Scenario: Keep overview rows when a summary fails
- **WHEN** an overview read cannot supply the counts or export status for the displayed records
- **THEN** the rows remain navigable and the unavailable summary is identified without showing zero slots, zero selections, or an up-to-date export count as a substitute

## ADDED Requirements

### Requirement: Show artwork pictures on the asset page

Each tile in the asset page's Artwork grid SHALL show its artwork's picture on the shared backdrop, including artwork captured without a slot. An opaque file SHALL show a text tile and SHALL NOT start a preview read. Loading, damaged and unsupported artwork SHALL each look different, and no tile SHALL show unverified pixels. Tiles and slot rows SHALL together load at most two pictures at a time, and a tile SHALL load only once it is in view.

#### Scenario: Show pictures for the visible tiles
- **WHEN** an asset page opens with PNG, GIF, PNG sequence and opaque artwork, some of it captured without a slot
- **THEN** each visible picture tile shows its artwork at the largest whole-pixel scale that fits, or smoothly shrunk below 1:1, and a sequence and an animated GIF are labelled as such
- **AND** the opaque tile shows `FILE` with no preview read, and tiles that were never in view start none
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
- **THEN** the viewer shows that artwork at Fit with its facts, and Escape restores the asset page with the same tile focused and in view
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
