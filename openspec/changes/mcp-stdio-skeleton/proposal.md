# Proposal

## Why

M1 needs a coding agent to create and read projects in the same SQLite library the app uses. This change covers the MCP and shared-database exit criteria; the owner checks the unzipped app and client together at milestone close, after the app shell and release zip exist.

## What Changes

- Serve MCP as `assetweave` over stdio. Keep diagnostics on stderr and stdout reserved for JSON-RPC while serving.
- Register `catalog_projects`, `catalog_project`, and `catalog_create_project` with strict argument schemas, structured results, and the untrusted-evidence warning.
- Accept `--library` and `--project`. Use the core's library lookup, including `ASSETWEAVE_DATA_DIR`, and refuse relative library paths or a missing parent directory.
- Add `--self-test` to check the SQLite bundle and a project round trip in a temporary library.
- Leave the app shell, release zip, first-run setup, `workspace_info`, resources, and other tools to their roadmap changes. This change does not add `--version`.

## Capabilities

### New Capabilities

- `mcp-stdio`: Agent launch, tool discovery, catalog calls, and a standalone console self-test.

### Modified Capabilities

None. The adapter uses the existing `project-catalog` and `library-storage` contracts.

## Impact

`apps/assetweave_mcp` uses `dart_mcp` 0.5.2 exactly. The core supplies the operation definitions and continues to own validation, writes, results, and errors. The SQLite schema does not change.

The linked worktree branch gate was checked by hand under [Specwright #258](https://github.com/sh1ny/specwright/issues/258). The clean, already-named `feat/mcp-stdio-skeleton` branch had no change commits and matched fetched `origin/main` at `0b65ff2`. Code and planning both resolve to this checkout, and no archived change has this name.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Limit this change to M1 change 3

- **Choice:** Add the stdio process, registration helper, three project tools, library and project arguments, and console self-test.
- **Rejected:** Deliver the app shell or release zip here. Those have their own acceptance checks. Capture, workspace binding inspection, and the rest of the MCP tools arrive with their milestones.
- **Reversal cost:** medium
- **Important:** yes, because the scope fixes which behavior enters M1 change 3.
- **Chosen by:** user
