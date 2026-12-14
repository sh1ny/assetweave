# desktop-setup Specification

## Purpose

Guide the Windows user through choosing a library, connecting a game folder, and configuring coding agents. Resume interrupted setup without creating duplicate projects or rewriting other agent entries.

## Requirements

### Requirement: Enter and leave setup without unrequested writes

The Windows app SHALL open setup on first launch without a configured library. Settings SHALL reopen setup with the selected project's choices. Only the library is required. Before confirming a library, the wizard SHALL create neither a catalog nor a pointer. A Settings rerun SHALL keep edits in memory until Finish, except for an explicit library switch.

#### Scenario: Finish without a game
- **WHEN** a new user accepts the library and skips the game project
- **THEN** the export step is not needed, the Agents step explains that a game folder is required for registration, and the user can finish without creating a catalog project or writing game files

#### Scenario: Quit or discard before confirmation
- **WHEN** a user confirms Quit before confirming a first library or confirms Discard before applying a Settings rerun
- **THEN** the first case leaves no setup writes and starts at Welcome next time
- **AND** the rerun returns to the workbench without applying its draft

#### Scenario: Switch explicitly in a rerun
- **WHEN** the user chooses Switch library in a Settings rerun after previewing a different eligible folder
- **THEN** the app opens that library without applying game or agent edits to the old library
- **AND** a new library continues as first-run setup, while an existing library opens in its own saved state
- **AND** the new library runs its startup checks and does not inherit the previous library's capture drafts, selections, or notices

#### Scenario: Do not switch during active work
- **WHEN** capture, Finish, or agent repair is active
- **THEN** the app does not switch libraries and keeps the current operation observable until it settles

#### Scenario: Keep setup when another window owns the selection
- **WHEN** a new wizard confirms a library or a rerun attempts a switch and another window owns that library
- **THEN** the app requests focus of the owner, shows the ownership reason, and keeps the wizard and its current library, if any, without changing the pointer

#### Scenario: Open a library without a setup record
- **WHEN** startup selects an existing legacy or override-selected library, or a switch adopts such a library, and its settings have no setup record
- **THEN** the app opens the workbench instead of starting another first run

#### Scenario: Preserve bad settings
- **WHEN** settings are unreadable, malformed, or contain an invalid setup record
- **THEN** the app displays an error with manual recovery guidance without replacing the file or treating it as a new draft

### Requirement: Preview and commit a library selection

The Library page SHALL show location checks and a default and custom choice, or the environment override alone. Preview SHALL NOT modify the catalog or app metadata; SQLite may manage read-only WAL sidecars. Confirmation SHALL recheck the location and create or adopt the library. It SHALL write the bootstrap pointer only when no override is active and preserve unrelated settings.

#### Scenario: Create or adopt a permitted library
- **WHEN** the user previews and confirms an eligible new folder or an existing supported library
- **THEN** the app distinguishes Create library from Use this library, shows the existing project's count for an existing library, opens the selected catalog, and saves its path to `%APPDATA%\AssetWeave\library.json` when no environment override is active
- **AND** a custom folder explains that AssetWeave does not change its permissions

#### Scenario: Keep the environment override authoritative
- **WHEN** the user opens the Library page with `ASSETWEAVE_DATA_DIR` set
- **THEN** the app shows that location and explains that changing libraries requires clearing or changing the override and reopening AssetWeave
- **AND** it refuses another location without opening it or publishing a replacement pointer
- **AND** the user can explicitly create a library in the override folder only when it already exists, is eligible, and is empty, without changing the saved pointer

#### Scenario: Do not create a missing override directory
- **WHEN** the environment overrides the library location and that directory does not exist
- **THEN** the Library step explains that the folder is missing and blocks Create library without creating a directory or catalog
- **AND** if the directory disappears after preview, confirmation refuses without creating a directory or catalog

#### Scenario: Reopen the library this window already owns
- **WHEN** the catalog host fails while the window still holds the desktop lease and the user confirms that same library in setup
- **THEN** the app reopens it using the held lease and restores the workbench selection or an existing saved draft, without publishing a pointer

#### Scenario: Refuse unsafe or occupied locations
- **WHEN** the user selects a forbidden location or a nonempty directory without a catalog
- **THEN** the wizard displays the path-free refusal, marks later checks as not checked where applicable, blocks confirmation, and leaves the folder and pointer unchanged

#### Scenario: Warn only for incomplete sync detection
- **WHEN** sync-root detection cannot complete but all other eligibility checks pass
- **THEN** the wizard displays the warning and the location-check results and permits confirmation
- **AND** a known sync root is refused even if discovery of other roots is incomplete

#### Scenario: Preview an older or unsupported catalog
- **WHEN** a selected folder holds a supported older catalog or a catalog the app cannot open
- **THEN** the older catalog shows its project count and that confirmation will upgrade it without migrating during preview
- **AND** the other catalog shows the refusal and blocks confirmation

#### Scenario: Recover after pointer publication fails
- **WHEN** the library opens on confirmation but the app cannot publish the pointer
- **THEN** it leaves the previous pointer unchanged, reports the error, and does not report the step as saved
- **AND** the valid library can be adopted on retry without recreating it

### Requirement: Resume an accepted library's setup

The wizard SHALL keep an incomplete first-run draft in library settings after acceptance, including the current step and earlier valid choices. Both entry modes SHALL persist Finish intent before domain writes. Start over SHALL reset unapplied choices without deleting the library or claiming to undo completed writes.

#### Scenario: Return after quitting with a draft
- **WHEN** the user confirms Quit after accepting a library and then reopens the app
- **THEN** setup opens at the saved step, shows the saved choices and resume notice, and does not change the game folder on startup

#### Scenario: Resume after an interrupted Finish
- **WHEN** Finish has persisted part of its work in either first run or a Settings rerun before the app exits
- **THEN** the app restores the Finish state and identifies completed work before offering a retry
- **AND** it does not claim that nothing was written or create another project when the user retries

#### Scenario: Start over after a partial Finish
- **WHEN** the user starts over after Finish created a project but did not complete
- **THEN** the wizard returns to the Library step and keeps the created project selected instead of creating it again

#### Scenario: Discard a rerun after a partial Finish
- **WHEN** a user starts over after a partial Settings rerun Finish and then discards its reset choices
- **THEN** the next launch opens the workbench, not the discarded rerun, and committed work remains
- **AND** Discard does not write settings
- **AND** the Discard confirmation explains that previously saved work stays in place and does not say that nothing was applied or that the setup is unchanged

### Requirement: Choose a game connection and export root

The wizard SHALL preview a folder and export root using the registry checks. It SHALL allow creating a project, linking an unlinked project, or explicitly relinking the selected project at its current revision. It SHALL show `res://art/` by default for Godot 4 and `art/` for generic folders. Browsing SHALL NOT write to the game folder. Setup SHALL retain the existing clear policy without exposing a control for it.

#### Scenario: Preview a game and an export root
- **WHEN** the user selects a Godot 4 folder with an application name or a plain folder, including Godot 3
- **THEN** setup shows the detected name and folder type, prefills the new project name, and shows the export root in the matching path format
- **AND** the user can choose an eligible existing project instead and an existing or allowed missing export subfolder

#### Scenario: Refuse an invalid folder
- **WHEN** the folder itself is a link or cloud placeholder, is not fixed-local, overlaps the library, or the export selection escapes the game or uses `.godot`
- **THEN** setup shows the registry's reason and blocks Next without writing or creating an export directory

#### Scenario: Offer recovery for conflicts and missing projects
- **WHEN** Finish finds a folder claimed by another project, a stale link revision, or a previously chosen project that no longer exists
- **THEN** it keeps the draft and reports the failure without editing agent files
- **AND** it identifies the claiming project on a duplicate and directs the user to relink it rather than offering unlink or transfer

#### Scenario: Open a rerun for the selected project
- **WHEN** the user starts setup with a selected project, or opens its game status chip to relink
- **THEN** the wizard uses the selected project and its saved choices, and changing its folder requires an explicit revision-checked relink
- **AND** choosing another existing project can link an unlinked project but does not silently replace another project's link

### Requirement: Apply setup and report file outcomes

Finish SHALL confirm the reviewed choices, save the game link, and write only the selected project-level agent configs and notes. Setup SHALL show progress and independent results. It SHALL remember completed work so a retry does not create another project or repeat successful writes. It SHALL save only successful agent targets for startup repair.

#### Scenario: Finish and open the workbench
- **WHEN** the user confirms Finish with a game, agents, and optional notes
- **THEN** setup connects the project, uses the installed MCP executable, preserves other entries, and requests ignore rules by default unless the user opted out
- **AND** Done shows the successful clients and their next steps; Open AssetWeave selects the linked project, focuses its heading, updates the title, and shows the setup banner

#### Scenario: Report and retry a failed config file
- **WHEN** one selected client file fails validation or cannot be published
- **THEN** Done names the file and reason, does not list that client as configured, and preserves the successful changes
- **AND** Try again attempts the failed work without undoing completed work

#### Scenario: Resume after the agent targets were saved
- **WHEN** Finish saved the agent targets and the app exits before recording the results
- **THEN** the retry reports the configured clients and completes setup without a link conflict
- **AND** it does not write those configs again or advance the link revision

#### Scenario: Keep registrations when a client is deselected
- **WHEN** a rerun deselects a client whose registration was saved
- **THEN** Finish does not remove its config or its repair target

#### Scenario: Refuse agent setup for a missing bundled executable
- **WHEN** Finish is about to register a client and the bundled MCP executable is missing or not a regular file
- **THEN** setup reports that the install lacks a usable MCP executable without writing config, ignore rules, notes, or registration targets for that action

### Requirement: Navigate setup by keyboard and assistive technology

Setup SHALL provide a keyboard-operable rail, page and footer, announce page and result changes, and show each result with words as well as color. The layout SHALL keep the approved rail and scroll the page at the minimum window size.

#### Scenario: Visit an earlier step
- **WHEN** the user moves among visited rail entries with the arrow keys and activates one with Enter or Space
- **THEN** setup shows that page, focuses its heading, and announces the step number and name
- **AND** F6 and Shift+F6 cycle the rail, page, and footer

#### Scenario: Block an incomplete step without losing focus
- **WHEN** a user activates an unavailable primary action or opens and cancels the quit confirmation using Escape
- **THEN** the primary explains why it cannot continue without leaving the step
- **AND** the quit dialog starts on Keep going and returns focus to the footer when dismissed
