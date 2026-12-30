# Read facts from captured GLB files

## Why

Today a developer and their agent see an opaque file where they need mesh counts, size, rig details and likely Unreal import problems. This off-milestone change advances no roadmap exit criterion.

## What Changes

- Read verified GLB files on demand in core, including earlier captures. Show the same facts in the app and `media_describe`.
- Show a cube instead of a picture. Distinguish files we cannot read from damage to the stored copy. Hide Unreal warnings for projects linked to Godot.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `artwork-media`: Read model facts within fixed limits, without making models eligible for image preview.
- `mcp-stdio`: Add model details to the existing description.
- `desktop-workbench`: Show model tiles, inspector facts and the full sheet in the viewer.

## Impact

Core reads untrusted bytes. The app and console share the reader. No database migration, new tool, capture change or export change. `model-file-names` changes export suffixes separately. Both changes use the captured member name, not the artwork title.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Inspect models without drawing them

- **Choice:** Follow the approved design in `docs/design/glb-facts/` at `fe014d9` (item 766). Defend against wrong facts and files that crash, freeze or exhaust either process.
- **Rejected:** A 3D viewer, thumbnails, bundles, clip playback, model comparison, Unreal export, higher file limits and FBX or Blender parsing are outside this change.
- **Reversal cost:** medium
- **Important:** yes, the owner chose the visible behaviour.
- **Chosen by:** user

The owner will decide the recommendations marked pending owner approval in the design before implementation. The review does not grant that approval.
