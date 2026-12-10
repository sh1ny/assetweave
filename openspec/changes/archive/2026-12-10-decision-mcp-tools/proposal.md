# Proposal

## Why

M4 lets the desktop review, select, and export artwork, but an agent cannot relay those same decisions over stdio. The seven remaining v1 tools let the owner ask an agent to make a specific decision and see what happened to the Godot files.

## What changes

- Add `decisions_slot`, `decisions_review`, `decisions_select`, `decisions_set_stage`, `export_status`, `export_set_target`, and `export_retry`. Use the existing core inputs, results, errors, and authority rules.
- Return post-commit export outcomes as data. A blocked export does not roll back a decision, and an agent cannot open a preview or show an overwrite prompt.
- Exercise the tools through stdio against a shared temporary library. Check that the desktop and MCP processes see the same catalog decisions, errors, and export bytes.

## Capabilities

### New capabilities

None.

### Modified capabilities

- `mcp-stdio`: add seven tools for recording human decisions and operating on slot exports.

## Impact

- Roadmap M4, `decision-mcp-tools`, MCP-T. Discovery grows from 27 to 34 tools.
- The core operation catalogue supplies schema and descriptions. The existing MCP adapter forwards requests and envelopes; no desktop changes, migration, or file publication changes are needed.
- Correct ROADMAP MCP-5 to list the export tools among the suffix exceptions already specified in DESIGN §18.2.
- Decision history tools, clips, the app-only overwrite preview, and the clear-policy setting are out of scope.

## Branch gate

Applied the linked-worktree workaround from [Specwright #258](https://github.com/sh1ny/specwright/issues/258). The repo-local planning root and clean `feat/decision-mcp-tools` branch were checked against the freshly fetched `origin/main` at `5afc7d92`. No active or archived change had this name.
