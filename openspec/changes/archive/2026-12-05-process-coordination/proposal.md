# Proposal

## Why

M2 needs the app and MCP processes to share a library without opening duplicate desktop windows or changing the schema underneath an older process. This change covers coordination for the packaged onboarding walkthrough; the owner checks the full walkthrough at milestone close, after the wizard, registry, and config writer land.

## What Changes

- Keep one desktop instance per library, including while its catalog is unavailable. A second launch requests focus without opening a second window. MCP does not take desktop ownership.
- Serialize migrations across processes. Refuse a schema-changing upgrade while any other app or MCP process has the catalog open, even if it is idle and predates the migration lock. Same-schema processes still share the catalog.
- Report missing catalogs in existing libraries, forbidden locations, unsupported platforms and schemas, and invalid coordination state as path-free library errors. Use the existing app alert and MCP error envelope without automatically reopening the library.
- MCP can initialize and list tools while an open is waiting for migration. Tool calls use that attempt's result.
- **BREAKING:** Opening a library on a non-Windows platform now fails closed until that platform has its own checks.

## Capabilities

### Modified Capabilities

- `library-storage`: Coordinate migration and enforce the supported platform at library open.
- `desktop-workbench`: Keep a single app per library, hand off focus, and report open failures through the existing alert.
- `mcp-stdio`: Serve initialization and discovery during migration waits, return the outcome of one open attempt to tools, and leave desktop ownership to the app.

## Impact

Core storage and the desktop startup isolate change. The MCP startup contract remains stdio-only. The change adds no database migration or MCP tools. The first-run wizard, config repair, deep links, capture, and export stay out of scope.

## Branch gate

The [linked-worktree check](https://github.com/sh1ny/specwright/issues/258) applied to this repo-local change. `feat/process-coordination` matched fetched `origin/main` at `ed99a4c`, had no tracked content changes, and had no existing or archived change of the same name.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Ship only M2 process coordination

- **Choice:** Implement desktop ownership, migration exclusion, and open failures without the first-run wizard or a new unavailable screen.
- **Rejected:** Change the onboarding flow or add later coordination for capture and export in this change.
- **Reversal cost:** Low. Later changes can use the same library location and coordination rules.
- **Important:** Yes. Defines which user-facing behavior ships in M2 change 2.
- **Chosen by:** user
