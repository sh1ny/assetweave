# Proposal

## Why

SQLite's WAL is not safe on network shares or in folders managed by a sync provider. This first M2 change delivers the location checks in the milestone's automated exit criteria. The packaged onboarding walkthrough stays at milestone close: it needs the wizard, game project registry, and config writer.

## What Changes

- **BREAKING:** On Windows, AssetWeave refuses a library at a drive root, on a UNC path or non-fixed volume, in a known sync folder or the install directory, or under a parent that does not exist. The selected path must still be absolute.
- The app and MCP use the same read-only check before opening or creating a catalog. Both report a path-free reason for a refusal. If AssetWeave cannot check all sync roots, it still refuses known roots. MCP reports incomplete discovery on stderr; desktop warning display belongs to `first-run-wizard`.
- No database migration or permissions inspection. The wizard, single-instance lock, migration coordination, and content-store reparse and hard-link checks stay in their own changes.

## Capabilities

### Modified Capabilities

- `library-storage`: Require the location check at open and define its result.
- `desktop-workbench`: Deliver the result through the existing background host and library error handling.
- `mcp-stdio`: Diagnose an incomplete sync check on stderr without changing the tool protocol.

## Impact

The Windows checks use the `win32` and `ffi` versions pinned in DESIGN. Core storage, the desktop's isolate handshake, and MCP startup change. The schema, settings and pointer formats, library resolution order, and MCP schemas stay the same.

Specwright #258 manual branch check: the repo-local planning root and clean `feat/library-location` checkout were verified against fetched `origin/main` at `fc8791b`. The change did not already exist or appear in the archive.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Ship only the M2 location rules

- **Choice:** Validate library locations in core and report the result to the existing adapters. Keep wizard screens, process coordination, and content checks out of this change.
- **Rejected:** Ship setup or lock behavior with validation. Those changes have their own roadmap rows and do not need to land to enforce the location rules.
- **Reversal cost:** Low. The future wizard can call the same check, and process coordination can use the accepted location.
- **Important:** Yes. Defines user-visible refusal behavior and what ships in this change.
- **Chosen by:** user
