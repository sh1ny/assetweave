## MODIFIED Requirements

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

The viewer SHALL open at Fit for images or on the facts sheet for models on double-click or Enter, replace the grid in the content pane, and focus the stage. In candidate scope it SHALL navigate previous and next in grid order. Esc or Back SHALL restore the prior view, current candidate, loaded pages and scroll. A made-from link SHALL open in artwork scope with no candidate actions or previous and next. (UI-2, UI-4, UI-7, UI-80–98.)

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

### Requirement: Show artwork pictures on the asset page

Each tile in the asset page's Artwork grid SHALL show its artwork's picture on the shared backdrop, including artwork captured without a slot. A model tile SHALL show its model stand-in instead. Any other opaque file SHALL show a text tile and SHALL NOT start a preview read. Loading, damaged and unsupported artwork SHALL each look different, and no tile SHALL show unverified pixels. Tiles and slot rows SHALL together load at most two pictures at a time, and a tile SHALL load only once it is in view.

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
- **THEN** the viewer shows that artwork at Fit with its facts for images or as a facts sheet for models, and Escape restores the asset page with the same tile focused and in view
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

## ADDED Requirements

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

The slot grid Facts tab SHALL show the seven approved facts under "3D model", warning titles and "See all facts" for a ready model. The viewer SHALL show the full scrollable sheet instead of a picture, without repeating the inspector section. It SHALL retain the approved 44 px view bar, surrounding controls and scope. No Unreal warnings, badges or announcements SHALL appear for a Godot link.

#### Scenario: Explain the anisotropy declaration
- **WHEN** an unlinked or non-Godot project shows optional `KHR_materials_anisotropy`
- **THEN** Extensions SHALL say "Read by Unreal 5.9" without adding a warning, count or badge
- **AND** a required declaration SHALL instead say "Unreal 5.9 may refuse it" with the required warning
- **AND** a Godot link SHALL hide both judgements and all Unreal warnings

#### Scenario: Read and expand the sheet
- **WHEN** the user chooses "See all facts"
- **THEN** the fixed row shows Triangles, Size, Materials, Textures, Bones and Clips, with "None" for absent values, then warnings and Meshes, Rig, Clips, Textures, Materials, Names Unreal reads and Extensions, omitting absent Rig and Clips
- **AND** the first eight meshes and clips follow file order and textures run largest first. Each longer list expands independently with Show all and collapses with Show fewer
- **AND** at 1440 × 900 the six facts and four sample warnings fit before scrolling, and at 1024 × 720 the six facts and first two warnings fit

#### Scenario: Navigate without image controls
- **WHEN** a model opens in candidate scope
- **THEN** the sheet has one Tab stop plus its buttons, announces a warning heading if present and scrolls with arrows, Home and End
- **AND** Page Up and Page Down still change candidates, Compare remains, and Fit, zoom, backdrop and Game size controls are absent and their shortcuts do nothing
- **AND** opening in artwork scope omits the decision bar and filmstrip

#### Scenario: Distinguish slow, unsupported and damaged files
- **WHEN** a model read is pending, the tile has waited one second, or the reader refuses the model
- **THEN** the sheet shows six dashes and "Reading the model…" while pending, and the tile adds "Reading…" only after one second
- **AND** malformed data shows "Can't read", a limit shows "Too large to read" with the actual limit in the viewer, and a timeout or a busy result for a model shows "Reading timed out" with Try again in the viewer and a retry on next visibility
- **AND** FBX, .blend and .gltf name their format without facts. The inspector identifies the model kind. Only stored damage uses the existing damage warning and prevents saving
