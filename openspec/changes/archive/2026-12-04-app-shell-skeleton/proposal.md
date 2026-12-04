# Proposal

## Why

M1 needs a Windows workbench that reads and creates projects in the same library as MCP. This change advances the M1 exit criterion that a project created through MCP appears in the desktop app without a restart; the unzip portion is checked after `release-zip` at milestone close.

## What Changes

- Replace the placeholder window with the approved three-pane shell, project list, creation form, and live catalog updates.
- Adopt the approved dark and light tokens. Keep the theme control in the toolbar and save an explicit stage backdrop separately from the theme.
- **BREAKING (pre-release):** projects sort by `(lower(name), name, id)` in both adapters. Project cursors issued for the old order are rejected; new cursors still survive writes and reopen. History order and cursors do not change.
- Leave routing, onboarding, capture, review, export, and packaging for their scheduled changes. Show only the future areas marked in the approved mockup.

## Capabilities

### New Capabilities
- `desktop-workbench`: Windows shell layout, preferences, project interactions, and refresh after external writes.

### Modified Capabilities
- `project-catalog`: project order and the matching cursor boundary.
- `mcp-stdio`: `catalog_projects` uses the same order and cursor rules as the app.
- `library-storage`: refuse engines that cannot provide the approved ASCII-only lowercase order.

## Impact

Flutter app (including the `window_manager` 0.7.2 pin), core watch connection and creation audit lookup, catalog and cursor queries, MCP catalog tool, and Windows tests. Item 314's approved visual reference remains in commit `b5e2b63`. Specwright branch gate checked by hand under [#258](https://github.com/sh1ny/specwright/issues/258): the linked worktree was already on the requested feature branch. Its only commit above `origin/main` (`1bcd51d`) was the approved design. There were no local content changes or archived changes with this name. Code and planning share the same checkout.

## Decision Making

DECISION_MAKING: important

Source: setting

| ID | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|
| S1 | Build the approved M1 mockup and its real project workflows. | Bring later screens or release packaging into M1 change 4. | Later features keep their own changes. | Yes: user-facing scope. | user |
| S2 | Use `(lower(name), name, id)` in both adapters now. | Keep binary name order or sort only in Flutter. | Order changes require a new cursor identity. | Yes: public order and cursor contract. | user |
| S3 | Use the approved tokens, a theme-matched default checker, and the toolbar theme picker; omit an agent attribution label. | Copy prototype tokens, bind explicit backdrops to theme, defer the theme picker, or label rows by actor. | Preferences and UI copy would change. | Yes: user-facing behavior. | user |
