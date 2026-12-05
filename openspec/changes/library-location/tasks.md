# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Check the Windows library location before opening | Open a canonical fixed-drive location | `packages/assetweave_core/test/library_test.dart` | opens a canonical fixed-drive location | green |
| Check the Windows library location before opening | Refuse unsafe volume paths | `packages/assetweave_core/test/library_location_test.dart` | refuses unsafe volume paths | green |
| Check the Windows library location before opening | Refuse an unavailable parent or non-directory target | `packages/assetweave_core/test/library_location_test.dart`, `packages/assetweave_core/test/library_test.dart` | refuses an unreadable parent; refuses a library whose parent is missing; refuses files as a parent or target | green |
| Check the Windows library location before opening | Protect both executables' install directory | `packages/assetweave_core/test/library_location_test.dart` | protects the extracted root from both executables | green |
| Check the Windows library location before opening | Check the effective directory behind an alias | `packages/assetweave_core/test/library_location_test.dart` | refuses a junction into a synced directory | green |
| Check the Windows library location before opening | Normalize dot segments before checking a forbidden directory | `packages/assetweave_core/test/library_location_test.dart` | refuses a forbidden directory after normalizing dot segments | green |
| Check the Windows library location before opening | Refuse a location with no canonical drive-letter path | `packages/assetweave_core/test/library_location_test.dart` | refuses a location without a canonical drive letter | green |
| Check Windows sync roots | Refuse all known sync roots | `packages/assetweave_core/test/library_location_test.dart` | refuses known sync roots even after a partial read | green |
| Check Windows sync roots | Report an incomplete check without blocking a permitted folder | `packages/assetweave_core/test/library_location_test.dart` | warns when discovery is incomplete | green |
| Check Windows sync roots | Check roots without resolving remote ones | `packages/assetweave_core/test/library_location_test.dart` | does not resolve remote roots and warns for unreadable local roots | green |
| Check Windows sync roots | Report no warning after an empty successful enumeration | `packages/assetweave_core/test/library_location_test.dart` | allows a valid folder after empty registry discovery | green |
| Receive the core library location result | Refuse a forbidden path on desktop startup | `apps/assetweave_app/test/core_host_test.dart` | reports a forbidden location as unavailable | green |
| Receive the core library location result | Use the canonical path for desktop startup | `apps/assetweave_app/test/core_host_test.dart` | opens the desktop catalog at the canonical location | green |
| Handle the core library location result on startup | Discover tools after a Windows location refusal | `apps/assetweave_mcp/test/stdio_test.dart` | serves discovery but refuses a OneDrive library without writing | green |
| Handle the core library location result on startup | Keep a permitted library usable despite incomplete sync discovery | `apps/assetweave_mcp/test/stdio_test.dart` | reports a location warning on stderr and still serves the catalog | green |

## 1. Guard the Windows library open

- [x] 1.1 Add core policy and storage tests for canonical paths, unsupported volumes and namespaces, missing and unreadable parents, install protection, aliases, and sync discovery. Run the new tests and record the expected red result before implementation.
- [x] 1.2 Implement `LibrarySecurity` and use its canonical path before any library write. Test the Win32 adapter with a real temporary junction and the policy with injected observations. Run the location, library, mutation, and pagination caller tests, then analyze the changed core files. Check the C1 and C3 delta requirements and the C2 and C6 text in ADR-010. Update DESIGN's open and test descriptions to match the verified behavior.

## 2. Report the result from desktop and MCP startup

- [x] 2.1 Add desktop core-host tests for canonical paths and refusal, plus MCP tests for stderr warning and child-process synced-folder refusal. Record the expected red result before changing either adapter.
- [x] 2.2 Pass the canonical path through the existing desktop handshake. Keep the existing unavailable state (C5). Report MCP warnings only on stderr (C4). Run the core-host, session, workbench, settings, desktop smoke, console, and stdio tests; run targeted analysis and strict OpenSpec validation.

## Workflow follow-up

- Run Claude pre-ship review. Ship and watch the PR as KintsugiBot and request Codex and KintsugiReview as sh1ny. Once code CI and reviews pass, archive on the same PR branch. Do not merge.
