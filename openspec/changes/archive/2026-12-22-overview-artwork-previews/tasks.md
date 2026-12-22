# Tasks

## Test map

`overview` is the overview requirement of `asset-slot-catalog`. `rows`, `pictures` and `open` are the three requirements of `desktop-workbench`, in the order of its delta spec. App tests are in `apps/assetweave_app/test/`.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| overview | Count records beyond the loaded page and resolve a hidden selection | `packages/assetweave_core/test/catalog_overview_test.dart` | counts beyond the loaded page and includes hidden selections | green |
| overview | Return the newest eligible candidate where nothing is selected | `packages/assetweave_core/test/catalog_overview_test.dart` | returns the newest candidate not hidden or rejected when nothing is selected | green |
| overview | Return no fallback when it does not apply | `packages/assetweave_core/test/catalog_overview_test.dart` | returns no unselected candidate beside a selection or without an eligible one | green |
| overview | Reject an invalid overview window without returning partial counts | `packages/assetweave_core/test/catalog_overview_test.dart` | refuses out-of-scope and oversized overview windows | green |
| rows | Open a populated project and an asset | `decision_export_workbench_test.dart` | opens project and asset overviews with current export and artwork | green |
| rows | Show the newest candidate when nothing is selected | `overview_artwork_workbench_test.dart` | shows and marks the newest candidate on slot and asset rows | green |
| rows | Follow a selection or a rejection | `overview_artwork_workbench_test.dart` | updates the row picture after a selection, a clear and a rejection | green |
| rows | Show the empty box when no candidate is eligible | `overview_artwork_workbench_test.dart` | shows an empty box without eligible candidates and keeps a hidden selection | green |
| rows | Distinguish an empty overview from a failed read | `decision_catalog_workbench_test.dart` | distinguishes loading empty and failed overviews | green |
| rows | Keep overview rows when a summary fails | `decision_export_workbench_test.dart` | preserves navigation when grouped catalog or export summary fails | green |
| pictures | Show pictures for the visible tiles | `overview_artwork_workbench_test.dart` | loads pictures only for artwork tiles in view | green |
| pictures | Tell loading, damaged and unsupported artwork apart | `overview_artwork_workbench_test.dart` | gives loading, damaged, unsupported and busy tiles their own look | green |
| pictures | Keep the grid in place when an agent captures artwork | `overview_artwork_workbench_test.dart` | keeps artwork tiles in place when an agent captures more | green |
| pictures | Keep the grid in place when an agent captures artwork | `overview_artwork_workbench_test.dart` | keeps the rows in view when one artwork arrives | green |
| open | Open artwork without a slot and return | `overview_artwork_workbench_test.dart` | opens artwork without a slot and returns to its tile without a write | green |
| open | Open artwork by keyboard | `overview_artwork_workbench_test.dart` | moves through the artwork grid by keyboard and opens a tile | green |
| open | Leave the asset while its viewer is open | `overview_artwork_workbench_test.dart` | closes the artwork viewer when another page opens | green |
| open | Refresh the open artwork after an outside change | `overview_artwork_workbench_test.dart` | refreshes the open artwork and returns to its moved tile | green |
| open | Return when the opened tile is no longer loaded | `overview_artwork_workbench_test.dart` | keeps the scroll position when the opened tile is no longer loaded | green |

## Rules for every group

- The approved mockup is `docs/design/overview-artwork-previews/mockup.html` at commit `0cbea902dc9c1646aedaf7ae773117a4c775993b`. Its look is binding, together with the measurements in `design-note.md` beside it.
- Tests read only fixtures in the test tree and files the project ships. They never read a README, a file under `docs/` or another prose document.
- A slow runner never fails a test. Assert order and outcome, not elapsed time. Wait for an event, not for a duration. Drive the one-second Loading tag and every timeout with the test's own clock (`ManualTicks`), and use that one clock everywhere in the test. Use real time only as a generous guard against a hang. Do not add retries, and share no process state between tests.
- Never open the owner's library at `%LOCALAPPDATA%\AssetWeave`. Tests use fixture libraries. A run of the app gets a new temporary library through an absolute `--library` path. Delete it afterwards.
- Sample pictures are invented. This repository is public.
- Before a full test suite, a build or a full analysis, run the machine check named in the worker brief (`gaming-check.ps1`). Exit code 1 means wait.

## 1. Return the fallback from the core read

- [x] 1.1 Add the two red core tests from the map to `catalog_overview_test.dart`. Cover a hidden newest candidate, a rejected second newest, candidates placed at the same time, an asset whose newest eligible candidate is in a slot the caller did not request, a slot with a selection, an asset with one selected slot, and an empty slot. Assert that the watermark does not change. Verify that both fail because the new fields are missing: run `dart test test/catalog_overview_test.dart` in `packages/assetweave_core`.
- [x] 1.2 Add `newestUnselected` to `OverviewSlot` and `newestUnselectedArtworkId` to `ProjectAssetOverview`, and fill them in the two existing queries of `catalog_overview.dart` (D1). Settle C1: the selection fields stay null where nothing is selected, as the delta requirement says. Verify that all four `overview` rows of the map pass with the same command, and that `core_host_test.dart` passes in the app.

## 2. Show and mark the fallback on overview rows

- [x] 2.1 Create `overview_artwork_workbench_test.dart` with a fixture library and the three red `rows` tests. Assert the words, the dashed frame, the empty 40 px slot pictures and the unchanged selection counts. For the hidden selection assert that the row has no dashed frame. Count host calls and assert that a refresh makes one overview read per page and none per row. Verify that the tests fail on the missing picture or words.
- [x] 2.2 Give `DashedFrame` in `controls.dart` dash, gap and stroke values, and keep today's values for its present users. Give `OverviewThumbnail` a not-selected state with the frame and sizes from `design-note.md`, also around the icon of a picture that cannot be shown. Verify with the frame assertions of 2.1.
- [x] 2.3 Show the fallback in the slot rows and asset rows of `project_panes.dart`, with "Showing newest, not selected" semibold in the `text` colour. Settle C2: the row never shows the picture without the words. Verify that the three tests pass, then `decision_export_workbench_test.dart` and `decision_catalog_workbench_test.dart`.
- [x] 2.4 Describe the two overview pages in `DESIGN.md` §21.2 in a few sentences: what a row shows with no selection, how it is marked, and that the Artwork grid shows pictures and opens artwork. Verify by reading it against the delta specs.

## 3. Show pictures in the Artwork grid

- [x] 3.1 Move the slot tile's loading and drawing code from `_TileState` into `TilePreview` in `media/media_tile_preview.dart`, with separate width and height limits and the in-view flag (D4). Change no behaviour of the slot grid. Settle C4 in the doc comment of `TilePreview`. Verify that `media_workbench_test.dart` passes without a change to its tests.
- [x] 3.2 Add the three red `pictures` tests. Hold replies at a gate to assert that rows and tiles together never run more than two loads. Assert no preview read for an opaque file, for a tile that was never in view, and for the whole grid while slot rows push it below the view. Assert that a busy tile asks once more when it is shown again and not a third time. Verify that they fail because tiles show no picture.
- [x] 3.3 Draw the 168 px Artwork tiles with `TilePreview`, the page's existing thumbnail queue and the tile states in `design-note.md`. Change the grid stride to 176 px so that the scroll position holds when artwork arrives. Set the in-view flag from the grid's sliver constraints. Settle C3 with the two-load assertion of 3.2. Verify that the three tests pass, then `capture_workbench_test.dart` and `workbench_test.dart`.

## 4. Open artwork from the asset page

- [x] 4.1 Add the five red `open` tests. Compare the catalog watermark, reviews and selections before and after viewing. Release a held preview reply after leaving the asset, and assert that the old artwork does not return. For the last test open the last tile of a full page of 50. Cover newer artwork pushing it out, and an agent hiding it, and assert that no further artwork page is read. Verify that the tests fail because a tile does not open.
- [x] 4.2 Make `MediaSession._sync` reset when the asset changes, and make `refresh` read the open artwork's facts when no slot is open (D3). Settle C5 in the doc comment of `_sync`. Verify that `media_workbench_test.dart` still passes.
- [x] 4.3 Pass the media session from `workbench.dart` to `ArtworkPane`, and show `MediaPane` there while a viewer is open (D2). Keep the scroll offset and the focused tile's ID, and restore them as S5 and Flow gaps 3 and 4 say. Show a save that finishes after Escape in the shared notice widget, and add a test for it. Verify that the open, leave, refresh and return tests pass.
- [x] 4.4 Give the Artwork grid one Tab stop with arrow keys, Home, End, Enter and Space, a visible focus ring and the hover look (D5). Verify that the keyboard test passes and that every `open` row of the map is green.

## 5. Check the built pages against the mockup

- [x] 5.1 Run the full checks once: `dart format --output=none --set-exit-if-changed packages apps tool`, `dart analyze --fatal-infos`, the core tests, the app tests and `openspec validate --all --strict`. Run parts that do not depend on each other at the same time if the computer has room. Verify that all pass and every map row is green.
- [x] 5.2 Build the app and fill a temporary library with invented pictures that match the mockup's rows, names and tile states. Check alignment and spacing against section B of the owner's interface principles (`ui-ux-principles.md`, named in the worker brief), and fix what is off. Verify that the asset page and the project page open in a 1440 × 900 window in both themes.
- [x] 5.3 [evidence] Put the planned asset page (left, from `docs/design/overview-artwork-previews/screenshots/`) beside the built one (right) at 1440 × 900, dark above light → evidence/asset-page.png
- [x] 5.4 [evidence] Do the same for the project page at 1440 × 900 → evidence/project-page.png
- [x] 5.5 [evidence] Do the same for the row states of the mockup's `rows` view → evidence/rows.png
- [x] 5.6 [evidence] Do the same for the tile states of the mockup's `tiles` view, including Loading, damaged, unsupported, focus and New → evidence/tiles.png
- [x] 5.7 [evidence] Compare each pair. Fix every visible difference, or list it with its reason for the owner to accept. Write "None" if there is none. Leave out font rendering between browser and app → evidence/differences.md
- [x] 5.8 Delete the temporary library, the generated pictures and other scratch files of this change. Verify that `git status` shows only files of this change.

## Workflow follow-up

- The owner accepts each entry of `evidence/differences.md`, one by one, before the pull request opens.
- A reviewer that is not a Claude model runs the code review, at most three rounds. It checks that the side-by-side images exist and that the list of differences is honest.
