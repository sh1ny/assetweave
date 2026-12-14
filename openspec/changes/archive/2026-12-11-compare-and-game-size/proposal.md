# Compare candidates and preview their game size

## Why

M4's final change lets the developer compare artwork for one slot and see how it will look at its intended game size before selecting it. The owner checks the complete Darksail workflow with Godot open at milestone close; this change supplies Windows app screenshots in both themes for that check.

## What changes

- Mark up to four candidates in a slot. Compare two to four at one scale, with linked pan and decision controls for the active candidate.
- Preview a candidate or the compare group on a game-size grid. Save the game's tile size, the slot's footprint, and an optional reference slot. Draw the reference slot's current selection or its empty footprint.
- Add the approved reference picker to the existing Game size popover. It lists slots across all assets of the game folder's one owning library project, in tree order.

## Capabilities

### New capabilities

None.

### Modified capabilities

- `desktop-workbench`: Compare marks, compare layout and controls, game-size stage, and reference picker.
- `game-project-registry`: Save tile size and a reference slot ID on the existing game link.
- `asset-slot-catalog`: Save the game-size footprint of a slot.

## Impact

The Windows workbench and its typed core host gain game-size reads and writes. The SQLite catalog gains migration `0007`. The change adds no MCP tools and does not change game link ownership, review authority, export rules, or the game folder when saving a preview setting.

## Decision making

DECISION_MAKING: important

Source: setting

### S1. Compare and game size

- Choice: Build UI-77 and UI-78 with the owner-approved controls, shared scale, persisted tile size and footprint, and reference picker.
- Rejected: Individual Fit scales or transient sizing preferences.
- Reversal cost: Medium. Users would lose a meaningful size comparison or have to re-enter settings.
- Important: yes, changes visible behavior and saved settings.
- Chosen by: user.

### S2. One library project per game folder

- Choice: Keep ADR-030. List every asset's slots in the owning project. Keep the tile size and pin across relinks by stable game-link ID, and explain an unavailable saved pin in the popover.
- Rejected: Allow multiple library projects to claim the same canonical game folder.
- Reversal cost: High. Shared claims affect export ownership and agent configuration.
- Important: yes, binds the registry contract.
- Chosen by: user.

The manual gate for the linked worktree follows sh1ny/specwright#258. The assigned `feat/compare-and-game-size` branch started at `origin/main` (`11ab4201`) plus the approved design amendment `c1009da`. No archived change had this name. The Flutter registrants changed only in line endings during setup. The owner decisions after that amendment are recorded in the reference-slot and compare sections of the design note.
