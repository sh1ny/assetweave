## ADDED Requirements

### Requirement: Show library size and remaining room

The status bar SHALL show the library's logical size and available drive space. The form SHALL compare the sum of remaining file lengths with available bytes, without a margin. It SHALL allow capture when free space is unknown and keep the draft on failure.

#### Scenario: Refresh the library size
- **WHEN** the library opens or a desktop or agent capture completes
- **THEN** the status bar counts again, showing "Counting again…" only after 400 ms on a recount
- **AND** a failed count shows unknown size or the last successful size with its time or date, never a partial total

#### Scenario: Check a batch
- **WHEN** the user adds two 100 MiB files as separate saves
- **THEN** the estimate shows "Needs 200.0 MiB" and the user can proceed with that much room
- **AND** after the first succeeds only the remaining 100.0 MiB counts toward retry

#### Scenario: Show a known shortage
- **WHEN** the known file lengths exceed available bytes
- **THEN** the app shows how much more is needed, disables both capture actions and sends Ctrl+Enter to Check again
- **AND** a check that still finds too little room refreshes the numbers and check time, while enough space clears the warning and enables capture

#### Scenario: Allow a save with incomplete size information
- **WHEN** free space is unknown
- **THEN** the form shows "Free space unknown" and a neutral notice, and both otherwise valid capture actions stay enabled
- **AND** a missing file length changes "Needs" to "Needs at least" without blocking on that fact alone

#### Scenario: Retry after the drive fills
- **WHEN** the core reports that the drive filled during copy or registration
- **THEN** the app focuses the full-drive notice, lists prior successes, keeps unsaved rows marked "Not saved" and offers Try again
- **AND** an unchanged retry rechecks space and reuses the operation ID. A shortage permits receipt or orphan recovery only, prevents new copies and refreshes the notice if still blocked

### Requirement: Save large originals without loading them into the window

Save original as SHALL stream verified bytes to the chosen destination with bounded memory, independently of display limits.

#### Scenario: Save at the limit
- **WHEN** the user saves an intact 128 MiB original that cannot be shown
- **THEN** the saved file has the preserved size and digest

#### Scenario: Fail after writing starts
- **WHEN** verification fails on the last chunk or a destination write fails
- **THEN** the app publishes no partial file, preserves any previous target and reports completed sequence members
