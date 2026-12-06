# Proposal

## Why

M2 needs to register the bundled MCP executable without overwriting existing agent settings. This change covers the automated exit criterion for byte-preserving, idempotent config writes; the owner checks agent discovery and repair after moving the release at milestone close, when the registry and wizard are available.

## What changes

- Configure Claude Code, OMP, Codex, and Antigravity on Windows. Add the `assetweave` entry or update just its launch fields. Preserve existing settings and file permissions. Each client returns its own result.
- Keep project config out of Git by default. Allow the caller to keep it eligible for commit or register it in the client's user config instead. User scope keeps one `assetweave` entry per client and does not change it to point at another project.
- Add or remove the marked AssetWeave section in `AGENTS.md` or `CLAUDE.md` without editing text outside it.
- Check known registrations for a stale executable path without writing. Repair selected stale registrations only when requested.

## Capabilities

### New capabilities

- `agent-configuration`: Register the installed MCP executable, manage the optional project notes, and detect and repair stale registrations.

## Impact

Adds a file-writing interface to the Dart core. No database migration, new MCP tool, CLI command, desktop startup hook, banner, or wizard UI. The registry and wizard supply the saved targets and startup wiring later. The existing MCP executable still accepts `--library` and `--project`; `workspace_info` remains in `game-project-registry`.

## Branch gate

The [manual linked-worktree check](https://github.com/sh1ny/specwright/issues/258) applied. The repo-local branch `feat/mcp-config-writer` was clean, matched fetched `origin/main` at `282a1a2`, and had no existing or archived change of the same name.
The branch was later rebased onto merged capture-core at `178e066`.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Ship the core before onboarding wiring

- **Choice:** Expose registration, read-only stale detection, and explicit repair in the core. The registry and wizard supply saved targets and startup wiring later.
- **Rejected:** Add a second store, CLI command, startup hook, or UI before the registry and wizard exist.
- **Reversal cost:** Low. The future caller supplies the known targets without changing the files this change writes.
- **Important:** Yes. Defines what M2 change 3 ships and which change owns startup behavior.
- **Chosen by:** user

### S2: Keep one stable server name in either scope

- **Choice:** Use `assetweave` in both scopes. In user scope, refuse to change an entry bound to another project or library and return a path-free reason.
- **Rejected:** Use a project ID in the user-level server name; doing so changes tool names across projects.
- **Reversal cost:** Medium. Changing the name would affect discovery and existing registrations.
- **Important:** Yes. Sets the name and collision behavior users see.
- **Chosen by:** user

### S3: Use the documented Antigravity workspace file

- **Choice:** Write `.agents/mcp_config.json` for project scope. [Google documents it](https://antigravity.google/docs/mcp/?tab=cli#global-and-workspace-server-configs) along with the user config file.
- **Rejected:** Use `agy mcp add` for project scope. That command writes user config, and a documented project file is available.
- **Reversal cost:** Low. The config path is specific to Antigravity.
- **Important:** Yes. Selects the documented config users see.
- **Chosen by:** user
