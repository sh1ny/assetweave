# Repeat of the old and the fixed helper

The first of the three allowed runs met every pass condition of design D2, so no other run was started.

- **Run:** [52971776366](https://github.com/sh1ny/assetweave/actions/runs/52971776366), 2026-12-31, `windows-latest`, Dart 3.14.3, 25 minutes in total.
- **Code:** commit `95d2c742` on the temporary branch `probe/export-helper-exit`. Its driver was adapted from commit `4d81249a`, which GitHub still served.
- **Old helper:** `export_process.dart` from `de3a0c8` (blob `11d4cd71`).
- **Fixed helper:** `export_process.dart` from `bugfix/export-helper-exit` (blob `a91dbbaa`). The run checked both blobs before it built them.

## Side by side

Both helpers ran in `waiting` mode, built natively. They alternated within one job for 20 minutes.

| Helper | Started | Finished | Hung | Failed | Not accounted for |
|---|---|---|---|---|---|
| Old | 13,446 | 13,357 | **89** | 0 | 0 |
| Fixed | 13,443 | 13,443 | **0** | 0 | 0 |

A start counted as hung when the helper was still running 90 seconds after it received `go`. In all 89 hangs the last line the old helper wrote was its JSON result, so its export was done. The job then killed it and waited for its exit.

The slowest exit after `go` took 11.3 seconds for the fixed helper and 4.9 seconds for the old one. The log does not show why. Both are far below the 90-second limit.

## Failing barriers

The job started the fixed helper 20 times for each row and input. Every helper exited by itself.

| Mode | Barrier | Wrong line: exited | Closed stdin: exited |
|---|---|---|---|
| `waiting` | `waiting` | 20 of 20 | 20 of 20 |
| `lease` | `leased` | 20 of 20 | 20 of 20 |
| `install` | `installed` | 20 of 20 | 20 of 20 |
| `race` | `before-replace` | 20 of 20 | 20 of 20 |
| `replaced` | `after-replace` | 20 of 20 | 20 of 20 |
| `disputed` | `before-replace` | 20 of 20 | 20 of 20 |
| `disputed` | `after-replace`, after a normal `go` at `before-replace` | 20 of 20 | 20 of 20 |

The slowest of these exits took 185 ms.

## Not covered

- The repeat used native builds. The export tests run the helper on the Dart VM, where the hang is too rare to compare.
- Only `waiting` mode was repeated side by side.
