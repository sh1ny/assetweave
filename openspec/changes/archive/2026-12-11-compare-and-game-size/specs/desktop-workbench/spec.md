# Candidate compare and game size

## ADDED Requirements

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
