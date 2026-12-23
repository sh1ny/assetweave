# Proposal

## Why

The `win32` package calls Windows and then asks for the error code in a second step. The Dart VM can clear the code in between, so the app sees a failure without its reason. PR 39 measured the loss in 409 of 96,313 opens of a locked file (commit `43ad65c`) and fixed one place. Five other places still branch on a reason that can be lost. In each of them the app then stops, or tells the user something wrong.

Nobody has reproduced a failure in these five places. Reading the code found them. The owner approved this fix as a separate change after PR 39 (2026-12-22).

No roadmap milestone is open for this change. M1 to M4 are complete, and it advances no exit criterion.

## What Changes

- **Save original as.** Saving to a new file name no longer fails with "Couldn't use the destination" when Windows' "not found" answer loses its reason.
- **Export, backup folder.** Export carries on when it cannot remove a backup folder that still holds a file, even if the "not empty" reason is lost. Today it records a failed export after the game file was already replaced.
- **Export, new folder.** Export carries on when another program creates the same folder first, even if the "already exists" reason is lost.
- **Agent config.** A config that another program creates during the edit is reported as "The file changed during the edit. Try again.", even if the reason is lost. Today the user is told to check that the file is writable.
- **Capture lookup.** An artwork folder without a manifest is skipped, as it is today, even if the "not found" reason is lost. Today the whole lookup then fails, and so does the capture that asked for it.

Out of scope: other error handling, new wording for errors that keep their reason, upgrading or replacing `win32`, the pictures from PR 39, and defending against someone who tampers with files on the user's own PC beyond what main already does.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. The specs already require these outcomes, and a lost reason can break them:

- `desktop-workbench`, "Save intact originals through native dialogs"
- `game-artwork-export`, "Preserve modifications in the game folder" and the recovery scenarios
- `agent-configuration`, "Do not replace a late first write"
- `artwork-capture`, "Resolve operation receipts across processes"

No requirement changes, so the change sets `skip_specs: true`.

## Impact

- `packages/assetweave_core`: `windows_library_probe.dart`, `game_project_paths.dart`, `content/windows_content_fs.dart`, `export/windows_export_fs.dart`, `agent_config/config_file.dart`, `agent_config/windows_config_file.dart`, and the export list in `assetweave_core.dart`.
- `apps/assetweave_app`: `media/media_save.dart`.
- No stored data, MCP tool, dependency, setting or message text changes.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Which places to fix

- **Choice:** Fix every place where a lost reason changes what the app does or tells the user something wrong. Leave the others and record why (design.md, "Places checked").
- **Rejected:** Wrap every Windows call the app makes, because most of them never read the reason.
- **Reversal cost:** low
- **Important:** yes, it sets what users see
- **Chosen by:** user (the approved brief states this rule)

### S2: No new machinery

- **Choice:** No retry framework, no wrapper over `win32`, no setting and no background work.
- **Rejected:** A layer that wraps every `win32` call, because five small local fixes cover the need.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** user (the approved brief states this rule)
