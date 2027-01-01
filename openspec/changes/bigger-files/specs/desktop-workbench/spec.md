## ADDED Requirements

### Requirement: Show library size and remaining room

The app SHALL show the library's logical file bytes, free bytes available to this user and when it checked. Before saving, it SHALL compare the remaining selection plus 8 MiB per outstanding capture with available bytes. It SHALL keep the draft when the check fails.

#### Scenario: Check a batch
- **WHEN** the user adds two 100 MiB files as separate saves
- **THEN** the estimate is 216 MiB and the user can proceed with that much room
- **AND** after the first succeeds only the unsaved file and its margin count toward retry

#### Scenario: Show a shortage or unknown value
- **WHEN** the estimate exceeds free space or available space or source size is unknown for a new save
- **THEN** the app shows the shortage or which check failed, prevents that save and allows another check
- **AND** an incomplete folder scan shows unknown usage rather than a partial or zero total and does not itself block saving

#### Scenario: Retry after the drive fills
- **WHEN** the core reports that the drive filled during copy or registration
- **THEN** the app shows that message, keeps the draft and does not say the library is busy or that nothing changed
- **AND** an unchanged retry reuses the operation ID and reaches the core even when the estimate exceeds free space

### Requirement: Save large originals without loading them into the window

Save original as SHALL stream verified bytes to the chosen destination with bounded memory, independently of display limits.

#### Scenario: Save at the limit
- **WHEN** the user saves an intact 128 MiB original that cannot be shown
- **THEN** the saved file has the preserved size and digest

#### Scenario: Fail after writing starts
- **WHEN** verification fails on the last chunk or a destination write fails
- **THEN** the app publishes no partial file, preserves any previous target and reports completed sequence members
