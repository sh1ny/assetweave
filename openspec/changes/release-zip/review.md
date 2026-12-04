# Review

## Metadata

- **Round:** 3
- **Prior round:** Round 2 returned APPROVE_WITH_CHANGES with no Critical findings, 4 Moderate findings and 5 Suggestions. It set 4 Required Changes, and `CHANGES_APPLIED` was `no`.
- **Reviewer:** fresh-context subagent (Claude Agent SDK, claude-opus-5-5)
- **Reviewed:** `openspec/changes/release-zip/{design.md,review.md}` and `openspec/schemas/specwright/templates/review.md`.
  - Source: `apps/assetweave_app/windows/runner/main.cpp`, `apps/assetweave_app/lib/main.dart`, `apps/assetweave_app/lib/src/windows_window.dart`, `apps/assetweave_mcp/bin/assetweave_mcp.dart`, `apps/assetweave_mcp/lib/src/transport.dart`, `tool/test/windows_tools_test.dart`, `pubspec.yaml`, `packages/assetweave_core/pubspec.yaml`. I also ran a `DESIGN.md` search for the library-resolution order (§9.2, 923–928).
- **External citations:** I couldn't open the A3 links because this session has no web access. I've relied on the owner's statement that they pin the authoritative Dart 3.14.0 sources. I've also accepted the owner's baseline `dart build cli` and `llvm-objdump -p` result recorded in A1: no VC++ imports in the MCP executable, and only `KERNEL32.dll` in `sqlite3.dll`.
- **Writing skills:** The restricted file tools refused both `C:/Users/bgshi/.codex/skills/unslop/SKILL.md` and `C:/Users/bgshi/.claude/skills/ce-noslop/SKILL.md` as outside the working directory, so I couldn't apply them.
- **Status of the round-2 Required Changes:**
  - **RC1 (smoke exit status and teardown ownership): applied.**
    - D2 now says not to register `WorkbenchWindow`'s close listener in smoke mode, to keep prevent-close set, and to ignore close requests. Only the smoke entry tears down.
    - That matters because today `WorkbenchWindow.configure` registers the listener at `windows_window.dart:18`, and on close the listener calls `windowManager.destroy()` (`windows_window.dart:49-63`).
    - D2 says `main.cpp` returns 13 when a smoke invocation reaches the end of the message loop, and the verifier decodes 10, 11, 12 and 13.
    - The ledger row "Runner fallback smoke status" cites `main.cpp:41-42`, which matches: the source returns `EXIT_SUCCESS` there after any loop exit.
    - Teardown now has separate owners. A clean run ends with the Dart `exit` after cleanup. A loop exit without a result gives 13. For a hung process, the verifier kills it, awaits exit, and then removes the private temp root (State & ownership; Failure & visibility).
  - **RC2 (MCP loader and module origin): applied.**
    - A3 cites `NativeAssets::DlopenRelative` and `Utils::LoadDynamicLibrary` at tag `3.14.0`. It names `LOAD_WITH_ALTERED_SEARCH_PATH` and says dependencies are searched in the DLL's own directory, not the executable directory.
    - D3 starts the extracted MCP in stdio mode with its own library and the restricted environment. It fails on the library-open error and waits for `AssetWeave MCP ready on stdio.`.
    - That order holds in the source: the error line (`assetweave_mcp.dart:54`) is always written before the ready line (`:59`) on the same stream. The ready line is printed even when the open fails, so the error check has to come first, and D3 puts it first.
    - D3 then requires `sqlite3.dll` to load from `mcp/lib` and every loaded VC++ module to load from `mcp/bin`. After that it closes stdin and awaits exit under the hang guard. With `--library` it ignores `ASSETWEAVE_DATA_DIR` (DESIGN §9.2), so the seeded catalog isn't touched.
    - With A1's import lists, the M1 check fails closed: if a VC++ module were loaded from System32, the check would fail.
  - **RC3 (retained Windows variables): applied.** In Flow & state gaps, the third bullet now copies `SystemRoot`, `windir` and `SystemDrive` into the child environment.
  - **RC4 (seeder ownership and package): applied.**
    - The seeder is a helper under `packages/assetweave_core/tool/`, started with `dart run` as its own child process. That package is a workspace member with `resolution: workspace` and can import the core.
    - `tool/release.dart` keeps `dart:`-only imports. The cited fixture range `windows_tools_test.dart:70-131` matches the test that copies `release.dart` alone.
    - State & ownership says the core-package seeder creates the seeded catalog and the verifier compares it before and after the checks.
- **Standing-rule checks:**
  - The rendered-ready condition is unchanged from round 2: frame deferred, released after the workbench's post-frame callback, then awaiting the rasterized frame.
  - Nothing asserts on elapsed time or uses a sleep.
  - The hang path uses an injected expiry event against a real blocked child.
  - The verifier kills a hung child and awaits exit before cleanup.
  - Failing checks are not retried.
  - Each child gets its own cwd, temp and environment.
  - The 10-minute hang guard covers every verification subprocess, inside a 12-minute step and a 45-minute job.

## Findings

### Critical (blocking)

None.

### Moderate

None.

### Suggestions

1. **D3's copy rule for `mcp/lib` contradicts A3.**
   - D3 copies the VC++ imports of the PE DLLs in `mcp/lib` into `mcp/bin`. Under `LOAD_WITH_ALTERED_SEARCH_PATH`, a dependency of `mcp/lib/sqlite3.dll` is resolved from `mcp/lib` (or from modules already loaded), not from `mcp/bin`.
   - The loaded-module check would still fail such a build in CI, so nothing passes silently. The copy step just does no good for those DLLs.
   - Proposed fix: say that a VC++ import from any DLL in `mcp/lib` fails assembly and names the DLL, and limit the `mcp/bin` copy to the executable's own imports.
2. **Name how the module enumeration works.**
   - `tool/release.dart` stays `dart:`-only, so the enumeration will either use `dart:ffi` (`EnumProcessModulesEx` and `GetModuleFileNameExW`) or call `Get-Process -Id <pid>` `.Modules` in a child process.
   - Choose one and say that it runs under the shared hang guard.
3. **Clarify the "Retry safe? Yes" column.** In Failure & visibility, "Yes, in new scratch" for the smoke child could be read as allowing CI reruns. Add "(a fresh invocation after a fix; never an automatic CI retry)" so it matches Flow & state gaps.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. Done (round 2, RC1): smoke-mode close handling, runner fallback 13, the decoded code 13, and the ledger row. See D2 and the mechanism ledger.
2. Done (round 2, RC2): A3 Dart 3.14.0 loader citation, plus the stdio MCP module-origin probe in D3.
3. Done (round 2, RC3): `SystemRoot`, `windir` and `SystemDrive` are copied into the child environment. See Flow & state gaps.
4. Done (round 2, RC4): a seeder under `packages/assetweave_core/tool/` run with `dart run`, a `dart:`-only `release.dart`, and the State & ownership row.

CHANGES_APPLIED: yes

## Rebuttals

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Mywic2NvcGVfcm91bmQiOjMsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IkRvY3VtZW50IHJlYWR5LWZyYW1lIGdhdGluZywgZGlyZWN0IHNtb2tlIGV4aXQgYW5kIGNsZWFudXAsIGFwcC1sb2NhbCBpbXBvcnQgc2VhcmNoLCBpc29sYXRlZCB2ZXJpZmllciBwcm9jZXNzIGlucHV0cywgaW5qZWN0ZWQgdGltZW91dCBjb3ZlcmFnZSwgTUNQIHJlbmFtZSwgYW5kIHJhdyBaSVAgdXBsb2FkLiJ9LHsicm91bmQiOjMsInJlcGFpcnMiOiJOYW1lIHRoZSBzbW9rZSBydW5uZXIgZmFsbGJhY2sgcmVzdWx0LCBhdWRpdCBhY3R1YWwgTUNQIGxvYWRlZCBtb2R1bGUgcGF0aHMsIHByZXNlcnZlIFdpbmRvd3Mgc3lzdGVtIGVudmlyb25tZW50IGtleXMsIGFuZCBnaXZlIHRoZSBjb3JlIHNlZWRlciBvd25lcnNoaXAgb2YgdGhlIGNvbmZpZ3VyZWQgY2F0YWxvZy4ifV19 -->

## Review progress

- Validated round: 3 (scope round 3)
- Repairs before round 2: "Document ready-frame gating, direct smoke exit and cleanup, app-local import search, isolated verifier process inputs, injected timeout coverage, MCP rename, and raw ZIP upload."
- Repairs before round 3: "Name the smoke runner fallback result, audit actual MCP loaded module paths, preserve Windows system environment keys, and give the core seeder ownership of the configured catalog."
