# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Lay out the Windows workbench | Resize across the approved breakpoints | `apps/assetweave_app/test/workbench_test.dart` | sizes panes at 1279, 1280, 1679 and 1680 | green |
| Lay out the Windows workbench | Close the compact inspector with Escape | `apps/assetweave_app/test/workbench_test.dart` | closes compact inspector and restores focus | green |
| Lay out the Windows workbench | Open a project with markup in its notes | `apps/assetweave_app/test/workbench_test.dart` | opens project details as plain text and sets the title | green |
| Apply theme and stage choices independently | Switch theme with no explicit backdrop | `apps/assetweave_app/test/workbench_test.dart` | follows theme until a stage backdrop is picked | green |
| Apply theme and stage choices independently | Keep an explicit backdrop through theme changes and restart | `apps/assetweave_app/test/preferences_test.dart` | reopens a library with independent preferences and no catalog write | green |
| Apply theme and stage choices independently | Choose a preference before the library opens | `apps/assetweave_app/test/workbench_test.dart` | keeps a toolbar choice made before settings load | green |
| Browse the project catalog in place | Follow keyboard focus and select a project | `apps/assetweave_app/test/workbench_test.dart` | navigates the catalog by keyboard | green |
| Browse the project catalog in place | Refuse to present an unreadable library as empty | `apps/assetweave_app/test/workbench_test.dart` | shows the load alert rather than an empty catalog | green |
| Browse the project catalog in place | Reload from the start when Load more rejects a cursor | `apps/assetweave_app/test/session_test.dart` | drops a rejected continuation and reloads the first page | green |
| Create a project in the content pane | Create and select a valid project | `apps/assetweave_app/test/workbench_test.dart` | creates from the keyboard and announces the selected project | green |
| Create a project in the content pane | Keep a draft through validation and contention | `apps/assetweave_app/test/workbench_test.dart` | validates UTF-16 limits and retains the draft on a busy save | green |
| Create a project in the content pane | Preserve the draft when the host exits during a save | `apps/assetweave_app/test/workbench_test.dart` | warns when a save outcome is unknown without retrying | green |
| Refresh projects after an external write | Refresh a loaded list after an agent creates a project | `apps/assetweave_app/test/workbench_test.dart` | inserts an external project above the viewport without stealing selection | green |
| Refresh projects after an external write | Receive the first project in an empty library | `apps/assetweave_app/test/workbench_test.dart` | responds to the first arrival without opening it | green |
| Refresh projects after an external write | Skip the arrival announcement for a local create | `apps/assetweave_app/test/session_test.dart` | does not announce a local save as an external arrival | green |
| Refresh projects after an external write | Detect a commit between refreshed pages | `apps/assetweave_app/test/session_test.dart` | announces a between-page commit once on refresh | green |
| Refresh projects after an external write | Recover after a refresh fails | `apps/assetweave_app/test/session_test.dart` | retries a failed refresh without requiring another write | green |
| Page through projects and project history | Read a bounded page | `packages/assetweave_core/test/pagination_test.dart` | pages across case variants and exact duplicates | green |
| Page through projects and project history | Do not fold non-ASCII letters | `packages/assetweave_core/test/pagination_test.dart` | matches SQLite's ASCII fold and UTF-8 tie-breaks | green |
| Page through projects and project history | Read immutable history during writes | `packages/assetweave_core/test/pagination_test.dart` | continues history after another connection appends a revision | green |
| Page through projects and project history | Reject an invalid page limit | `packages/assetweave_core/test/pagination_test.dart` | rejects limits outside the integer range | green |
| Page through projects and project history | Reject a malformed or mismatched cursor | `packages/assetweave_core/test/pagination_test.dart` | rejects malformed, oversized and mismatched cursors | green |
| Continue paging across writes | Resume after restarting and inserting a row | `packages/assetweave_core/test/pagination_test.dart` | uses the old cursor after reopening and another writer inserts | green |
| Continue paging across writes | Rename across the cursor position | `packages/assetweave_core/test/pagination_test.dart` | skips or repeats renamed projects only when they cross the cursor | green |
| Return project data and errors in MCP results | Read projects across the process boundary | `apps/assetweave_mcp/test/stdio_test.dart` | reads and writes the shared catalog across the process boundary | green |
| Return project data and errors in MCP results | Continue a page after another process writes | `apps/assetweave_mcp/test/stdio_test.dart` | pages across an intervening app write and reports core errors | green |
| Return project data and errors in MCP results | Return a missing project or bad cursor as a tool error | `apps/assetweave_mcp/test/stdio_test.dart` | pages across an intervening app write and reports core errors | green |
| Open a compatible catalog | Bootstrap and reopen | `packages/assetweave_core/test/library_test.dart` | bootstraps and reopens a WAL catalog | green |
| Open a compatible catalog | Refuse an engine that folds non-ASCII letters | `packages/assetweave_core/test/library_test.dart` | refuses non-ASCII SQLite folding before creating or migrating a catalog | green |
| Open a compatible catalog | Recover an interrupted first open | `packages/assetweave_core/test/library_test.dart` | migrates an empty version-zero catalog | green |
| Open a compatible catalog | Empty catalog beside existing content | `packages/assetweave_core/test/library_test.dart` | refuses an empty catalog beside existing content (`artwork`, `staging`) | green |
| Open a compatible catalog | Catalog missing beside existing files | `packages/assetweave_core/test/library_test.dart` | refuses occupied directories without creating a catalog (`artwork`, `staging`, `unrelated.txt`) | green |
| Open a compatible catalog | Existing catalog cannot be used | `packages/assetweave_core/test/library_test.dart` | rejects unsupported catalogs without writing to them (`newer`, `unversioned`, `foreign-v1`, `corrupt`) | green |

## 1. SQLite order and cursor

- [x] 1.1 Add failing cases for mixed-case paging, Unicode ties, reopen and writes, prior-order cursors, and unsupported SQLite folding. Extend the MCP process test so binary order would fail. Run the core pagination and library test files and the MCP stdio test file before the change.
- [x] 1.2 Implement core order, index, comparator, cursor identity and engine checks. Record C5 and C6 in the catalog delta. Update the architecture's project-specific ordering and `ROADMAP.md` CAT-1. Confirm the test files in 1.1 and the MCP console test pass.

## 2. Live catalog and persistence

- [x] 2.1 Write failing watcher and session tests for no-op polls, committed writes, exact arrivals, rejected continuations, failed refreshes and retained selection. Wait on a real MCP child reply before a manual watcher tick.
- [x] 2.2 Implement the core watcher, host-only creation audit lookup (C8) and typed host, serialized list/refresh operations, and independent library preferences (C2). Cover same-file restart, preserving unknown keys, and no catalog write in `preferences_test.dart`. Verify those tests and the MCP cross-process test.

## 3. Windows workbench

- [x] 3.1 Write failing widget cases for layout, keyboard focus, literal project text, theme and backdrop, create validation and failures, and live arrival states.
- [x] 3.2 Implement the approved shell (C1), project list, creation form (C3, C7), and refresh presentation (C4). Wire the native window and scheduled polling. Update DESIGN §21.3, ROADMAP UI-130 and the approved design note to match the shipped behavior. Verify `workbench_test.dart`, formatting, dependency lock, and scoped analysis.
- [x] 3.3 Use the existing Windows x64 PR job for the release build and compiled MCP checks. Local widget tests cover dark and light, and the MCP child test covers a shared catalog. A local release build and native screenshots were deferred because another worktree occupied the Windows build slot.

## Workflow follow-up

- Run Claude pre-ship review. Open and watch the PR as KintsugiBot, with both reviewer requests from sh1ny. Confirm Windows x64 passes on the reviewed code head, then archive on the PR branch. The owner merges.
