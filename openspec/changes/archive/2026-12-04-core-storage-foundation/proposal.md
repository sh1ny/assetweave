# Proposal

## Why

M1 needs a library that the desktop app and MCP process can both open without an HTTP service. This change covers the core exit criteria for opening a library, committing an audited project change, and paging through projects while writes occur. The Windows user check stays at milestone close because it needs both executables and the release zip.

This change checks paging over immutable keys through project history, which sorts by revision. The candidate and artwork lists ordered by `placed_at` and `captured_at` land with the catalog in M3.

## What Changes

- Resolve the library path and open `catalog.sqlite` in WAL mode. Bootstrap version 1 for a new library and refuse to replace a missing catalog in a non-empty folder.
- Add atomic mutations, revision checks, immutable audit and project history, and a typed error envelope.
- Add project create, update, get, list, and history. Cursors continue after intervening writes and work across connections and restarts.

MCP transport and tools, the desktop shell and change watcher, and the release zip belong to M1 changes 3–5. Location policy and the migration file lock belong to M2. Content storage, other catalog records, and hiding and archiving operations are out of scope. This change exposes no purge operation.

## Capabilities

### New Capabilities

- `library-storage`: library resolution, safe catalog open, schema bootstrap, and atomic audited writes.
- `project-catalog`: typed project reads and writes, history, and keyset pagination.

### Modified Capabilities

None.

## Impact

Adds code and tests under `packages/assetweave_core` and updates the workspace lockfile. Both adapters can use the typed core API in later changes. The TypeScript prototype and existing libraries are unchanged.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Limit this change to M1 change 2

- **Choice:** Deliver the storage and project contract approved in ROADMAP M1. Leave adapter work, location policy, and other domain features to their assigned changes.
- **Rejected:** Ship the whole walking skeleton in one change. That would couple storage tests to the app and MCP adapter.
- **Reversal cost:** medium
- **Important:** yes, because the boundaries bind later changes.
- **Chosen by:** user

## Branch gate

Checked manually under [Specwright #258](https://github.com/sh1ny/specwright/issues/258). The repo-local planning root and code checkout are the same linked worktree. `feat/core-storage-foundation` was clean and matched the live `origin/main` tip at `9a91452`. No active or archived change used the name. The pinned Specwright 0.44.0 binary reported interface 3 before scaffolding.
