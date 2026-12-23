# Tasks

## Test map

The change has no delta specs (`skip_specs: true`), so there is no scenario to map. These are the tests it adds. Core tests are in `packages/assetweave_core/test/`, app tests in `apps/assetweave_app/test/`.

| Place | Case | Test file | Test name | State |
|---|---|---|---|---|
| Save original | First reason lost, new name and existing file | `media_save_test.dart` (app) | looks up a destination again when the reason is lost | green |
| Save original | Reason lost twice | `media_save_test.dart` (app) | refuses a destination when the reason is lost twice | green |
| Capture lookup | First reason lost for a missing manifest | `content_store_test.dart` | keeps the not-found reason of a missing manifest | green |
| Backup folder | First reason lost, folder holds a file | `export_test.dart` | keeps a backup folder that holds a file when the reason is lost | green |
| Backup folder | First reason lost, folder is empty | `export_test.dart` | removes an empty backup folder on the second try | green |
| Exported file | Reason lost while deleting a file | `export_test.dart` | deletes a file with one call even when the reason is lost | green |
| Backup folder | Reason lost twice, or another reason | `export_test.dart` | reports a backup folder that cannot be removed | green |
| New folder | Reason lost, an entry is there | `export_test.dart` | accepts a shared folder when the reason is lost | green |
| New folder | No entry, known reason, or exclusive | `export_test.dart` | reports a folder that cannot be created | green |
| Agent config | Reason lost, the target appeared | `agent_config_test.dart` | reports a changed file when the reason is lost | green |
| Agent config | Reason lost, no target, or replace | `agent_config_test.dart` | reports a failed publication when the reason is lost | green |

## Rules for every group

- Each test passes in a function that returns the failed results it needs, including the reason on a second call. A test never reads the reason of a real failed call, because Windows' answer can be lost there too.
- No test waits, repeats itself or measures time. Tests use a new temporary folder with an absolute path, and read no README or other prose document.
- Add the optional argument first, with no change in behaviour, so that a red test fails on its assertion and not on compilation.
- Tests and smoke runs on the owner's PC are headless and show no app window. Task 4.2 is the only step that needs a real window. Never run it with the other checks.
- Do not run a full test suite or a build before the machine check named in the worker brief (`gaming-check.ps1`). Exit code 1 means wait.

## 1. Open again after a lost reason

- [x] 1.1 Move `openWithReason` from `game_project_paths.dart` to `windows_library_probe.dart`, add a type name for the signature of `CreateFile`, and export both from `assetweave_core.dart` (D1). Settle C1 in the doc comment of `openWithReason`. Verify that `dart test test/game_project_paths_test.dart` passes in `packages/assetweave_core`.
- [x] 1.2 Add the optional open function to `originalFileIdentity` and `readContentFile`, and add the three tests of these two places (D5). Verify that the two red ones fail on their assertions: run `flutter test test/media_save_test.dart` in the app and `dart test test/content_store_test.dart` in core.
- [x] 1.3 Use `openWithReason` in `_lookup` and `_readContent`. Verify that both test files pass.

## 2. Export folders

- [x] 2.1 Verify A2: in a throwaway script, ask Windows many times to delete a folder that holds a file, through a handle with `FileDispositionInfo`. Settled when every attempt fails, the reason is `ERROR_DIR_NOT_EMPTY` or lost, and the file is still there. Do not commit the script. If another reason appears, stop, because D2 depends on it.
- [x] 2.2 Add the optional delete function to `removeBackupDirectory`, and add the three backup folder tests. Assert that both calls get the same handle, that the file keeps its bytes, that a known reason gets one call only, and that a second lost reason throws. Verify that the two red ones fail on their assertions: `dart test test/export_test.dart` in core.
- [x] 2.3 Repeat the delete once in `_PinnedEntry.delete`, only when the caller accepts a folder that is not empty and the reason is lost (D2). Settle C2 in its doc comment. Verify that the three tests pass and that deleting a file still makes one call.
- [x] 2.4 Rename `_mkdir` to `createExportDirectory`, give it the optional create function, and add the two new folder tests. Cover an existing folder, no entry, `ERROR_ACCESS_DENIED` with a folder present, and an exclusive create with a folder present. For a file and a junction at the path, assert that `stage` below it still refuses with `UnsafeExportEntry`. Verify that the red one fails on its assertion.
- [x] 2.5 Add the existence check after a lost reason to `createExportDirectory` (D3). Settle C3 in its doc comment. Verify that `dart test test/export_test.dart` passes.

## 3. Agent config rename

- [x] 3.1 Add the optional rename function to `ConfigFile.publish` and `_publish`, and add the two agent config tests. Create the other program's file in the `afterRecheck` hook. Assert the exact message, one rename call, the other file's bytes, and that no staged file is left. Verify that the red one fails on the message: `dart test test/agent_config_test.dart` in core.
- [x] 3.2 Check whether the target exists after a lost reason when the rename must not replace (D4). Settle C4 in the doc comment of `_publish`. Verify that `dart test test/agent_config_test.dart` passes.

## 4. Check the whole change

- [x] 4.1 After the machine check, run the full core and app test suites, `dart analyze` and `openspec validate --all --strict`. Verify that all pass, and that `git diff` against main shows no change to message texts, dependencies or files outside the proposal's Impact list and the tests.
- [x] 4.2 Needs a real window, so run it only in one batch at a time the owner picks: build the release with `dart run tool/release.dart`, then check it with `dart run tool/release.dart --verify`, which starts the real app. Verify that both exit with code 0. Windows CI runs the same two commands on the pull request.
