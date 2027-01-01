## MODIFIED Requirements

### Requirement: Preserve modifications in the game folder

The core SHALL check current bytes against the last successful record and unfinished plans before replacing files. An unknown hash SHALL block replacement unless the caller authorizes retry. The agent SHALL submit a fresh human instruction for overwrite. App overwrite SHALL require the token from a current preview. Reading a preview SHALL NOT store the game file. Clearing SHALL NOT ask to overwrite or delete an edited file.

#### Scenario: Block an edit and authorize a retry
- **WHEN** a target is edited by hand after export and a caller selects another original
- **THEN** the new decision is saved and its export is `blocked-modified`; the game file remains unchanged
- **AND** a normal retry remains blocked, but an authorized overwrite retry can restore the selected original
- **AND** an agent overwrite without a nonblank reported instruction returns `MISSING_AUTHORITY` and leaves the file unchanged
- **AND** the app cannot supply an instruction on overwrite retry; the core returns `INVALID_REQUEST`

#### Scenario: Read a preview without adopting the game file
- **WHEN** the app requests a preview of a blocked target through its current slot status
- **THEN** for a safe, readable file up to 32 MiB with verifiable changes, the app can show the file's current bytes, modification time and size, and receives a token tied to the attempt and observed modifications
- **AND** an unsafe, superseded or unreadable preview target yields no bytes; the preview creates no artifact or ledger entry and accepts no arbitrary path

#### Scenario: Refuse stale preview consent
- **WHEN** the app previews a modified file and another edit changes it before the app confirms overwrite
- **THEN** the overwrite retry reports `blocked-modified` without replacing the file

#### Scenario: Preserve the file actually displaced by a competing rename
- **WHEN** another program renames edited bytes over the destination after the last preflight check
- **THEN** a verified restoration returns `blocked-modified`; if restoration cannot safely complete, export returns `failed` with the game-relative recovery path
- **AND** restoration is attempted only while the export's own publication still occupies the target, and no new publication discards the edited bytes

#### Scenario: Clear while game files are edited
- **WHEN** the caller clears a selection whose export includes both unchanged and edited files
- **THEN** the default policy keeps every file and exposes the clear as stale, and the opt-in policy removes only unchanged files
- **AND** neither policy prompts to overwrite or deletes an edited game file, and a later selection that would replace one reports `blocked-modified`
- **AND** status includes the paths left after clear, including edited files, without treating edited hashes as export ownership

#### Scenario: Reuse an unchanged kept file
- **WHEN** the caller selects, clears under the keep policy, and selects a different candidate at the original target
- **THEN** the kept hash remains a valid export baseline and the new selection replaces the file without a false modification warning

#### Scenario: Do not grant blind overwrite consent
- **WHEN** the modified target exceeds 32 MiB or its image exceeds 16,777,216 pixels or cannot decode
- **THEN** the app cannot confirm overwrite and leaves the modified file alone
- **AND** above 32 MiB no preview bytes cross to the window

## ADDED Requirements

### Requirement: Transfer large selections with bounded memory

Export SHALL stream checks, writes and comparisons in bounded chunks through the 128 MiB member limit, independent of preview eligibility.

#### Scenario: Replace an unmodified large selection
- **WHEN** the caller exports a 128 MiB original and then selects a different one
- **THEN** each published file has its selected digest and the first file's size does not block replacement

#### Scenario: Stop a failed write
- **WHEN** the destination fills during the temporary write or the source fails verification
- **THEN** the attempt reports `failed`, retains the selection and leaves the previous target intact
