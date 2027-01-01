# Save, show and export full-size artwork

## Why

The library refuses 35 of 220 models and one of 22 concept pictures. None of the 22 pictures fits the viewer, and 31 models exceed its texture budget. This is off-milestone like `model-viewer`. It advances no roadmap exit criterion.

## What Changes

- Save and export a file up to 128 MiB. Keep 128 MiB per capture. Show the library size and check free space before saving.
- Show PNGs up to 20,971,520 pixels and models with up to 167,772,160 texture pixels. Keep GIF limits.
- Keep large originals out of agent replies. Give agents verified facts and instructions for getting the file instead.
- **BREAKING**: Opening a library upgrades its catalog. Older apps and consoles must close first and cannot reopen it afterward.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `library-storage`: upgrade without changing artwork or history.
- `artwork-capture`: raise the member limit and check free space.
- `desktop-workbench`: report disk use and stream Save original as.
- `artwork-media`: bound picture and model work.
- `game-artwork-export`: stream larger originals without expanding overwrite consent.
- `mcp-stdio`: bound original replies for tools and resources.

## Impact

Windows desktop, shared core, SQLite, console, release checks and user instructions. Protect against damaged or hostile files exhausting memory or hanging the app, a full drive leaving partial records and an upgrade losing or hiding art. Use main's dependencies. No need for PR 42.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Full-size originals

- **Choice:** Keep exact originals and support the measured models and pictures together. Check one release on the owner's PC.
- **Rejected:** Smaller source copies lose detail. Bundles, clip playback, Unreal support, deletion, compression, the stale retry tile and suggested .bin names are separate work.
- **Reversal cost:** high
- **Important:** yes, stored data and visible behaviour
- **Chosen by:** user

### S2: Limits and refusals, pending owner approval

- **Choice:** Recommend the limits above, verified metadata above the 32 MiB agent limit, unchanged modified-game preview limits and no new capture when space is unknown. Keep the one-second pause limit. See design for alternatives. Plan approval does not authorize the build.
- **Rejected:** Raising every limit together would allow huge replies and unbounded extra work on changed game files. Expanding batches is unnecessary for individual files.
- **Reversal cost:** high once a larger member exists
- **Important:** yes, visible behaviour and protocol
- **Chosen by:** agent, recommendations only
