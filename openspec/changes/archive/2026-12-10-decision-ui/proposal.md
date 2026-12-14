# Decision UI

## Why

M4 needs a desktop workbench for reviewing and selecting artwork, setting asset stages, and checking what happened to the selected file. The owner will do the Darksail hand check at milestone close: compare three candidates, check game size, select in the app, then verify the Godot import and the instruction recorded for a later agent selection. That check also needs `compare-and-game-size`, `godot-export`, and `decision-mcp-tools`.

## What changes

- Replace the project placeholders with the asset overview and empty state. Add New asset and New slot forms to the inspector. Closes #28 and #29.
- Put Slots first on the asset page and keep the existing artwork grid and Capture artwork control below it, including artwork captured without a slot.
- Add review states and selection to the grid. Add the review workspace, filmstrip, decision controls, selected-rejection dialog, stage editor, and decision histories with authority and audit details.
- Show the export target and export feedback from `godot-export`, including retry and the edited game file prompt. Keep comparison, game size, the export writer, and MCP tools out of this change.

## Capabilities

### New capabilities

None.

### Modified capabilities

- `desktop-workbench`: Project and asset pages, catalog creation forms, review and selection controls, decision history, and export feedback.
- `artwork-decisions`: Adds an opt-in newest-first history order and a bounded read of stages recently used in the library.
- `asset-slot-catalog`: Adds bounded overview reads for counts and selected artwork in the displayed catalog window.

## Impact

The Flutter app uses the shared catalog, decision, media, and export operations through its existing host. The shared core gains bounded catalog overview reads, a history sort option, and stage suggestions. There is no migration or change to the MCP surface. `godot-export` owns the grouped export status used by the overview and status bar.

Manual branch gate ([Specwright #258](https://github.com/sh1ny/specwright/issues/258)): the linked worktree is clean and its code and planning roots are the same checkout. `feat/decision-ui` contains only the two approved design commits above fetched `origin/main` (`0735ec70`). Neither main ref contains an archived `decision-ui` change.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Workbench scope

- **Choice:** Build the approved M4 decision UI, including issues #28 and #29 and export feedback. Leave comparison, game size, export writes, and MCP tools to their own changes.
- **Rejected:** Ship review controls without a project overview, creation forms, or export feedback.
- **Reversal cost:** Medium.
- **Important:** Yes; sets the user-visible scope and ownership across M4 changes.
- **Chosen by:** user.

### S2: Keep artwork browse on the asset page

- **Choice:** Show the approved Slots section first, then the existing Artwork grid and Capture artwork control on the same asset page.
- **Rejected:** Replace the artwork list with the slot list. That would remove the browse list for artwork captured without a slot.
- **Reversal cost:** Medium.
- **Important:** Yes; preserves an existing way to browse and capture artwork.
- **Chosen by:** user.
