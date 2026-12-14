# Tasks

## Test map

The file paths in the table are relative to `packages/assetweave_core` for registry tests and `apps/assetweave_mcp` for stdio tests.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Inspect a game folder before linking it | Inspect Godot 4 and plain folders | `test/game_project_paths_test.dart` | Detect Godot 4 and name generic folders | green |
| Inspect a game folder before linking it | Refuse unsafe or missing game folders | `test/game_project_paths_test.dart` | Refuse invalid game paths without writing | green |
| Inspect a game folder before linking it | Do not guess the engine when the marker cannot be read | `test/game_project_paths_test.dart` | Refuse unsafe and oversized project markers; Refuse cloud markers without reading their content | green |
| Inspect a game folder before linking it | Use a folder name for a broken Godot name | `test/game_project_paths_test.dart` | Keep Godot detection when its name is invalid | green |
| Keep the game folder on a fixed local volume | Accept a fixed local game folder | `test/game_project_paths_test.dart` | Detect Godot 4 and name generic folders | green |
| Keep the game folder on a fixed local volume | Refuse unsafe path forms and volumes | `test/game_project_paths_test.dart` | Reject non-local paths before opening them | green |
| Resolve linked parents without accepting a linked leaf | Resolve a permitted linked parent | `test/game_project_paths_test.dart` | Resolve a linked parent but reject a linked leaf | green |
| Resolve linked parents without accepting a linked leaf | Refuse a linked leaf or library overlap | `test/game_project_paths_test.dart` | Resolve a linked parent but reject a linked leaf; Refuse overlap in either direction; Refuse a real cloud placeholder before reading it | green |
| Confine the export root to the game folder | Use a new or existing safe export folder | `test/game_project_paths_test.dart`, `test/game_project_registry_test.dart` | Preview an existing or future export root; Save a link with one audit and retry it without writing | green |
| Confine the export root to the game folder | Convert an absolute export selection to a relative root | `test/game_project_paths_test.dart` | Accept an absolute export pick through either spelling | green |
| Confine the export root to the game folder | Refuse unsafe export folders | `test/game_project_paths_test.dart` | Refuse unsafe export roots without creating folders | green |
| Confine the export root to the game folder | Preserve and revalidate an omitted export root on relink | `test/game_project_registry_test.dart` | Preserve a custom export root when relinking | green |
| Link an existing project to one game folder | Save and read an audited link | `test/game_project_registry_test.dart` | Save a link with one audit and retry it without writing | green |
| Link an existing project to one game folder | Refuse a stale update or duplicate canonical folder | `test/game_project_registry_test.dart` | Reject stale edits and identify a duplicate claimant | green |
| Link an existing project to one game folder | Do not replace an existing link with a create-only save | `test/game_project_registry_test.dart` | Do not replace a link with a create-only save | green |
| Link an existing project to one game folder | Refuse a missing project | `test/game_project_registry_test.dart` | Refuse a link for an unknown project | green |
| Link an existing project to one game folder | Keep a wrong claim until the first project relinks | `test/game_project_registry_test.dart` | Only a relink frees a folder claim | green |
| Report a disconnected saved path without changing it | Notice a move and relink explicitly | `test/game_project_registry_test.dart` | Notice a rename and audit an explicit relink | green |
| Report a disconnected saved path without changing it | Restore a saved folder or reject an unsafe replacement | `test/game_project_registry_test.dart` | Restoring the saved folder reconnects without a write | green |
| Report a disconnected saved path without changing it | Notice redirection of a saved canonical path | `test/game_project_registry_test.dart` | A replacement parent cannot redirect the saved folder | green |
| Keep successful agent config targets for repair | Read saved targets after relinking | `test/game_project_agent_targets_test.dart` | Persist successful targets and retarget project scope on relink | green |
| Keep successful agent config targets for repair | Ignore failed targets and reject invalid batches | `test/game_project_agent_targets_test.dart` | Skip failures and reject invalid successful batches atomically | green |
| Keep successful agent config targets for repair | Reject a target batch after relinking | `test/game_project_agent_targets_test.dart` | Reject a batch written at an older game link revision | green |
| Keep successful agent config targets for repair | Repair only a saved, matching registration after an install move | `test/game_project_agent_targets_test.dart` | Only a matching saved target is repaired | green |
| Keep successful agent config targets for repair | Continue reading saved targets across pages | `test/game_project_agent_targets_test.dart` | Page all targets in link and client order | green |
| Report the launched workspace without changing it | Report a bound, connected game project | `test/stdio_test.dart` | workspace_info reports the bound game without local paths | green |
| Report the launched workspace without changing it | Retain a disconnected game project in the response | `test/stdio_test.dart` | workspace_info observes a move without writing | green |
| Report the launched workspace without changing it | Distinguish an omitted binding from a known unlinked project | `test/stdio_test.dart` | workspace_info distinguishes absent and unlinked bindings | green |
| Report the launched workspace without changing it | Report an unknown valid binding without hiding discovery | `test/stdio_test.dart` | workspace_info rejects unknown bindings without hiding other tools | green |
| Report the launched workspace without changing it | Reject workspace arguments and preserve library-open errors | `test/stdio_test.dart` | workspace_info rejects arguments and keeps library-open errors | green |
| Report the launched workspace without changing it | Discover the read-only workspace tool | `test/stdio_test.dart` | advertises catalog and capture tools with strict schemas | green |

## 1. Schema and ownership

- [x] 1.1 Verify A1 before writing the registry. Run the existing Windows path tests and a temporary real-directory probe for the resolver, including a parent junction and the short spelling if the test volume assigns one.
- [x] 1.2 Record C9 in ADR-030 in `DESIGN.md`, and update sections 3, 4 and 10 for registry ownership and the new tables. Verify that only the registry owns game links and agent targets, and that M4 overlap remains in ROADMAP.
- [x] 1.3 Add and run failing tests in `game_project_schema_test.dart` for a v3 upgrade, a v4 catalog missing registry tables, and attempts to change registry identities. Keep the fixtures independent of prose.
- [x] 1.4 Add the numbered v4 migration and catalog-shape check without rewriting v1–v3. Update current-version assertions. Run `game_project_schema_test.dart`, `capture_schema_test.dart`, `library_test.dart`, and `coordination_test.dart`.

## 2. Game folder, export root, and saved link

- [x] 2.1 Write and run the failing path and link tests in `game_project_paths_test.dart` and `game_project_registry_test.dart`. Use temporary folders, a real junction, a real Cloud Files placeholder, and an injected clock for catalog writes.
- [x] 2.2 Implement folder and export previews, audited saves, fixed local path validation, and no-follow status reads. Keep C5 beside the registry class. Cover C1, C2, C6, C8, C10, C11 and C12 at their spec destinations. Run the two test files and `mutation_test.dart` after implementing the optional unchanged result. Mark the matching rows green.

## 3. Saved agent config targets

- [x] 3.1 Write and run failing registry tests for the repair target scenarios. Exercise the existing config writer against temporary project and user files.
- [x] 3.2 Implement the audited batch and target paging. Verify C3 and C7 with the registry tests. Run `agent_config_test.dart` to verify the writer still inspects and repairs only the requested targets. Mark the corresponding rows green.

## 4. Workspace information

- [x] 4.1 Add the failing stdio checks for the launch binding, tool contract and path-free results. Run the named workspace tests and discovery test in `stdio_test.dart`.
- [x] 4.2 Add the workspace read through the core operation catalogue and pass the launch binding through the MCP adapter. Preserve C4 and the existing capture tool flags and descriptions. Update DESIGN section 18.2. Run the workspace, explicit-ID and discovery tests, plus targeted Dart analysis and formatting checks. Mark the corresponding rows green.

## Workflow follow-up

- Run Claude pre-ship review. Open the PR as KintsugiBot and request both reviews as sh1ny. Watch Windows CI and both reviews before archiving on the PR branch. Check the migration number against main and leave merging to the owner.
