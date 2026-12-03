# Proposal

## Why

M1 needs a Windows build of both AssetWeave entry points before they can share a library and be tested together. This change starts that work; the cross-process and clean-machine release criteria are checked once the remaining M1 changes land.

## What Changes

- Create one Dart pub workspace for the shared core, Flutter app, and console app. This implements the package boundaries of RT-1 and the no-HTTP design of RT-2.
- Add a minimal desktop entry point using `material_ui` and a console entry point with a help command. Neither opens a library or listens on a port.
- Add a build script for the two Windows targets, a clean-machine script that runs them, and a Windows Actions job for formatting, analysis, tests, and builds.
- Install Specwright 0.44.0, pin OpenSpec 1.16.0 with mise, and use the repository's existing roadmap and design as planning inputs.

SQLite, MCP transport and tools, the workbench, and release zip assembly belong to later M1 changes.

## Capabilities

### New Capabilities

- `runtime-workspace`: one dependency resolution, independently runnable Windows targets, and a Windows build check for proposed changes.

### Modified Capabilities

None.

## Impact

Adds the pub workspace, Windows runner, build scripts, GitHub Actions workflow, and Specwright configuration. The TypeScript prototype and existing libraries are unchanged.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Limit this change to M1 change 1

- **Choice:** Build the workspace, native entry points, scripts, and CI described in M1 change 1. Leave storage, MCP service, app shell, and ZIP distribution to changes 2–5.
- **Rejected:** Deliver all of M1 together; it would hide which layer caused a build or test failure.
- **Reversal cost:** medium
- **Important:** yes, because the boundaries bind the rest of M1.
- **Chosen by:** user

## Branch gate

Checked manually under the approved linked-worktree workaround ([Specwright #258](https://github.com/sh1ny/specwright/issues/258)). Before installation, `feat/workspace-skeleton` was clean and matched the live `origin/main` tip at `3d9180f`. The gate could not adopt an already checked-out feature branch. Its `change-branch` command was also unavailable in the published 0.44.0 binary. Only this change's setup files were present when OpenSpec created the change.
