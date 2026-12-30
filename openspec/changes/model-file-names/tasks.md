# Tasks

## Test map

All rows cover `game-artwork-export` in `packages/assetweave_core/test/`.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Preserve known model extensions on default exports | Select a model in a linked folder | export_test.dart | exports known model suffixes to both folder types | red |
| Preserve known model extensions on default exports | Prefer recognized image bytes | export_test.dart | image signatures beat model names | red |
| Preserve known model extensions on default exports | Reject arbitrary suffixes | export_test.dart | only the final allowed suffix reaches the target | red |
| Preserve known model extensions on default exports | Export a glTF with external references | export_test.dart | writes only the original glTF | red |
| Keep an existing default model export on retry | Resume a previous default | export_test.dart | retries the recorded bin for the same decision | red |
| Keep an existing default model export on retry | Select again with a new decision | export_test.dart | moves unchanged bin after publishing a new selection | red |
| Keep an existing default model export on retry | Protect both paths on a move | export_test.dart | blocks edits at either end of a model move | red |

## 1. Export model names without losing earlier files

- [ ] 1.1 After owner approval, a fresh Astra worker on medium effort writes the first four tests with `ExportFixture`. Use synthetic bytes and a tiny glTF with missing external files. Cover all eight suffixes, mixed case, multiple dots, absent or unsafe suffixes, conflicting MIME, PNG/GIF signatures, existing opaque image suffixes, custom paths and unchanged sequence behavior. Check exact game paths, bytes, ledger hashes and counts. Push the tests and open a draft PR early. Windows CI runs only on PRs and main. Record the CI run showing `.bin` instead of the model name before changing code. Keep passing regression cases intact.
- [ ] 1.2 Add the last three tests using isolated, test-created pre-change ledger records and real files. Cover successful and interrupted writes, `up-to-date` hidden by failure, missing files, ordinary and startup retry, a new audit for the same artwork, a frozen-stem collision and a relink. Check both paths, status, claims, consent and baseline after edits and failed moves. Push and confirm the new-selection failures in CI. Use events, not sleeps or speed assertions. Never read prose or upload private or licensed fixtures.
- [ ] 1.3 Extend the existing opaque list in `export_plan.dart` per D1 and D2. Push and check the first four rows in CI. Mark passing rows green and confirm the legacy retry test now catches an unintended move before implementing D3.
- [ ] 1.4 Apply D3 in `export_service.dart` with the scoped catalog lookup in `export_catalog.dart` only as needed. Keep the existing claims, hash checks, guarded writes and cleanup. Push and verify the last three rows and existing export tests in Windows CI. Mark the remaining rows green.
- [ ] 1.5 Update `DESIGN.md` section 20.1. Check C1 and C2 against their delta requirements and carry C3 into the custom-target and external-reference instructions beside Select in `README.md`. Confirm both instructions explain what happens to files. Run `openspec validate --all --strict` and check the PR's Windows tests, analysis and build. Run none of those Dart or Flutter checks locally.

## Workflow follow-up

- For pre-ship review only, temporarily add `models: {claude: claude-opus-5-6}` and `thinking: {claude: medium}` under `review` in `openspec/specwright.yaml`. Use route `claude`, never `omp`. Check the model and effort in every receipt. Remove only those two lines before committing, verify no settings diff against `origin/main`, and stop if the review becomes stale. Never commit the pins.
- Limit code review to three rounds. From round two check only fixes and affected behavior. Escalate unresolved blockers. Post Codex and KintsugiReview requests as `sh1ny`, with other GitHub work as `KintsugiBot`. Use a separate verified process credential for each account.
- Archive on the branch before reporting ready. Check the final PR run and leave the merge to the owner.
