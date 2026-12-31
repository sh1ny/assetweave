# Proposal

## Why

Two CI runs failed because a test program stayed alive after its work was done. The program is `export_process.dart`, the helper that the export tests start as a second process. It had printed its result, the test had read it, and the test then waited five minutes for an exit that never came ([2026-12-11](https://github.com/sh1ny/assetweave/actions/runs/48806151555/attempts/1), [2026-12-31](https://github.com/sh1ny/assetweave/actions/runs/52918348623/attempts/1)).

The cause is proven. The helper reads stdin through a subscription and cancels it at the end. On Windows that sometimes leaves the Dart process running after `main` has finished. In CI the helper hung in 58 of 11,271 starts with the subscription and its cancel, and in 0 of 11,270 starts without them (design.md, "Evidence").

No roadmap milestone is open for this change, and it advances no exit criterion.

## What Changes

- `export_process.dart` reads each release line with `stdin.readLineSync()`. It no longer opens a stdin subscription, so nothing is left to cancel at the end.
- A comment on the helper's `barrier` function says why it must stay that way.

The change is in one test helper. The tests that start it, the product code and the CI workflow stay as they are.

Out of scope: product code, other flaky tests, the CI workflow on main, dependency and Dart SDK updates, and the 3D viewer. The change defends against one thing, a test helper that stays alive after its work is done.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. The product does not change, so the change sets `skip_specs: true`.

## Impact

- `packages/assetweave_core/test/fixtures/export_process.dart`
- No stored data, MCP tool, dependency, setting or message text changes.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Which helpers to fix

- **Choice:** Fix `export_process.dart` only. It is the only helper that hung.
- **Rejected:** Changing `decision_process.dart` too. It also cancels a stdin subscription, but it did so 22,437 times without a hang (design.md, "Helpers checked").
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent (the brief says to fix the helpers that have the problem)

### S2: No guard, retry or forced exit

- **Choice:** Remove the cause. Add no longer guard time, retry, skipped test, `exit()` call, test framework, wrapper or process manager.
- **Rejected:** `exit()` after `core.close()`, because it would also end the process if later code left something else open, and the test would no longer notice.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** user (the approved brief states this rule)