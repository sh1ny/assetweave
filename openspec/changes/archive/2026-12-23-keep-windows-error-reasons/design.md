# Design

Short names for the files cited below:

- `probe`: `packages/assetweave_core/lib/src/windows_library_probe.dart`
- `paths`: `packages/assetweave_core/lib/src/game_project_paths.dart`
- `export_fs`: `packages/assetweave_core/lib/src/export/windows_export_fs.dart`
- `export_disk`: `packages/assetweave_core/lib/src/export/export_disk.dart`
- `content_fs`: `packages/assetweave_core/lib/src/content/windows_content_fs.dart`
- `content_store`: `packages/assetweave_core/lib/src/content/content_store.dart`
- `config_win`: `packages/assetweave_core/lib/src/agent_config/windows_config_file.dart`
- `config_file`: `packages/assetweave_core/lib/src/agent_config/config_file.dart`
- `media_save`: `apps/assetweave_app/lib/src/media/media_save.dart`

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components (new component, or 3+ with directed relationships) | No | One function moves between two files of the same package. No component is added. |
| T2 State (persistent state, caches, 3+ state machine) | No | Nothing new is stored. |
| T3 Concurrency (background work, workers/isolates, async, retries) | Yes | A lost reason leads to one more open or one more delete call, and another program can act in between. |
| T4 Boundaries (data format, migration, shared interface, IPC, external) | Yes | `openWithReason` joins the export list of `assetweave_core`, because the app needs it. |
| T5 Volume (grows without a fixed bound) | No | One additional open or disposition attempt, or one existence check with its existing bounded fallback. |
| T6 Risk (security, money, data loss, unrecoverable user data) | Yes | The code deletes folders in the game project and publishes agent configs. |

TIER: FULL

## Context

The app uses `win32` 6.4.0 (`pubspec.lock:688-695`), which calls Windows and then reads the error code in a second native call (A3). The Dart VM can clear the code in between. The result is a failed value with `ERROR_SUCCESS` as its error. PR 39 measured this in 409 of 96,313 opens and recorded it in the message of commit `43ad65c`. Main already treats that pair as "the reason was lost" in three places: `paths:269-275`, `export_fs:433-438` and `probe:406-418`.

A lost reason matters only where code reads the error. A place that checks only whether the call worked behaves the same with or without it.

Main has two ways to deal with a lost reason, and this change reuses both:

- **Open once more.** `openWithReason` repeats a failed open that has no reason (`paths:269-275`). Its only caller is the `project.godot` read (`paths:283-293`).
- **Look at the state.** `windowsEntryAttributes` answers whether an entry exists. It recovers from its own lost reason through Dart's link query, and an unknown failure stays an error (`probe:397-424`).

### Places checked

The search covered every `win32` call, every `.error`, every `ERROR_` constant, every `osError` and every direct `kernel32.dll`, `advapi32.dll` and `CldApi.dll` binding in the Dart code, plus the C++ runner, the tools and the PowerShell scripts.

| # | Place | Decision | Why |
|---|---|---|---|
| 1 | `media_save` `_lookup` (`:282-299`) | **Fix** (D1) | A lost "not found" throws "Couldn't use the destination". Every save to a new name passes here twice (`:109`, `:127`). |
| 2 | `content_fs` `_readContent` (`:96-107`), read by the published-manifest search (`content_store:287-293`) | **Fix** (D1) | Not in the brief. A lost "not found" for a missing manifest is rethrown. The search then fails for every artwork folder instead of skipping one (`content_store:297-298`). |
| 3 | `export_fs` `_PinnedEntry.delete` (`:386-396`) | **Fix** (D2) | A lost "not empty" throws after the game file was replaced (`export_disk:356-361`), and the export is recorded as failed (`export_service.dart:779-786`). |
| 4 | `export_fs` `_mkdir` (`:501-505`) | **Fix** (D3) | A lost "already exists" stops the export. It needs another program to create the folder between the open at `:163` and the create at `:166`. |
| 5 | `config_win` `_publish` (`:235-244`) | **Fix** (D4) | A lost "already exists" tells the user to check that the file is writable. The real cause is that another program created it. |
| 6 | `export_fs` `_open` (`:427-441`) | Leave | In the brief, but main already handles it. A failure without a reason counts as "absent" only after `windowsEntryAttributes` confirms it (`:433-438`). All other reasons end in the same exception, and no caller reads its code. |
| 7 | `paths` `_readMarker` (`:283-300`) | Leave | PR 39 fixed it. Only its helper moves. |
| 8 | `probe` `windowsEntryAttributes` (`:397-424`) | Leave | It already recovers a lost reason. |
| 9 | `probe` registry calls (`:63-70`, `:78-88`, `:107-114`, `:127-140`, `:154-163`) | Leave | These functions return their status as the result, so there is no second step. |
| 10 | `probe` `windowsIsCloudPlaceholder` (`:346-357`) | Leave | It reads the returned status, not the last error. |
| 11 | `content_fs` `createContentDirectory` (`:13-21`) | Leave | It checks the state and only passes the reason on. |
| 12 | `content_fs` remove, delete, move, flush, write and the create of a new file | Leave | The code goes into an exception. The only reader is place 2, and that search calls none of them. |
| 13 | `export_fs` `install` (`:51-58`) and `replace` (`:60-79`) | Leave | The callers ignore the code and look at the files on disk (`export_disk:282-287`, `:310-313`). |
| 14 | `export_fs` staging write, flush, rewind and read | Leave | The code goes into an exception that no caller reads. |
| 15 | `config_win` other opens, writes and the stage delete (`:44-54`, `:136-150`, `:194-201`, `:208-215`) | Leave | They check only whether the call worked. |
| 16 | `media_save` `_directoryHandle`, `_finalPath` and the move (`:128-137`, `:207-246`) | Leave | They check only whether the call worked, with one message for every reason. |
| 17 | `windows_capture_reader.dart` (`:29-34`, `:254-263`, `:288-316`, `:332-334`) | Leave | Every failure gives the same result. |
| 18 | `desktop_foreground.dart` (`:29-36`, `:50-60`) | Leave | It checks only the returned values. |
| 19 | `coordination_lock.dart` (`:55-57`, `:172-173`) | Leave | `dart:io` raises these errors, not `win32` (see A1). |
| 20 | C++ runner: `apps/assetweave_app/windows/runner/capture_channel.cpp:272`, `:284`, `:294` and `win32_window.cpp:275-280` in the same folder | Leave | They branch on the status that the call returns, so there is no second step. |
| 21 | `tool/test/fixtures/observe_desktop_contender.ps1:82`, `:96`, `:106`, `:111` | Leave | This test script reads the error through .NET, which saves it as part of the call (`SetLastError = true`, `:41-65`). It does not use `win32`. |
| 22 | `tool/*.dart` | Leave | They call no Windows function and read no error code. |

No screen shows a raw Windows code. The setup pages turn a file error into fixed text (`apps/assetweave_app/lib/src/setup_startup.dart:585-592`), and agent config does the same (`agent_config.dart:388-394`).

## Decisions

### D1: Opens go through `openWithReason`

- **Choice:** Move `openWithReason` from `paths` to `probe`, the package's shared file for Windows helpers, and use it at places 1 and 2. Add it to the names that `assetweave_core.dart` exports from `probe`, so the app can call it. Both opens use `OPEN_EXISTING` and only read, so a second open changes nothing on disk. If another program creates the file between the two opens, the second one finds it. Save then refuses, because a file is there that the user did not agree to replace (`media_save:275-278`). If the file disappears in between, the new name is free, and the move that follows still has no replace flag for a destination the user did not confirm (`media_save:128-136`). A second loss gives today's result.
- **Rejected:** Checking with `windowsEntryAttributes` after a lost reason, as `_open` does. That fits an open whose only useful reason is "not found", but it would add a second pattern for opens where one shared function is enough.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** user (the brief asks for `openWithReason` on opens)

### D2: Delete is tried once more, on the same handle

- **Choice:** When the caller accepts a folder that is not empty and the delete fails without a reason, `_PinnedEntry.delete` calls Windows once more. Everything else stays, including the single call for files.
- **Why a second try is safe:**
  - The call names an open handle, not a path. The caller has already compared that handle's identity with the recorded folder (`export_fs:250-261`), so the second call cannot reach anything else.
  - The handle does not share delete access (`export_fs:253`). Microsoft's `CreateFile` page says no other process can then open the folder for delete or rename. The name and the folder stay the same between the calls.
  - The call only marks the folder for deletion. If the first call had set the mark and still reported failure, setting it again asks for the same result.
  - Windows refuses to mark a folder that holds a file. If a program adds a file in between, the second call reports "not empty" and the folder stays. If a program empties it in between, the second call removes the empty folder, which is what the caller asked for.
  - Any other reason, and a second lost reason, still throws. A real failure stays a failure.
- **Rejected:** Listing the folder after a lost reason and carrying on when it holds something. A folder can hold a file and also fail for another reason, such as a read-only mark. Listing would hide that failure, and the second call reports it.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D3: Create folder checks the state and is never repeated

- **Choice:** Keep the function and add one case. When a shared create fails without a reason, it asks `windowsEntryAttributes` whether an entry is now there. If so, it returns, exactly as it does today for `ERROR_ALREADY_EXISTS`. The function `_mkdir` becomes `createExportDirectory`, so that a test can call it with a create function that drops the reason.
- **Why this is safe:**
  - Nothing is created twice, so it does not matter whether the first call took effect.
  - A create that fails with any reason other than "already exists" still throws, even if a folder is there by then.
  - The open just before found no entry (`export_fs:163-166`). An entry there now means that something created it in between, which is what the lost reason would have said.
  - The caller then opens the entry, refuses links, files and cloud placeholders, and checks its parent before using it (`export_fs:167-176`, `:442-458`). That is the same path as for "already exists" today.
  - The backup folder uses the exclusive form, because it must be new. A lost reason there still stops the export.
- **Rejected:** Calling `createContentDirectory` instead, because it accepts an existing folder after every failure, including one whose reason is known (`content_fs:13-21`). A second create call, because the check answers the question without another change on disk.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D4: Rename checks the state and is never repeated

- **Choice:** When a rename that must not replace fails without a reason, `_publish` asks `windowsEntryAttributes` whether the target exists. If it does, the user gets "The file changed during the edit. Try again." If it does not, the user gets today's general message. A rename that may replace an existing file never reads the reason and stays as it is.
- **Why this is safe:**
  - Every path after a failed rename still throws, so a failure cannot become a success. Only the message can differ.
  - The message is true. The file was absent at the last check (`config_file:198`), so a file there now means it changed, whatever stopped the rename.
  - No second rename runs. A second one could publish into a folder that changed after the last checks (`config_file:198-207`).
  - The clean-up after a failure deletes the staged file through its own handle, as today (`config_file:210-215`, `config_win:204-216`). It cannot touch the other program's file.
  - If the other program removes its file before the check, the user gets the general message, as today.
  - If the check itself fails, its `FileSystemException` reaches the existing handler, which reports that the file could not be read or written (`agent_config.dart:390-394`).
- **Rejected:** A second rename, which would be a second attempt to change the user's config for the sake of a message.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D5: Tests pass in the lost reason

- **Choice:** `originalFileIdentity`, `readContentFile`, `removeBackupDirectory`, `createExportDirectory` and `ConfigFile.publish` each take the Windows function as an optional argument that defaults to the real one. `windowsEntryAttributes` already works this way (`probe:399`), and so does its test. A test passes a function that drops the reason. It works on real files in a temporary folder, with no waiting and no dependence on the race. The tests also cover the limits of each fix: a second lost reason still fails, a known reason such as "access denied" still fails, and the second delete gets the same handle as the first.
- **Rejected:** Testing only `openWithReason` with made-up results, as PR 39 did. That would not notice a call site that forgets to use it.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Which places to fix | Those where a lost reason changes behaviour or misinforms the user | Wrap every Windows call | low | yes | user |
| S2 | No new machinery | Five local fixes | A layer over `win32` | low | no | user |
| D1 | Opens | `openWithReason`, moved to `probe` | State check after a lost reason | low | no | user |
| D2 | Delete | One more call on the same handle | List the folder | low | no | agent |
| D3 | Create folder | Check whether an entry exists, only after a lost reason | Reuse `createContentDirectory`, or a second create | low | no | agent |
| D4 | Rename | Check whether the target exists | A second rename | low | no | agent |
| D5 | Tests | Pass in the Windows function | Test only the helper | low | no | agent |

## Assumptions

- **A1:** `dart:io` reads the Windows error inside its own native code, before Dart code runs again, so `coordination_lock.dart` cannot lose it. Not checked because the Dart VM source is not in this repository. The comment at `probe:408-409` says the same about the link query. Depends on it: none (place 19 stays as it is on main either way).
- **A2:** Windows refuses to mark a folder that is not empty and reports `ERROR_DIR_NOT_EMPTY`. Microsoft's page for the call does not list the code. Main already depends on it (`export_fs:394`). Depends on it: D2, settled by the test in task 2.1.
- **A3:** `win32` 6.4.0 reads the error in a second native call for `CreateFile`, `CreateDirectory` and `SetFileInformationByHandle`. I read this in the package source, which is not in this repository, so the design cannot cite it. Commit `43ad65c` records the same finding for opens. Depends on it: none (each fix acts only on a failure without a reason, and has no effect if that never happens).

## Carried constraints

- **C1:** `openWithReason` is only for opens that change nothing on disk. Kind: invariant. Destination: doc comment: `packages/assetweave_core/lib/src/windows_library_probe.dart` `openWithReason`
- **C2:** The delete may be repeated only for the backup folder, on the handle that is already checked and does not share delete access. Never open the folder again by name, and never list it to guess the reason, which would hide other failures. Kind: invariant. Destination: doc comment: `packages/assetweave_core/lib/src/export/windows_export_fs.dart` `_PinnedEntry.delete`
- **C3:** An exclusive create fails on every failure. A shared create accepts an existing entry only for "already exists" or a lost reason. Kind: invariant. Destination: doc comment: `packages/assetweave_core/lib/src/export/windows_export_fs.dart` `createExportDirectory`
- **C4:** Never repeat the rename. The check after it only chooses the message. Kind: rejected alternative. Destination: doc comment: `packages/assetweave_core/lib/src/agent_config/windows_config_file.dart` `_publish`

## Diagrams (FULL)

T3, what happens after a call fails without a reason:

```mermaid
flowchart TD
  F[Call failed, reason lost] --> K{Which call?}
  K -->|open an existing file| O[Open once more]
  K -->|delete the backup folder| D[Delete once more, same handle]
  K -->|create a shared folder| M{Entry there?}
  K -->|rename without replace| R{Target there?}
  O --> U[Use the second result]
  D --> U
  U -->|reason lost again| G[Today's failure]
  M -->|yes| C[Carry on, caller opens and checks it]
  M -->|no| G
  R -->|yes| X[Fail: the file changed during the edit]
  R -->|no| G
```

T4, who uses the shared helper after the move:

```mermaid
flowchart LR
  probe[windows_library_probe: openWithReason] --> paths[game_project_paths]
  probe --> content[windows_content_fs]
  probe --> barrel[assetweave_core.dart] --> save[app: media_save]
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| None added | n/a | n/a | n/a | The files on disk |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Save original, lookup | Reason lost twice → "Couldn't use the destination" | The user saves again | Yes, read only | The user |
| Capture lookup | Reason lost twice → "Try again when the files are accessible" | The caller tries again | Yes, read only | The user or the agent |
| Backup folder delete after a publication | Reason lost twice → export recorded as failed | Export retry, as today | Yes (D2) | The user, on the slot |
| Backup folder delete during recovery | Reason lost twice → the empty folder stays and recovery goes on (`export_disk:436-459`), as today | None needed | Yes (D2) | Nobody, because the folder is empty or its files are reported as preserved |
| Create folder | The state check fails → export recorded as failed | Export retry, as today | Not repeated | The user, on the slot |
| Config rename | Always fails, with the best message available | The user tries again | Not repeated | The user |

If the app dies between two calls, the result is the same as dying after the first call today. Nothing new is on disk at that point.

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Extra work after a lost reason | One more open or delete, or one existence check with its own single fallback (`probe:406-418`) | Today's failure | None needed | Unchanged, because the bound is per failed call |

## Flow & State Gaps (FULL)

D1 to D4 describe what happens when another program acts between the two steps. Neither path keeps anything for later, so a restart has nothing to resume.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| One more open or delete after a lost reason | Yes | Export reports a failure for a file it did publish, and a valid save is refused | A `win32` or Dart release that returns the error with the result |
| State check after a failed create or rename | Yes | The check exists. Each place needs one extra condition | The same |
| More than one repeat | No | A second loss gives today's result, which is safe | Reports of the general message after this change |
| Shared retry function for all calls | No | Only one call besides the opens is repeated | A third kind of call that is safe to repeat |
| Log entry for a lost reason | No | The operation either succeeds or reports a failure as today | A support case that needs it |

## Risks / Trade-offs

- [The reason might be replaced by another code instead of zero] → PR 39 saw only the zero case, and main checks only for it. Such a code would give today's result.
- [Five functions gain an optional argument] → They default to the real function, and one function on main already does this.
- [The five places are not reproduced failures] → The tests drop the reason on purpose, fail without the fix and pass with it.

## ADRs

- **In force, constraining this change:** ADR-021 (agent configs), ADR-031 (preserve displaced bytes). Neither changes.
- **To record during apply:** none
