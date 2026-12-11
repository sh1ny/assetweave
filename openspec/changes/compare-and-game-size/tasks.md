# Compare and game-size tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Keep the game-size settings on the game link | Preserve settings by game link across relink and reopen | `packages/assetweave_core/test/game_size_catalog_test.dart` | saves sizing by stable link and keeps other links independent | green |
| Keep the game-size settings on the game link | Guard the first save and skip an identical repeat | `packages/assetweave_core/test/game_size_catalog_test.dart` | rejects concurrent first settings saves and skips an identical repeat | green |
| Keep the game-size settings on the game link | Reject invalid or stale settings | `packages/assetweave_core/test/game_size_catalog_test.dart` | rejects invalid and cross-project settings without writing | green |
| Keep the game-size settings on the game link | Keep a pin whose slot cannot be resolved | `packages/assetweave_core/test/game_size_catalog_test.dart` | keeps an absent reference until an explicit save | green |
| Keep a game-size footprint for each slot | Edit and reopen one slot's footprint | `packages/assetweave_core/test/game_size_catalog_test.dart` | saves footprint without revising the catalog slot or export | green |
| Keep a game-size footprint for each slot | Do not write identical settings or let a first save overwrite another | `packages/assetweave_core/test/game_size_catalog_test.dart` | rejects concurrent first footprint saves and skips an identical repeat | green |
| Keep a game-size footprint for each slot | Reject invalid or stale footprint edits | `packages/assetweave_core/test/game_size_catalog_test.dart` | rejects invalid and stale footprint requests atomically | green |
| Mark candidates for comparison in one slot | Compare from the grid or review | `apps/assetweave_app/test/media_workbench_test.dart` | enters Compare from grid and review without decisions | green |
| Mark candidates for comparison in one slot | Refuse a fifth mark | `apps/assetweave_app/test/media_workbench_test.dart` | refuses a fifth mark without replacing an earlier one | green |
| Mark candidates for comparison in one slot | Compare from review without any alternatives marked | `apps/assetweave_app/test/media_workbench_test.dart` | explains compare entry with no alternatives marked | green |
| Mark candidates for comparison in one slot | Leave or remove candidates from a comparison | `apps/assetweave_app/test/media_workbench_test.dart` | removes columns and returns to the same grid | green |
| Mark candidates for comparison in one slot | Drop a mark that leaves the active grid filter | `apps/assetweave_app/test/media_workbench_test.dart` | retains in-scope marks when an external hide or filter changes | green |
| Compare at one scale with an active candidate | Compare mixed image sizes | `apps/assetweave_app/test/media_workbench_test.dart` | compares mixed sizes at one scale through resize and pan | green |
| Compare at one scale with an active candidate | Reject or select the active candidate | `apps/assetweave_app/test/decision_workbench_test.dart` | keys reject or select only the active compared candidate | green |
| Compare at one scale with an active candidate | Use a control in an inactive column | `apps/assetweave_app/test/decision_workbench_test.dart` | direct column actions activate and use that candidate | green |
| Compare at one scale with an active candidate | Preserve the target and feedback while a compare write runs | `apps/assetweave_app/test/decision_workbench_test.dart` | pins the decision target while its write is in flight | green |
| Compare at one scale with an active candidate | Keep a column that becomes mismatched | `apps/assetweave_app/test/media_workbench_test.dart` | retains a mismatched column but disables its decisions | green |
| Compare at one scale with an active candidate | Re-scope a settled conflict when activating a column | `apps/assetweave_app/test/decision_workbench_test.dart` | does not adopt a previous column's conflict | green |
| Compare at one scale with an active candidate | Keep Left and Right for activation on the focused stage | `apps/assetweave_app/test/media_workbench_test.dart` | routes compare arrows and Shift pan without changing scale | green |
| Compare at one scale with an active candidate | Do not target an undisplayed candidate through review-only shortcuts | `apps/assetweave_app/test/decision_workbench_test.dart` | keeps review-only keys out of Compare | green |
| Compare at one scale with an active candidate | Activate and mark through the compare filmstrip | `apps/assetweave_app/test/media_workbench_test.dart` | filmstrip activates marked rows and X changes the set | green |
| Compare at one scale with an active candidate | Return to Compare after following a made-from link | `apps/assetweave_app/test/media_workbench_test.dart` | restores comparison after examining a made-from input | green |
| Compare at one scale with an active candidate | Remove the active column without losing its pending result | `apps/assetweave_app/test/decision_workbench_test.dart` | protects active removal and selects an adjacent column afterward | green |
| View artwork at game size | Check an intended size on the grid | `apps/assetweave_app/test/game_size_workbench_test.dart` | draws true-size mixed media and labels comparison candidates | green |
| View artwork at game size | Keep proportions for a rectangular footprint | `apps/assetweave_app/test/game_size_workbench_test.dart` | contains a square exactly in a rectangular footprint | green |
| View artwork at game size | Use saved settings without reading a disconnected game folder | `apps/assetweave_app/test/game_size_workbench_test.dart` | uses saved scale disconnected and gates Game size without a link | green |
| View artwork at game size | Use the applicable still and follow the active candidate | `apps/assetweave_app/test/game_size_workbench_test.dart` | keeps the single still and uses first stills with an active compare inset | green |
| View artwork at game size | Show available media without inventing a reference | `apps/assetweave_app/test/game_size_workbench_test.dart` | follows the pinned slot selection and distinguishes empty or absent references | green |
| View artwork at game size | Show a refused preview of a pinned selection | `apps/assetweave_app/test/game_size_workbench_test.dart` | names the refused first still in the reference outline | green |
| View artwork at game size | Do not assume a scale after a settings read fails | `apps/assetweave_app/test/game_size_workbench_test.dart` | offers retry without painting a default scale on read failure | green |
| View artwork at game size | Pan an oversized game-size row at true scale | `apps/assetweave_app/test/game_size_workbench_test.dart` | pans an oversized game-size row to its edge at true scale | green |
| Set game-size scale and choose a reference | Choose a slot or None with the keyboard | `apps/assetweave_app/test/game_size_workbench_test.dart` | searches and chooses a reference without saving until submit | green |
| Set game-size scale and choose a reference | Explain no matches, only this slot, or an unavailable pin | `apps/assetweave_app/test/game_size_workbench_test.dart` | distinguishes the reference picker's empty and unavailable states | green |
| Set game-size scale and choose a reference | Refuse invalid sizing input | `apps/assetweave_app/test/game_size_workbench_test.dart` | refuses invalid scale and footprint and discards cancelled settings | green |
| Set game-size scale and choose a reference | Save both footprint fields explicitly and recover from a stale draft | `apps/assetweave_app/test/game_size_workbench_test.dart` | saves both footprint fields and adopts stale edits without replay | green |
| Set game-size scale and choose a reference | Keep depth and focus when refreshing the picker | `apps/assetweave_app/test/game_size_workbench_test.dart` | keeps the searched picker anchor and active row when its data refreshes | green |
| Set game-size scale and choose a reference | Distinguish picker read failure from no matches | `apps/assetweave_app/test/game_size_workbench_test.dart` | retries a failed picker page without presenting no matches | green |
| Set game-size scale and choose a reference | Type in the footprint fields without controlling the stage | `apps/assetweave_app/test/game_size_workbench_test.dart` | ignores stage shortcuts while editing the footprint | green |
| Set game-size scale and choose a reference | Keep a footprint draft when the catalog refreshes | `apps/assetweave_app/test/game_size_workbench_test.dart` | keeps the footprint draft through refresh and discards it on Escape | green |

## 1. Store game-size settings

- [x] 1.1 Write and run failing core tests for link settings, revision-zero races, footprint validation, filtered paging, unavailable references, and a v6 upgrade. Use temporary libraries, one clock per test, and no game files outside the fixture.
- [x] 1.2 Implement migration 0007 and the game-size catalog and host commands. Verify the new core tests, the export migration tests, and scoped Dart analysis. Carry C3–C5 and C7 in the deltas and C6 and C8 in the module's documentation.

## 2. Compare candidates and make decisions

- [x] 2.1 Write and run failing media and decision tests for entering, marking, navigating and leaving Compare, shared scale and pan, in-flight feedback and decision targeting.
- [x] 2.2 Implement Compare marks, columns, first stills, shared controls, active decisions, filmstrip and Back routing. Verify media, decision and export workbench tests. Carry C1, C2, C9 and C10 in the desktop delta.

## 3. Draw game size and edit footprints

- [x] 3.1 Write and run failing Windows fixture tests for exact scale, rendering and panning, still choice, reference states, and footprint edits and conflicts.
- [x] 3.2 Implement the shared game-size stage and the footprint editor. Verify the corresponding game-size workbench cases and the existing viewer tests.

## 4. Set tile size and pin a reference

- [x] 4.1 Write and run failing fixture tests for the popover, reference search, keyboard focus, cancel, save, conflict and refresh.
- [x] 4.2 Implement the popover and reference picker. Verify the related game-size workbench tests, including no matches, one slot, an unavailable pin, and a late page reply.

## 5. Verify the Windows application

- [ ] 5.1 Run scoped analysis and affected core and Windows widget tests, then run `openspec validate --all --strict`.
- [ ] 5.2 [evidence] Capture the real Windows app in both themes for three- and four-column compare, Game size single and compare with a reference, and the settings popover. Use a temporary library and game folder. Link the ten screenshots in the evidence index. → evidence/windows-screenshots.md

## Workflow follow-up

- Complete Claude pre-ship review before opening the PR. Request Codex and KintsugiReview, watch Windows CI and commit the archive on the PR branch after the code is ready.
- The owner runs the Darksail and Godot hand check at milestone close against the real project.
