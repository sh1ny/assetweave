# Proposal

## Why

M1 needs a Windows x64 download that runs without either SDK or a separate runtime installer. CI will unpack the ZIP and run the desktop smoke test and MCP self-test. At milestone close, the owner can use the Windows Sandbox checklist to open the desktop app without an SDK and confirm that a project created through Claude Code appears without a restart.

## What Changes

- Extend the Windows build command to produce `AssetWeave-<version>-windows-x64.zip` with the desktop app, app-local Visual C++ DLLs, the MCP bundle, and first-run instructions (DIST-1, DIST-2, DIST-5).
- Extract the finished ZIP in Windows CI. Run the new isolated desktop `--smoke` mode and the existing MCP `--self-test` from outside the bundle. Upload the ZIP only after both pass.
- Explain what to do if Windows warns about an unsigned build. Document the per-release Windows Sandbox check and the M1 clean-machine walkthrough.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `runtime-workspace`: assemble and check the portable Windows release alongside the existing native builds.

## Impact

Changes the release tooling, Windows workflow, and contributor instructions. The catalog schema, MCP tool contracts, existing libraries, and M2 onboarding are outside this change. CI artifacts are not GitHub releases.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Ship and verify the M1 ZIP

- **Choice:** Package the two existing Windows executables without an installer. Run the extracted desktop smoke test and MCP self-test in CI and document the per-release Sandbox check.
- **Rejected:** Install a runtime on the target machine or publish to GitHub Releases. Neither is needed for the portable M1 build; release publication is DIST-4 backlog.
- **Reversal cost:** medium
- **Important:** yes, because the archive is what users download and run.
- **Chosen by:** user

## Branch gate

Checked manually under [Specwright #258](https://github.com/sh1ny/specwright/issues/258). The repo-local planning root and code checkout are the same linked worktree. The pinned Specwright 0.44.0 binary reported interface 3. The clean `feat/release-zip` branch matched freshly fetched `origin/main` at `481d310`, and no active or archived change used this name before scaffolding.
