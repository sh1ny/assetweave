# Keep model extensions on export

## Why

A selected GLB reaches the game folder as `.bin`, so the game editor cannot tell which importer to use. This off-milestone change advances no roadmap exit criterion.

## What Changes

- Use known model extensions for new default exports to Godot and plain folders. Keep custom paths exact.
- A completed default `.bin` moves on the next explicit retry or selection. Startup recovery handles pending writes. The usual checks protect edited files.
- Export only the captured file. A `.gltf` that needs separate buffers or textures will still need those files in the right places.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `game-artwork-export`: Choose a safe model suffix and preserve existing export ownership.

## Impact

Core export planning and its Windows tests change. The library format, capture limits, app controls and MCP contract stay the same.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Limit this change to file names

- **Choice:** Change default export names only. Keep the existing ledger, overwrite checks and one-file capture rule for models.
- **Rejected:** Reading model facts, bundles, viewers, thumbnails, animation, higher limits and Unreal export each need work beyond naming.
- **Reversal cost:** low
- **Important:** yes, users see the file name.
- **Chosen by:** user

The owner approved D1, D2 and D3 on 2026-12-30 in item 762, event e21051.
