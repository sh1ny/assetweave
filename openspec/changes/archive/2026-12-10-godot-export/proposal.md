# Export the selected artwork to Godot

## Why

M4 needs the original artwork to appear in the game when someone selects it, without replacing edits made in the game folder. This change covers the automated export checks in the M4 exit criteria. The owner checks the Godot editor and app and agent flows at milestone close, after the UI and MCP changes land.

## What changes

- Resolve a slot's default or custom target below the linked game's export root. Prevent overlapping claims, including across nested game folders.
- Export a committed selection's original files by atomic replacement. Keep an append-only record of the intended files, written hashes, and selection audit. Resume interrupted exports without mistaking partial writes for human edits.
- Block replacement of edited files unless the caller authorizes retry. Clearing a selection keeps the game files by default. The opt-in clear policy removes only unmodified exports.
- Expose target, state, retry, and a read-only preview of an edited game file through the app service. Read visible slot statuses and asset summaries in batches, including the project attention count. Preview a default target for a proposed slot without creating or reserving it. Do not copy game files into the library.

## Capabilities

### New capabilities

- `game-artwork-export`: Export targets, file ownership, post-selection writing and recovery, and export feedback.

### Modified capabilities

- `artwork-decisions`: Return the outcome of an export triggered by a committed selection write.
- `game-project-registry`: Allow the owner to set the clear policy on a game link and protect reserved files when the location changes.

## Impact

The Dart core adds a catalog migration and owns all export rules. The desktop isolate carries typed results and starts recovery. Existing MCP tools and app screens are unchanged. `decision-ui` owns the feedback controls and `decision-mcp-tools` owns tool registration. Tile size and footprint belong to `compare-and-game-size`.

The manual branch gate from [Specwright #258](https://github.com/sh1ny/specwright/issues/258) verified that `feat/godot-export` was clean, pointed at fetched `origin/main` (`0735ec70`), and had no existing or archived change on either main ref. Code and planning use the same checkout.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Core and desktop service only

- **Choice:** Implement the export behavior and typed service for the approved M4 design. Expose a temporary read of the edited file for the dialog, bounded summary and slot reads for the project page, and a default-target hint for the new-slot form. The clear policy is service-only in M4; its control belongs to M8 `ui-and-accessibility`.
- **Rejected:** Add screens, MCP tools, or game-size settings here. Each belongs to a separate M4 change.
- **Reversal cost:** Medium.
- **Important:** Yes. Downstream changes depend on this interface.
- **Chosen by:** user.
