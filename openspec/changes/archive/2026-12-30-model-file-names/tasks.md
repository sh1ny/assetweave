# Tasks

## Test map

All rows cover `game-artwork-export` in `packages/assetweave_core/test/`.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Preserve known model extensions on default exports | Select a model in a linked folder | export_test.dart | exports known model suffixes to both folder types | green |
| Preserve known model extensions on default exports | Prefer recognized image bytes | export_test.dart | image signatures beat model names | green |
| Preserve known model extensions on default exports | Reject arbitrary suffixes | export_test.dart | only the final allowed suffix reaches the target | green |
| Preserve known model extensions on default exports | Export a glTF with external references | export_test.dart | writes only the original glTF | green |

## 1. Export model names without losing earlier files

- [x] 1.1 After owner approval, a fresh Astra worker on medium effort writes the first four tests with `ExportFixture`. Use synthetic bytes and a tiny glTF with missing external files. Cover all eight suffixes, mixed case, multiple dots, absent or unsafe suffixes, conflicting MIME, PNG/GIF signatures, existing opaque image suffixes, custom paths and unchanged sequence behavior. Check exact game paths, bytes, ledger hashes and counts. Push the tests and open a draft PR early. Windows CI runs only on PRs and main. Record the CI run showing `.bin` instead of the model name before changing code. Keep passing regression cases intact.
- [x] 1.2 Test D3 with isolated, test-created ledger records and real files. Startup skips a completed `.bin`. Explicit retry or selection moves it, and startup recovery moves an unfinished `.bin` write. Check the new bytes and hash, cleanup of the unchanged old file, visible blocks for edits at either path, unchanged ownership on failure and an exact custom `.bin` target. Push and confirm the move tests fail in CI before implementation. Use events, not sleeps or speed assertions. Never read prose or upload private or licensed fixtures.
- [x] 1.3 Extend the existing opaque list in `export_plan.dart` per D1 and D2. Leave recovery, claims, hash checks and cleanup unchanged. Push and verify the four rows, D3 cases and existing export tests in Windows CI. Mark the passing rows green.
- [x] 1.4 Update `DESIGN.md` section 20.1. Check C1 against its delta requirement and explain beside Select in `README.md` that users supply external glTF files separately. Run `openspec validate --all --strict` and check the PR's Windows tests, analysis and build. Run none of those Dart or Flutter checks locally.

[Windows CI on the tests alone](https://github.com/sh1ny/assetweave/actions/runs/52701578840) reported seven failures. New exports and moves kept `.bin` instead of `.glb` or `.gltf`. Retry ignored an edit at the new `.glb` path.

[Windows CI](https://github.com/sh1ny/assetweave/actions/runs/52704560135) passed after the test distinguished Godot's `res://` display path from the relative path on disk.

## Workflow follow-up

- For pre-ship review only, temporarily add `models: {claude: claude-opus-5-6}` and `thinking: {claude: medium}` under `review` in `openspec/specwright.yaml`. Use route `claude`, never `omp`. Check the model and effort in every receipt. Remove only those two lines before committing, verify no settings diff against `origin/main`, and stop if the review becomes stale. Never commit the pins.
- Limit code review to three rounds. From round two check only fixes and affected behavior. Escalate unresolved blockers. Post Codex and KintsugiReview requests as `sh1ny`, with other GitHub work as `KintsugiBot`. Use a separate verified process credential for each account.
- Archive on the branch before reporting ready. Check the final PR run and leave the merge to the owner.
