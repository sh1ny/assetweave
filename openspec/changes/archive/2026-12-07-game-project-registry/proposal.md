# Proposal

## Why

M2 needs to keep the game folder, export root, and agent config targets after setup closes. This change supports the packaged onboarding and install-move repair walkthrough. The owner checks that walkthrough at milestone close, after the wizard can save the connection and offer repair.

## What Changes

- Save a game folder on a fixed local Windows volume, detected engine, and export root against an existing AssetWeave project in the library. Keep the link when the folder is missing and let the caller relink it explicitly. This change does not add unlink or transfer.
- Save the agent config targets that the wizard will pass to the existing stale-registration check and repair operations.
- Add the read-only `workspace_info` tool. It reports the project bound by `--project`, its game folder's connection status, and library and app metadata. It does not expose local filesystem paths or change how other tools use IDs.
- Move the app header status to `first-run-wizard`, where the app will also check saved registrations at startup and offer repair.

## Capabilities

### New Capabilities

- `game-project-registry`: Validate, save, read, and relink a project's game folder and export root, and keep its agent config targets for later use.

### Modified Capabilities

- `mcp-stdio`: Advertise and serve `workspace_info` using the optional launch binding.

## Impact

The core adds one SQLite migration and the registry methods the wizard and MCP need. The mutation engine adds an optional early return for an unchanged save. The registry reads agent-config scopes without changing the config writer's behavior. No Flutter code, agent config writes, startup repair, exports, or export ledger changes ship here.

## Branch gate

The [linked-worktree workaround](https://github.com/sh1ny/specwright/issues/258) applies to this repo-local change. The gate found `feat/game-project-registry` clean and already checked out. Its tip matched fetched `origin/main` at `a324f65`. Neither the active changes nor main's archive contained `game-project-registry`.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Keep desktop status with the wizard

- **Choice:** Deliver the core registry and read-only `workspace_info` here. Update ROADMAP Appendix A to assign the app header and startup check to `first-run-wizard`.
- **Rejected:** Change the app header now, before the wizard can create or repair a connection.
- **Reversal cost:** Low. The wizard can use the same registry methods when it adds the header status.
- **Important:** Yes. This changes which user-visible work ships in each M2 change.
- **Chosen by:** user, item 341.
