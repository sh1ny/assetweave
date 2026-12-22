# Proposal

## Why

The project page and the asset page show no pictures until artwork is selected. The asset page's Artwork grid never shows one: each tile prints its kind, such as `PNG`, and cannot be opened. Someone picking artwork has to open every slot to see what was captured, and cannot open artwork captured without a slot at all.

This is a fix from the period of real use that follows M4 in `ROADMAP.md` (Now and Next). It belongs to no backlog milestone and advances no exit criterion.

## What Changes

- Each Artwork tile on the asset page shows the artwork's picture. Opaque files keep a text tile. Loading, damaged and unsupported artwork each look different.
- One click on an Artwork tile opens the artwork in the viewer, including artwork captured without a slot. Escape returns to the asset page at the same place.
- A slot row with no selection shows the newest candidate that is neither hidden nor rejected. A dashed frame and the words "Showing newest, not selected" mark it.
- An asset row on the project page does the same when none of the asset's slots has a selection.
- The grouped overview read returns that artwork, so no row makes its own read.

Viewing still never reviews or selects anything.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `asset-slot-catalog`: the bounded overview read also returns the newest eligible candidate where nothing is selected.
- `desktop-workbench`: overview rows show and mark that candidate, and the asset page's Artwork grid shows pictures and opens artwork.

## Impact

- `packages/assetweave_core`: `catalog_overview.dart` returns two more fields. The library schema does not change and there is no migration.
- `apps/assetweave_app`: the overview rows, the Artwork grid, the content pane's routing, and the media session when no slot is open.
- `DESIGN.md` §21.2 gains a short description of the two overview pages.
- The MCP server does not use the overview read and does not change. No dependency changes.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Fix three places and nothing else

- **Choice:** Change the Artwork grid, the slot rows and the asset rows. Reuse the thumbnail queue, its limit of two loads at a time per surface, and the existing decode budgets.
- **Rejected:** Add a History panel or a versions view (ROADMAP Appendix B, UI-120), a new selection or review action, a new cache, a background job or a setting. The owner put these out of scope.
- **Reversal cost:** Low.
- **Important:** Yes; changes what users see.
- **Chosen by:** user.

### S2: Fall back to the newest candidate that is not hidden and not rejected

- **Choice:** With no selection, show the newest shown candidate that is not rejected. Show the empty box if none is left. The owner answered "No, show the newest one not rejected".
- **Rejected:** Show the newest shown candidate whatever its review, which would put a rejected picture on the overview.
- **Reversal cost:** Low.
- **Important:** Yes; changes what users see and what the overview read returns.
- **Chosen by:** user.

### S3: Mark it with a dashed frame and words

- **Choice:** Draw a dashed frame around the picture and write "Showing newest, not selected" in the row. The owner answered "A: dashed frame".
- **Rejected:** A corner badge on the picture, or text alone.
- **Reversal cost:** Low.
- **Important:** Yes; changes what users see.
- **Chosen by:** user.

### S4: Keep the small slot pictures for selections

- **Choice:** The 40 px pictures at the right of an asset row stay empty until their slot has a selection. The owner answered "Yes, selected pictures only".
- **Rejected:** Show the fallback there too, which leaves no room for its marking.
- **Reversal cost:** Low.
- **Important:** Yes; changes what users see.
- **Chosen by:** user.

### S5: Keep the scroll position when the opened tile is no longer loaded

- **Choice:** Newer artwork can push the opened tile off the loaded page while its viewer is open. Escape then keeps the scroll position and focuses the grid. The owner answered "Keep the scroll position". In every other case Escape returns to the opened tile.
- **Rejected:** Load more pages until the tile is found. It needs another read and a wait for a rare case.
- **Reversal cost:** Low.
- **Important:** Yes; changes what users see.
- **Chosen by:** user.
