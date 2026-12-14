# Proposal

## Why

A new Windows installation opens the workbench without guiding the user through library selection, game linking, or agent registration. The last M2 change connects the shipped library checks, game registry, and config writer to the desktop setup flow.

## What Changes

- Add the approved six-step setup flow for first launch and Settings. Let the user resume after choosing a library, or cancel a Settings rerun without applying its draft.
- Preview the selected library without changing catalog data or app files. Create or adopt it on confirmation, then save the bootstrap pointer unless `ASSETWEAVE_DATA_DIR` already selects that folder. The override blocks other choices in setup and requires an existing catalog on desktop and MCP startup. Setup can initialize the override only in an eligible folder that already exists and is empty.
- Preview and link a Godot 4 or plain game folder, choose an export root, and configure the selected project-level agent clients and notes. Finish can resume after interruption and retry failed files without repeating successful work.
- Show the game connection in the header and offer explicit startup repair for stale saved agent registrations. Use the existing workbench banner layout. State that unrelated config entries stay as they are without showing exact counts.
- Defer the option to remove unchanged exports when a selection is cleared to M4. The registry continues to use `keep`. Do not add a migration, export files, change registry ownership rules, or add MCP tools.

## Capabilities

### New Capabilities

- `desktop-setup`: Owns the setup pages, resumable first-run draft, Finish, and the hand-off to the workbench.

### Modified Capabilities

- `library-storage`: Distinguish an existing-only open from an explicit creation request and report structured location checks.
- `desktop-workbench`: Show the library-unavailable actions, game connection status, and startup repair banner.
- `mcp-stdio`: Refuse missing catalogs on project-bound and environment-selected launches without changing discovery.
- `project-catalog`: Let desktop setup replay audited creation using a UUID reserved before Finish.

## Impact

- The Windows app gains a folder picker and setup views. The background host continues to own filesystem and catalog operations.
- Setup uses the existing registry and agent config writer. SQLite schema and MCP tool contracts stay unchanged.
- Implements M2 Appendix B ONB-1..ONB-6, startup wiring for ONB-12, the desktop part of ONB-14, and UI-8. The M2 clean-machine agent walkthrough remains an owner check.

## Branch gate

Checked manually under the approved linked-worktree workaround in sh1ny/specwright#258. The planning root and code checkout are the same worktree. `feat/first-run-wizard` was clean on the fetched `origin/main` base `df5b1a3` plus the sole owner-approved design commit. Neither main ref contained an earlier archive for this change.

The branch was rebased onto `a19bc35` after `media-and-viewer` merged. The wizard adds no migration.
