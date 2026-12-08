# Proposal

## Why

M3 can capture and retain artwork, but the desktop cannot yet show what landed in a slot or let the owner inspect its pixels and provenance. This change completes the media fixture checks and gives the owner the workbench needed for M3's Explorer capture, made-from, and hide checks. Those checks use the owner's real workflow at milestone close; this change verifies the same operations in a temporary library.

## What Changes

- Verify PNG and GIF previews without changing the saved bytes. Check the full artwork for descriptions and MCP previews, check only the members attempted for a thumbnail, and re-verify the current member before the open viewer displays it.
- Build the approved slot grid, viewer, Facts and Placement tabs. Preserve the active grid when opening artwork, allow hiding with Undo, and let the user correct an existing prompt, model, or producer assertion.
- Save exact originals through the native picker. Replace a single file atomically only after the Windows dialog confirms it. Save a sequence under its captured names without overwriting existing files.
- Expose six catalog reads, three media operations, two provenance operations, and `lineage_inputs` over MCP. Add two resource templates. The original tool returns base64 only in structured data.

## Capabilities

### New Capabilities

- `artwork-media`: verified media descriptions, thumbnails, previews, and render limits.

### Modified Capabilities

- `asset-slot-catalog`: provide slot-local counts and newest-first candidate pages for the desktop grid without changing the existing catalog order.
- `desktop-workbench`: browse candidates and inspect, hide, save, and read their artwork, placement, and provenance.
- `mcp-stdio`: serve catalog, media, provenance, and lineage reads and the existing assertion correction, plus two resource templates.

## Impact

`assetweave_core` owns verification, decode, catalog queries, and shared MCP operation contracts. The Flutter app consumes typed results through its existing host. The Windows runner adds save-file and folder dialogs. The stdio adapter registers operations and resources; nothing listens on a network port. No migration or change to the capture label contract is planned.

The manual branch-gate check used the linked-worktree workaround in sh1ny/specwright#258. The branch starts at main `41e5075` with only the owner-approved design commit `96aeb4a` on top. The planning root is this checkout, main has no archived change of this name, and the tracked tree was clean before scaffolding.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Ship a still viewer in M3

- **Choice:** Show PNG and the first GIF frame, report GIF frame count, and step through PNG sequence files in capture order. Leave clips, playback, requests, gaps, and decisions to their roadmap changes.
- **Rejected:** GIF playback or frame stepping now. The viewer would need timing and frame controls that M3 does not ship.
- **Reversal cost:** medium
- **Important:** yes, changes what the user sees and sets the milestone scope.
- **Chosen by:** user

### S2: Correct existing facts only

- **Choice:** Allow correction of recorded prompt, model, and producer. Keep Made at, unrecorded fields, and input links read-only. Open made-from artwork without a slot's previous and next controls.
- **Rejected:** Create first assertions or edit inputs from the viewer. Both add operations outside the milestone.
- **Reversal cost:** medium
- **Important:** yes, binds the operation contract and the viewer scope.
- **Chosen by:** user

### S3: Save originals outside the library

- **Choice:** Require native confirmation before an atomic single-file replacement. For a sequence, preserve names and refuse invalid or colliding targets before writing. Never overwrite a sequence member. If publication fails after it starts, keep completed files and report how many were saved. Refuse destinations inside the library.
- **Rejected:** Silent replacement, renaming sequence members, and deleting completed output on a mid-save failure. The first two change what was requested; the last can remove a file the user or another program has since edited.
- **Reversal cost:** medium
- **Important:** yes, controls writes to the user's files.
- **Chosen by:** user

### S4: Keep the v1 tool budget

- **Choice:** Add the twelve tools and two resource templates listed for this change in ROADMAP M3.
- **Rejected:** Add clip, request, gap, or separate first-assertion tools. Those are outside the approved v1 milestone.
- **Reversal cost:** medium
- **Important:** yes, binds the MCP discovery contract.
- **Chosen by:** user
