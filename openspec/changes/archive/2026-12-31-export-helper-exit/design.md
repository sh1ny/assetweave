# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components (new component, or 3+ with directed relationships) | no | One function and two `finally` blocks change in one test helper. |
| T2 State (persistent state, caches, 3+ state machine) | no | The helper keeps no state of its own. |
| T3 Concurrency (background work, workers (processes, threads or isolates), async pipelines, timers, retries) | yes | The helper is a second process, and some of its barriers run in the export I/O isolate (`packages/assetweave_core/lib/src/export/export_disk.dart:130-142`). |
| T4 Boundaries (data format, migration, shared interface, IPC, external) | yes | The test releases the helper over its stdin pipe (`packages/assetweave_core/test/export_process_test.dart:110-113`). |
| T5 Volume (grows without a fixed bound) | no | |
| T6 Risk (security, money, data loss, unrecoverable user data) | no | Test code only. |

TIER: FULL

## Context

The export tests start `export_process.dart` as a child process (`packages/assetweave_core/test/export_process_test.dart:79-92`). At a barrier the helper prints an event, then waits for the line `go` (`packages/assetweave_core/test/fixtures/export_process.dart:14-20`). It reads stdin through one global `StreamIterator` (`packages/assetweave_core/test/fixtures/export_process.dart:10-12`) and cancels that iterator last, in the lease mode (`packages/assetweave_core/test/fixtures/export_process.dart:76-79`) and in every other mode (`packages/assetweave_core/test/fixtures/export_process.dart:123-126`).

After it reads the helper's JSON result, the test waits for exit code 0 (`packages/assetweave_core/test/export_process_test.dart:115-116`, `packages/assetweave_core/test/export_process_test.dart:122-127`). Both failed CI runs stopped at that wait, with a helper in `waiting` mode. The test's `go` leaves the child's stdin open (`packages/assetweave_core/test/export_process_test.dart:110-113`).

In `waiting` mode the barrier runs in the helper's main isolate (`packages/assetweave_core/test/fixtures/export_process.dart:90-101`), so that isolate opens the stdin subscription, does the export, then cancels. In `install`, `race`, `replaced` and `disputed` mode the barrier runs inside the file operations (`packages/assetweave_core/test/fixtures/export_process.dart:44-64`), which the I/O isolate performs. `clear` and `retry-recovery` already use `stdin.readLineSync()` there (`packages/assetweave_core/test/fixtures/export_process.dart:34-39`).

### Evidence

A temporary branch repeated the helper in GitHub CI on `windows-latest` with Dart 3.14.3. The parent did what the test does: hold the slot lease, start the helper, release the lease, send `go`, read the JSON, wait for the exit. It alternated the arms within one job, so all of them saw the same runner load.

- **Original:** the committed helper, unchanged.
- **Marked:** a copy that appends a line to a file after each step.
- **Without the cancel:** the marked copy with one difference. It reads the release line with `stdin.readLineSync()`, so it has no stdin subscription and no cancel.

| Run | What was repeated | Hung with the cancel | Hung without it |
|---|---|---|---|
| [1](https://github.com/sh1ny/assetweave/actions/runs/52953926631) | helper, `waiting`, on the Dart VM as in the tests | 1 of 2,684 | 0 of 2,684 |
| [2](https://github.com/sh1ny/assetweave/actions/runs/52957217818) | the same under more load | 0 of 1,975 | 0 of 1,973 |
| [3](https://github.com/sh1ny/assetweave/actions/runs/52960444781) | helper, `lease`, on the Dart VM | 0 of 2,486 | 0 of 2,485 |
| 3 | small native program, cancel 50 ms after the line | 8 of 1,646 | 0 of 1,647 |
| 3 | small native program, cancel at once | 0 of 2,089 | 0 of 2,089 |
| 3 | small program on the Dart VM, cancel after 50 ms | 0 of 455 | 0 of 453 |
| 3 | small program on the Dart VM, cancel at once | 0 of 464 | 0 of 461 |
| [4](https://github.com/sh1ny/assetweave/actions/runs/52963466824) | helper, `waiting`, built natively | **58 of 11,271** | **0 of 11,270** |
| [5](https://github.com/sh1ny/assetweave/actions/runs/52967102339) | `decision_process.dart`, built natively | 0 of 22,437 | 0 of 22,437 |
| 5 | helper, `lease`, built natively | 0 of 38,174 | 0 of 38,174 |

Run 4 is the proof. The arms had the same number of starts and alternated, and all 58 hangs fell on the side with the cancel. If the cancel made no difference and the starts were independent, the chance of that would be about 1 in 10^17. Its totals:

```
PROBE TOTAL arm=original finished=5603 hung=32 errors=0 slowestExitMs=70
PROBE TOTAL arm=marked finished=5610 hung=26 errors=0 slowestExitMs=110
PROBE TOTAL arm=sync finished=11270 hung=0 errors=0 slowestExitMs=89
```

A start counted as hung when it was still running 90 seconds after its result. The slowest normal exit in run 4 took 110 ms. The unmarked helper hung as often as the marked one, so the markers did not cause the hang.

All 26 marked hangs in run 4, and the hang on the Dart VM in run 1, show the same last step:

```
PROBE HANG trial=1507 arm=marked steps: result printed > close entered > close returned > cancel entered > cancel returned > main finished
PROBE HANG trial=1507 after the parent closed stdin: still alive
```

In the hangs we caught, this rules out three other explanations:

- **`core.close()` hangs.** It returned in every marked hang.
- **The cancel itself never returns.** It returned, and `main` finished. The process stays alive afterwards.
- **The helper waits for its parent to close stdin.** The parent closed it for all 59 hung helpers, and all were still alive 20 seconds later.

Three limits. The third arm removes the stdin subscription together with its cancel, so the comparison proves that the pair causes the hang, not the cancel alone. That is also exactly what the fix removes. The hang is rare on the Dart VM, which the tests use: 1 of 4,659 starts of the `waiting` helper over runs 1 and 2, against 0 of 4,657 without the cancel. That difference alone would prove nothing. The comparison rests on the native build of the same source, and the one Dart VM hang ended at the same last step. The hang also seems to need some work between the read and the cancel. An immediate cancel never hung.

The likely reason is a known fault in the Dart VM on Windows, [dart-lang/sdk#65207](https://github.com/dart-lang/sdk/issues/65207): cancelling a piped stdin subscription can lose a race with the read that is still pending, and the VM then waits for that read for ever. The issue is closed as fixed, but the 3.14.3 source still has the old code. The proof above does not depend on this explanation (A1).

### Helpers checked

| Program | Same problem? | Why |
|---|---|---|
| `export_process.dart`, `waiting` | yes | Hung in CI twice and in runs 1 and 4. |
| `export_process.dart`, `lease` | not seen | It cancels right after the release. 0 hangs in 40,660 starts. It uses the same `barrier`, so the fix covers it. |
| `export_process.dart`, `install`, `race`, `replaced`, `disputed` | not measured | The I/O isolate opens the subscription and never cancels it. The main isolate cancels an iterator that never listened. The same fix covers them. |
| `export_process.dart`, `clear`, `retry-recovery`, `plain`, `partial` | no | They read with `readLineSync()` or not at all. |
| `decision_process.dart` | no | `.first` cancels its subscription right after the line (`packages/assetweave_core/test/fixtures/decision_process.dart:35-38`), and the parent closes stdin (`packages/assetweave_core/test/decision_process_test.dart:139-142`). 0 hangs in 22,437 starts. |
| `capture_process.dart` | no | Reads stdin to its end and never cancels (`packages/assetweave_core/test/fixtures/capture_process.dart:58`). |
| `coordination_process.dart` | no | The same (`packages/assetweave_core/test/fixtures/coordination_process.dart:17`, `packages/assetweave_core/test/fixtures/coordination_process.dart:40`). |
| `capture_console.dart`, `decision_console.dart`, `media_console.dart` | no | Product serving code reads stdin to its end (`apps/assetweave_mcp/lib/src/transport.dart:40`, `apps/assetweave_mcp/lib/src/transport.dart:335`), then `finishConsole` ends the process (`apps/assetweave_mcp/lib/src/server.dart:77-83`). |
| `recovery_console.dart`, `upgrade_console.dart`, `warning_console.dart` | no | The same serving code reads stdin until the parent closes it (`apps/assetweave_mcp/test/stdio_test.dart:2953-2959`). |
| `blocked.dart` in `release_zip_test.dart` | no | Reads stdin to its end, and the test kills it on purpose (`tool/test/release_zip_test.dart:242-252`). |
| `apps/assetweave_app/test` | no | A search for `stdin` in this folder finds nothing. |

Except for `export_process.dart` and `decision_process.dart`, these verdicts come from reading the code.

## Decisions

### D1: Read the release line synchronously

- **Choice:** `barrier` calls `stdin.readLineSync()` and throws when the line is not `go`. The global `_input` iterator and both `await _input.cancel()` calls go away, and so does the `dart:async` import that only they need. The `finally` blocks keep `core.close()` and `await lock.close()`.
- **Rejected:** Calling `exit()` after the close, because it would hide anything else that keeps the process alive later. Closing stdin from the test, because it did not free any of the 59 hung helpers. Updating the Dart SDK, because dependency updates are out of scope.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

The helper already reads this way in two modes, so this adds no new pattern. The arm without the cancel in run 4 is this fix.

A synchronous read blocks its isolate until the line arrives. That is safe at each barrier. In `waiting` and `lease` mode nothing else in the helper has work to do meanwhile, and the arm without the cancel finished every start. In the other modes the I/O isolate handles one command at a time, and the main isolate waits for the reply (`packages/assetweave_core/lib/src/export/export_disk.dart:81-89`, `packages/assetweave_core/lib/src/export/export_disk.dart:141-142`).

When a barrier or a check fails, the helper has no open stdin subscription either. A closed stdin makes `readLineSync()` return null, so the barrier throws, the `finally` block closes the library or the lease, and the process ends.

### D2: Show the fix in CI with the same repeat

- **Choice:** The builder repeats run 4 on a temporary branch, `probe/export-helper-exit`, that never merges. One arm is the helper from `de3a0c8`, the other is the fixed helper from the change branch. Both are built natively and alternate within one job for 20 minutes. The fix passes when, in one run, the old helper hangs at least 20 times and the fixed helper finishes at least 10,000 starts with no hang and no error. At the old rate of 0.51%, 10,000 starts without a hang have a chance of about 1 in 10^22.
- **Choice, every start counts:** At the 20-minute mark the job stops starting helpers. It then waits for each helper it already started, until that helper exits or is still running 90 seconds after the job sent its last line or closed its stdin. The second case is a hang. A helper that does not reach its barrier within 90 seconds counts as failed and gets the same treatment. The job prints the last line the helper wrote, kills it, and awaits its exit before it uses the helper's files or lock again. A killed helper never counts as finished. The run passes only when every start is counted as finished, hung or failed, and none is left over.
- **Choice, failing barriers:** The same job starts the fixed helper 20 times with a wrong line and 20 times with stdin closed, at each barrier below. It waits for the barrier's event first, then sends the failure. Every helper must then exit by itself, under the same 90-second rule. The exit code does not matter here.
  - `waiting`, `lease`, `install`, `race` and `replaced`, at their one barrier
  - `disputed` at `before-replace`
  - `disputed` at `after-replace`, after a normal `go` at `before-replace`
- **Choice, time limit:** The job has a hard limit of 30 minutes (`timeout-minutes: 30`). A hang of the fixed helper fails the run after the totals are printed.
- **Rejected:** Relying on the pull request's normal CI, because one green run proves nothing about a hang this rare. Adding the repeat to the test suite, because it takes 20 minutes and the CI workflow on main is out of scope.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent (the brief asks for the probe's repeat and its counts)

If the fixed helper hangs once, the builder stops and reports it, whatever the old helper did. If the old helper hangs fewer than 20 times, or a start is not accounted for, the run decides nothing and is reported that way. The limits are those of the first probe: one job at a time on one `windows-latest` runner, at most 30 minutes each, `contents: read`, no secrets and no memory dumps. The builder may use at most three runs, then stops and reports.

The probe code is not on this branch, by the owner's rule. Commit `4d81249a` holds the driver, the marked helper and the workflow of run 4.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Which helpers to fix | `export_process.dart` only | Also `decision_process.dart` | low | no | agent |
| S2 | No guard, retry or forced exit | Remove the cause | `exit()` after the close | low | no | user |
| D1 | How the helper reads its release line | `stdin.readLineSync()`, no subscription | `exit()`, closing stdin from the test, an SDK update | low | no | agent |
| D2 | How CI shows the fix | Old and fixed helper side by side, run 4's repeat | Normal CI only, a permanent repeat | low | no | agent |

## Assumptions

- **A1:** The hang is the Dart VM fault in dart-lang/sdk#65207. Not checked because no run used a VM with that fix. Depends on it: none.
- **A2:** GitHub still serves commit `4d81249a` after its branch is deleted. Not checked for the day the builder needs it. Depends on it: D2. If the commit is gone, the builder writes the repeat again from "Evidence" and D2.

## Carried constraints

- **C1:** The helper must not open a subscription on stdin, because cancelling it on Windows can leave the process alive after `main` has finished. Kind: invariant. Destination: doc comment: packages/assetweave_core/test/fixtures/export_process.dart `barrier`

## Diagrams (FULL)

T3 and T4, `waiting` mode after the fix:

```mermaid
sequenceDiagram
  participant T as Test
  participant H as Helper, main isolate
  participant D as Helper, I/O isolate
  T->>H: start
  H->>T: waiting
  Note over H: readLineSync blocks
  T->>H: go
  H->>D: export commands, one at a time
  D->>H: replies
  H->>T: JSON result
  Note over H: core.close, main ends, nothing left open
  H->>T: exit code 0
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Child stdin pipe | The test writes. The isolate at the barrier reads. | One helper process | None | The pipe |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Barrier read | A wrong line or a closed stdin makes the barrier throw, and the helper exits | None needed | Not retried | The test, from the exit code, the result or stderr |
| Test process | It dies while the helper waits, so the pipe closes and the barrier throws | None needed | Not retried | Nobody needs to |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Release lines | One per barrier: two in `disputed` mode, one per installed file in `install` mode | Not applicable | The test's existing five-minute hang guard | Not applicable |

## Flow & State Gaps (FULL)

- **`go` arrives before the helper reads:** the line waits in the pipe, as it does today.
- **Two barriers in one helper (`disputed`):** each call reads one line.
- **The test kills a helper at a barrier:** the blocked read ends with the process, as it does today in `clear` mode.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| Synchronous read in `barrier` | yes | It removes the only proven cause | A hang of the fixed helper in D2's run |
| Forced exit, retry or longer guard | no | Each would hide a later hang | None expected |
| Permanent repeat in CI | no | It costs 20 minutes on every pull request for one small helper | The hang coming back after the fix |

## Risks / Trade-offs

- [A later edit brings back a stdin subscription] → The comment on `barrier` (C1) gives the reason and the SDK issue.
- [`decision_process.dart` could still hang at a rate too low to see] → With 0 hangs in 22,437 starts, a rate above about 1 in 7,500 is unlikely for the native build. The report to the owner names it.

## ADRs

- **In force, constraining this change:** none
- **To record during apply:** none