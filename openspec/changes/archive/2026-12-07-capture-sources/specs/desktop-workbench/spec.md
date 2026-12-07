# Desktop workbench delta

## MODIFIED Requirements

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

## ADDED Requirements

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
