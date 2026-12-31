## MODIFIED Requirements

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

## ADDED Requirements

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
- **AND** W skips disabled modes. Both line modes stay disabled with a reason for unproven skinning or depth, and Wireframe stays disabled for alpha cutouts or blending. Shaded remains usable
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
