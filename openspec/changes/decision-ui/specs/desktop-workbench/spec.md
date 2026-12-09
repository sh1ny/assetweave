# Desktop workbench decisions

## ADDED Requirements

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
