# Tasks

## Builder rules

- A fresh worker builds this change. Tests, analysis and builds run only in GitHub CI, never on the owner's PC, and neither does the helper. `dart format`, `flutter pub get`, `git` and `openspec validate` are fine there. Before a step that may be heavy, run `pwsh -NoProfile -File F:/Dev/Orca/Workspace/Mastermind/tools/gaming-check.ps1` and wait while it exits with 1. Open no visible app or browser window.
- Leave every other AssetWeave workspace and branch alone, `feat/model-viewer` and pull request 47 included, and the main checkout at `F:/Dev/Dart/assetweave`. The 3D viewer's CI runs must not wait for this change's repeat.
- Commits have `Nikolay Bochev <309868+sh1ny@users.noreply.github.com>` as author and committer and end with the KintsugiBot trailer, with no other assistant trailer. GitHub work and pushes run as `KintsugiBot` with a credential scoped to the process. Never move or push `main`.
- Text a person reads follows the `unslop` skill, and documents get `ce-noslop` in `mode:edit` before a commit.
- Remove only temporary files you created, and stop only processes you started.
- Change `export_process.dart` and nothing else outside this change's folder. If the fix needs product code, another helper, a retry, a longer guard or an `exit()` call, stop and ask.

## Test map

The change has no spec scenarios (`skip_specs: true`). These rows cover the brief's requirements.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Helper exits by itself | Its work is done | temporary repeat, design D2 | old and fixed helper in `waiting` mode, side by side | n/a: measured in CI, not in the suite |
| Helper exits by itself | A barrier fails | temporary repeat, design D2 | wrong line and closed stdin at each barrier | n/a: measured in CI, not in the suite |
| Export tests still hold | Existing scenarios | `packages/assetweave_core/test/export_process_test.dart` | all tests in the file | green |

## 1. Fix the helper

- [ ] 1.1 In `packages/assetweave_core/test/fixtures/export_process.dart`, make `barrier` read with `stdin.readLineSync()` and throw when the line is not `go`. Remove `_input`, both `await _input.cancel()` calls and the `dart:async` import. Keep `core.close()` and `await lock.close()` in their `finally` blocks. Verify: `git grep -nE "_input|dart:async|stdin\.(transform|listen)" -- packages/assetweave_core/test/fixtures/export_process.dart` finds nothing, and `dart format` changes nothing.
- [ ] 1.2 Write C1 as a doc comment on `barrier`: read stdin only with `readLineSync()`, because cancelling a stdin subscription on Windows can leave the process running after `main` has finished, with a link to dart-lang/sdk#65207. Verify: the comment is on `barrier`.
- [ ] 1.3 Open a draft pull request from `bugfix/export-helper-exit` so that CI runs. Verify: the Windows CI job is green on the pull request's head, including `export_process_test.dart`. A red test is investigated, never rerun to get green.

## 2. Show in CI that the helper always exits

- [ ] 2.1 Verify A2: run `git fetch origin 4d812494da349b55eb16a7cce8e6283f8ce005b5` and read its driver, marked helper and workflow. If GitHub no longer serves the commit, write the repeat again from design.md, "Evidence" and D2. Verify: the builder has a driver to start from, and the task's commit message says which way it came.
- [ ] 2.2 On a temporary branch `probe/export-helper-exit`, adapt the driver to D2: the helper from `de3a0c8` against the fixed helper, both built natively, the accounting of every start, the failing barriers and the 30-minute job limit. Never put this code on `bugfix/export-helper-exit` and never open a pull request for it. Verify: `git diff --name-only origin/main...bugfix/export-helper-exit` lists only the helper and this change's folder.
- [ ] 2.3 [evidence] Run the repeat under D2's limits, at most three runs, one at a time. Record for each run its link, the totals per arm, the count for each failing barrier and the last step of any hang. Verify: one run meets every pass condition of D2. If the fixed helper hangs once, or three runs decide nothing, stop and report → evidence/repeat.md
- [ ] 2.4 Delete the temporary branch on GitHub and locally. Verify: `git ls-remote --heads origin probe/export-helper-exit` prints nothing.

## Workflow follow-up

- The other model family than the builder's reviews the code before it ships: at most 3 rounds, medium effort, and the receipt names the model. A blocker still open after round 3 goes to the coordinator.
- Archive the change on the branch before reporting it ready.
- Post the `@codex review` and KintsugiReview requests as `sh1ny`. That account is for review requests only.
- The builder owns the pull request until it is ready to merge: CI, review comments and conflicts with `main`.
- The merge is the owner's.