# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The build script, Windows job, app runner, and MCP console each own part of the release check. |
| T2 State | Yes | Each invocation creates a release archive or a temporary verification workspace. |
| T3 Concurrency | Yes | The verifier waits for child processes. The app smoke run waits for a library isolate and a Flutter frame. |
| T4 Boundaries | Yes | The zip layout, subprocess flags, and artifact are contracts outside the Dart workspace. |
| T5 Volume | No | The release contains SDK build outputs and notices, not library or project data. |
| T6 Risk | Yes | Release binaries must come from the current build. Neither automated check may open a user's library. |

TIER: FULL

## Context

- `tool/release.dart:11-37` selects the app and MCP build outputs, in that order. `tool/release.dart:47-64` deletes old or failed output for the target it runs. The previous Windows job logged `build\windows\x64\runner\Release\AssetWeave.exe` on the pinned Flutter release ([PR #9 build log](https://github.com/sh1ny/assetweave/actions/runs/47373839629/job/145183574166)).
- `apps/assetweave_app/windows/CMakeLists.txt:75-108` installs the app, Flutter DLL, plugin and native libraries, and assets. `apps/assetweave_app/windows/runner/main.cpp:20-25` forwards Windows command-line arguments to Dart. The Dart entry point currently takes no arguments (`apps/assetweave_app/lib/main.dart:10-16`).
- `apps/assetweave_app/lib/src/catalog_session.dart:77-117` opens and reads the library and sets `CatalogState.ready`. `apps/assetweave_app/lib/src/catalog_session.dart:408-416` awaits pending work and closes the host. `apps/assetweave_app/lib/src/core_host.dart:228-241` waits for isolate exit on close and accepts an explicit library reference on open.
- `apps/assetweave_mcp/bin/assetweave_mcp.dart:26-39` dispatches `--self-test` and returns nonzero on failure. `apps/assetweave_mcp/lib/src/self_test.dart:7-24` uses a temporary library and closes it before deletion.
- `.github/workflows/windows.yml:56-67` builds the targets and checks the compiled console. `apps/assetweave_mcp/test/console_test.dart:12-24` already verifies compiled help outside the checkout when CI supplies the native executable. `tool/check_clean_machine.ps1:25-49` checks console help and waits for the user to close the desktop app. Keep the script for manual use.

## Decisions

### D1: Build and verify the same ZIP

- **Choice:** Keep the existing Dart build command. Stage the installed desktop DLLs, executable, and assets. Copy the MCP bundle and rename only `bin/assetweave_mcp.exe` to `bin/assetweave-mcp.exe`. Keep `bin/` and `lib/` as siblings; the extracted MCP self-test checks native-asset lookup after the rename. Use Windows `tar.exe` to write the ZIP with a single root named for the version in the root `pubspec.yaml`. Use `--verify` to extract it with PowerShell `Expand-Archive` and check both executables. Upload the ZIP as a single file with [`actions/upload-artifact` v7.0.2](https://github.com/actions/upload-artifact/releases/tag/v7.0.2), pinned to its commit SHA, using `archive: false`.
- **Rejected:** Upload the separate build directories. That would not prove the directory structure or the copy the user downloads.
- **Reversal cost:** medium for the archive contract; low for tool selection.
- **Important:** yes, because the archive is a public layout. ADR-013 and DESIGN §22 already set the layout and the owner requested verification of the uploaded ZIP.
- **Chosen by:** user

### D2: Gate the desktop smoke test on a rendered, ready workbench

- **Choice:** In `--smoke` mode open a unique temporary library through `CatalogSession` and `IsolateCoreHost` with an explicit `LibraryRef`. Decide on the first completed `open()` call: any state other than `ready`, or a nonempty new library, fails. Inject a no-op poll scheduler so this one-shot check never retries. Render the same `AssetWeaveApp`. Defer the first frame before configuring the window; release it after a post-frame callback from the mounted workbench, then await the first rasterized frame. Capture `FlutterError.onError` and `PlatformDispatcher.onError` through teardown and fail rendering if either reports an error. In smoke mode, do not register `WorkbenchWindow`'s close listener. Keep prevent-close set and ignore close requests; only the smoke entry tears down. After awaiting `CatalogSession.close()` and removing the temporary library, call `dart:io` `exit(code)`. The runner (`main.cpp`) returns 13 if the smoke invocation reaches the end of the message loop; only direct Dart exit after successful teardown yields zero. The verifier decodes nonzero open (10), render (11), cleanup (12), and runner-without-result (13) failures. Cleanup failure takes precedence. The lifecycle helper returns the status; only the real entry point exits. Normal startup is unchanged.
- **Rejected:** Close the app after a delay or treat window creation or normal process exit as proof of a ready workbench. Neither proves the library loaded or the workbench rendered.
- **Reversal cost:** low.
- **Important:** yes, because it adds an executable flag and a CI gate.
- **Chosen by:** user (item 320, choice B and explicit approval of the Dart exit path)

### D3: Check native dependencies and retain distribution notices

- **Choice:** Install x64 MSVC redistributable DLLs into the desktop release output via CMake, not from `System32`. Inspect and log `llvm-objdump -p` imports for all packaged PE executables and DLLs during verification. For each import, require a file at the applicable bundle path, a Windows system DLL or API-set contract, or the corresponding app-local x64 redistributable. During assembly inspect the MCP executable and the PE DLLs in `mcp/lib`. Copy the MCP executable's transitive Visual C++ runtime dependencies into `mcp/bin` from the CMake-installed redistributable set. Reject any DLL in `mcp/lib` that imports a Visual C++ redistributable and name the importing DLL in the error. During verification start the extracted MCP in stdio mode with its own scratch library and the restricted environment. Fail on the library-open error; wait for `AssetWeave MCP ready on stdio.` on stderr, which follows the open attempt (`apps/assetweave_mcp/bin/assetweave_mcp.dart:47-60`). Enumerate the child's loaded modules while it waits on stdio. Require its `sqlite3.dll` to load from `mcp/lib` and every loaded VC++ redistributable to load from `mcp/bin`. Close stdin and await exit under the verification hang guard. This proves module origins that `--self-test` alone cannot distinguish on a runner with global redistributables. Keep the Windows Sandbox run for clean-machine compatibility.
- **Tools and notices:** Use the [runner image's LLVM](https://github.com/actions/runner-images/blob/main/images/windows/Windows2025-Readme.md) in CI and LLVM on PATH for a contributor build and verification; fail with the missing command named if unavailable. Keep Flutter's generated asset notices. Write the top-level notice file from the Dart SDK license and license files of the MCP production dependency graph resolved by Pub; list the provenance of the app-local Visual C++ and native SQLite files.
- **Rejected:** Assume CI's globally installed DLLs suffice or keep a hand-maintained dependency license list. Both let native or Pub dependency changes pass without the ZIP carrying what it needs.
- **Reversal cost:** low.
- **Important:** yes, because runtime placement determines whether the archive works on a clean machine.
- **Chosen by:** user (item 320, explicit approval of the import audit and app-local runtime placement; later approved refusing Visual C++ imports in `mcp/lib`)

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Ship and verify the M1 ZIP | Portable ZIP, CI checks, manual Sandbox | Installer or GitHub Releases | medium | yes | user |
| D1 | Build and verify the same ZIP | Build, stage, write, then extract the archive to verify | Upload separate build outputs | medium for layout, low for tools | yes | user |
| D2 | Gate desktop smoke on a ready workbench frame | Temporary library, rasterized frame, awaited teardown | Delay, startup, or blind process exit | low | yes | user |
| D3 | Native dependencies and notices | Compiler redistributables beside each executable, reject Visual C++ imports in `mcp/lib`, audit packaged PE imports and record licenses | Host-installed DLLs and a static dependency list | low | yes | user |

## Assumptions

- **A1:** Checked the baseline `dart build cli` output with `llvm-objdump -p`. The Dart 3.14 MCP executable imports no app-local Visual C++ redistributable DLLs; its `mcp/lib/sqlite3.dll` imports only `KERNEL32.dll`. D3 repeats the check for every build. The current SQLite asset therefore does not depend on resolving a VC++ import from `mcp/bin`.
- **A2:** `dart pub deps --json` from the pinned SDK emitted `directDependencies` for `assetweave_mcp` and `assetweave_core`. Check the package config and every selected license file after resolving the pinned workspace, before packaging notices.
- **A3:** [Dart 3.14's `NativeAssets::DlopenRelative`](https://github.com/dart-lang/sdk/blob/3.14.0/runtime/bin/native_assets_api_impl.cc#L96-L127) requests a DLL-load-directory search. [`Utils::LoadDynamicLibrary`](https://github.com/dart-lang/sdk/blob/3.14.0/runtime/platform/utils.cc#L341-L361) calls `LoadLibraryExW` with `LOAD_WITH_ALTERED_SEARCH_PATH` for that request. Per [Windows DLL search order](https://learn.microsoft.com/en-us/windows/win32/dlls/dynamic-link-library-search-order#alternate-search-order-for-unpackaged-apps), this searches the DLL's own directory instead of the executable directory for unresolved dependencies. Do not assume a future SQLite binary can resolve an added VC++ import from `mcp/bin`; the loaded-module check rejects a fallback to System32. The pinned asset's import list in A1 resolves this for M1.

## Carried constraints

- **C1:** Do not flatten the MCP `bin/` and `lib/` layout or move the app's DLLs away from its executable. Kind: invariant. Destination: spec: specs/runtime-workspace/spec.md → Requirement: Build the portable Windows release.
- **C2:** Upload only the ZIP validated from outside the bundle. Kind: invariant. Destination: spec: specs/runtime-workspace/spec.md → Requirement: Verify the distributed executables on every Windows CI build.
- **C3:** The desktop smoke test never uses the configured library. Its exit depends on library readiness, a rasterized workbench frame, and cleanup, not wall-clock timing. Kind: invariant. Destination: spec: specs/runtime-workspace/spec.md → Requirement: Run an isolated desktop smoke test.
- **C4:** Use `dart build cli` for the MCP console and its native assets. Kind: rejected alternative. Destination: doc comment: tool/release.dart builder for the MCP bundle.
- **C5:** A Windows Sandbox run needs a person and is not required on each CI build. Kind: deliberate gap. Destination: spec: specs/runtime-workspace/spec.md → Requirement: Explain how to run an unsigned build.
- **C6:** Reject Visual C++ imports in `mcp/lib`; put the MCP executable's Visual C++ dependencies in `mcp/bin` (A3). Kind: invariant. Destination: spec: specs/runtime-workspace/spec.md → Requirement: Build the portable Windows release.

## Diagrams

T1, build components:

```mermaid
flowchart LR
  Flutter --> Desktop
  Dart --> MCP
  Desktop --> ZIP
  MCP --> ZIP
  ZIP --> Verifier --> Artifact
```

T2, archive lifetime:

```mermaid
stateDiagram-v2
  [*] --> Building
  Building --> Staging: both builds exit zero
  Staging --> Complete: ZIP write succeeds
  Complete --> Uploaded: extracted checks pass
  Building --> Failed: build error
  Staging --> Failed: input or archive error
  Complete --> Failed: layout or smoke error
```

T3, desktop smoke ordering:

```mermaid
sequenceDiagram
  participant Verify as Verifier
  participant App as Extracted app
  participant Catalog as Library isolate
  Verify->>App: Start --smoke in scratch cwd
  App->>Catalog: Open temporary library
  Catalog-->>App: Catalog ready
  App->>App: Rasterize workbench frame
  App->>Catalog: Close and await exit
  App->>App: Delete smoke library
  App-->>Verify: Exit status
```

T4, filesystem boundaries:

```mermaid
flowchart LR
  Outputs[SDK build outputs] --> Staging[Versioned staging folder]
  Staging --> ZIP[Release ZIP]
  ZIP --> Extracted[Fresh extraction folder]
  Scratch[Separate process cwd and temp root] --> Tests[Packaged smoke commands]
  Extracted --> Tests
```

## State & ownership

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Desktop build output; MCP bundle | Each SDK build, in sequence | Checkout build | Existing per-target cleanup before build and after failure | Current build directory for each target |
| Versioned staging folder and incomplete archive | Release builder | One invocation | Remove on exit or failure; do not upload incomplete ZIP | Fresh staging from current build outputs |
| Final ZIP | Release builder | Checkout build | Clear the same-version output before starting, publish after archive write completes | `build/release/AssetWeave-<version>-windows-x64.zip` |
| Extracted files and scratch cwd | Verifier | One verification | Remove after children exit, including after a failure | Input ZIP; scratch data is disposable |
| Seeded configured catalog | Core package seeder creates it; verifier compares its files before and after the checks | One verification | Remove after children exit | Scratch catalog with one project, separate from both smoke libraries |
| Temporary smoke libraries | Each smoke child, through its normal core owner | One smoke invocation | Close and delete in the child. After a killed process exits, the verifier removes its private temp root. | Each temporary library, never the default profile |

## Failure & visibility

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Native build | SDK exits nonzero; failed target and final ZIP are absent | Run build after fixing cause | Yes, serially | Contributor or Windows job sees the SDK output |
| Assembly | A required file, archive process, or disk write fails; an `mcp/lib` DLL imports Visual C++; the CMake output lacks an MCP executable dependency; or `llvm-objdump` is unavailable | No final ZIP; remove staging | Yes, serially | Build exits nonzero and names the input, step, or importing DLL |
| Extraction and import check | Archive cannot unpack, layout is incomplete, or a required VC++ import is missing | Do not upload; remove scratch | Yes | Verifier reports the missing input or failed tool |
| Smoke child | Library open, rendering, native load, cleanup, or MCP module origin check fails: SQLite did not load from `mcp/lib` or a Visual C++ module loaded from outside `mcp/bin` | Fail verification. If the child hangs, the verifier kills it and awaits exit before deleting scratch. | Yes, in new scratch after a fix; no automatic CI retry | Verifier reports the failed stage, native exit status, or unexpected module path |

## Resource bounds

| Queue / buffer / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| File copies and archive I/O | Only files from current build outputs or resolved notices; stream copies and compression | Disk exhaustion fails build; no final ZIP | Windows job deadline covers native builds and archiving | Disk grows with bundle size; do not load AOT binaries or archive bytes into memory |
| Verification children | Smoke checks run one at a time; the MCP module probe runs only while its target waits on stdio | Start the next check only on success | One ten-minute verification hang guard shared by all verification subprocesses, including extraction and import inspection. The verify step has 12 minutes and the Windows job has 45 minutes. No elapsed-time correctness assertion or sleep. | Same number of children |
| Test data | One fresh temp library per child | No access to existing libraries | Same hang guard | No input-size scaling |

## Flow & state gaps

- Build and verify are sequential. A local checkout does not support simultaneous release commands: the SDKs already share build directories. CI runs in a separate checkout per job.
- Incomplete ZIP writes use a private temporary path next to the final one. A stale release of the same version cannot suit a failed rebuild; the next invocation cleans the destination before building. Other versions are left alone.
- Verification owns a new extraction directory and a separate working directory. Launch each packaged child with no inherited environment. Copy `SystemRoot`, `windir`, and `SystemDrive` from the verifier. Set `PATH` to Windows system directories only, `APPDATA`, `LOCALAPPDATA`, and `USERPROFILE` to private scratch, and `TMP` and `TEMP` to that child's empty scratch. Seed a separate configured catalog by running a helper under `packages/assetweave_core/tool/` with `dart run` as a child process. The helper uses the core; `tool/release.dart` keeps only `dart:` imports so the standalone failure fixture (`tool/test/windows_tools_test.dart:70-131`) still works. Point `ASSETWEAVE_DATA_DIR` to the seeded catalog. Verify its files and contents have not changed and both temporary roots are empty after the successful checks. Use a separate library for the MCP module probe. Do not retry a failing check to get green.
- Test the smoke lifecycle with an injected host and renderer: library open failure, a render error, close failure, and cleanup-before-success. Test the verifier's hang path with an injected expiry event after an actual blocked child reports it has started. Assert it fails with the child named and that the child has exited before removing scratch. The real extracted smoke runs exercise both packaged binaries in CI.

## Mechanism ledger

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Fresh staging and atomic final rename | Yes | A failing compressor could otherwise leave a release-looking ZIP | None |
| Wait for catalog and a rasterized workbench frame | Yes | Library readiness and the mounted tree must precede the engine's first submitted frame; a successful window create cannot prove either | None |
| Explicit smoke exit after cleanup | Yes | Closing the ordinary runner window does not report a verification result. Direct Dart exit propagates the actual check result. | None |
| Runner fallback smoke status | Yes | `apps/assetweave_app/windows/runner/main.cpp:45` returns 13 if the message loop ends without a Dart smoke exit | None |
| Scratch environment and seeded catalog comparison | Yes | The program could otherwise load the SDK from PATH or open the configured profile without the verifier noticing | None |
| PE imports and loaded MCP modules | Yes | A Windows runner with global VC++ DLLs can pass a launch with an incomplete ZIP. Windows PowerShell `Get-Process -Module` reports the loaded paths under the shared hang guard. | None |
| Kill and await child on hang | Yes | Otherwise a child can outlive verification and hold the temp library open | None |
| Reinstall runtimes on clean machines, retry checks, or publish releases | No | These do not prove the unsigned ZIP works as distributed | A later distribution decision |

## Risks / trade-offs

- A developer runner can mask missing app-local DLLs. Check staged imports and required paths even when both processes can launch. Use Windows Sandbox as the clean-machine gate before distributing a release candidate.
- The isolated smoke mode checks readiness and rendering. It does not replace the interactive M1 check that Claude Code writes a project and the desktop displays it.

## ADRs

- **In force:** ADR-013 specifies the unsigned portable ZIP; ADR-022 pins `material_ui` and the window plugin API. DESIGN §22–23 define the release checks.
- **To record during apply:** none. Correct §22 to record the observed Flutter 3.50 output path and leave M2's Repair agent setup out of the M1 first-run instructions.
