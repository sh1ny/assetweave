# Review

## Metadata

- **Round:** 5 (owner checkpoint on the amended FULL design, item 320)
- **Prior round:** Round 4 returned APPROVE_WITH_CHANGES with 1 Moderate finding (Failure & visibility left out the assembly and module-origin failures) and 4 Suggestions. The owner chose `scoped-pass` and allowed documentation-only repairs.
- **Reviewer:** fresh-context subagent (Claude Agent SDK, claude-opus-5-5)
- **Reviewed:**
  - Artifacts: `openspec/changes/release-zip/{proposal.md,design.md,review.md,specs/runtime-workspace/spec.md,tasks.md}` and `openspec/schemas/specwright/templates/review.md`.
  - Source: `tool/release.dart` (whole file), `tool/test/release_zip_test.dart` (test names), `tool/test/windows_tools_test.dart` (test names), `apps/assetweave_app/test/desktop_smoke_test.dart` (test names), `apps/assetweave_app/windows/CMakeLists.txt:70-114`, `apps/assetweave_app/windows/runner/main.cpp`, `apps/assetweave_mcp/bin/assetweave_mcp.dart`, `.github/workflows/windows.yml` (timeouts, release steps, upload action), and `packages/assetweave_core/tool/seed_release_catalog.dart` (exists).
- **External citations:** I have no web tool, so I didn't open the A3 links (Dart 3.14.0 `native_assets_api_impl.cc` and `utils.cc`, and Microsoft's DLL search order page) or the CI run and artifact. I took them as recorded.
  - A3's reading matches the documented alternate search order. With `LOAD_WITH_ALTERED_SEARCH_PATH` and an absolute path, an unresolved import is looked up in the loading DLL's own folder, not the executable's.
  - The only other way such an import resolves is a module with the same name that is already loaded. The executable would load one only if it imported a VC++ DLL itself, and A1 says it imports none.
- **Writing skills:** The restricted file tools refused `C:/Users/bgshi/.codex/skills/unslop/SKILL.md` and `C:/Users/bgshi/.claude/skills/ce-noslop/SKILL.md` because both are outside the working directory. I couldn't apply either skill.
- **Round-4 findings:**
  - **Moderate 1 is fixed.**
    - The Assembly row of Failure & visibility now lists the `mcp/lib` VC++ import, a missing CMake dependency, and a missing `llvm-objdump`. Its "Who finds out" cell names the importing DLL.
    - The Smoke child row now covers module origin and reports the unexpected module path.
  - **Suggestion 1 is fixed.** C6 is added, and its destination requirement includes the scenario "An MCP native asset depends on Visual C++".
  - **Suggestion 2 is fixed.** The test map's Evidence column now cites the assembly call order.
  - **Suggestion 3 is fixed.**
    - The mechanism ledger names Windows PowerShell `Get-Process -Module` under the shared hang guard.
    - The Smoke child row's Retry safe cell says "no automatic CI retry".
  - **Suggestion 4 is partly fixed.** The ledger now cites `main.cpp:45`. The rejection message at `release.dart:356` still says "loads MCP native assets from mcp/lib". The owner kept the verified code, so this is carried below as a pre-ship note.
- **Amendment check:**
  - **The verified code is kept, and the design matches it.**
    - `_copyMcpRuntime` (`release.dart:361-384`) follows the executable's VC++ imports transitively. It copies them into `mcp/bin` from the desktop output, which is the set CMake installs from the toolchain with System32 skipped (`CMakeLists.txt:84-89`).
    - It then runs `requireMcpLibraryImports` (`:351-359`) on every PE file under `mcp/lib`. That call throws a `StateError` naming the DLL and its VC++ imports.
    - D3, the D3 summary row, its "Chosen by" note, A1, A3 and C6 all describe the same rule.
  - **Failure reporting holds, and no ZIP is produced on failure.**
    - The same-version ZIP is deleted first (`:46`).
    - The rejection runs at `:200`, before `tar.exe` at `:206`, and the `finally` at `:215-216` removes the staging folder.
    - `main` prints `Windows release: …` and exits 1 (`:39-42`).
    - If a redistributable is missing from the CMake output, `File.copy` fails with a `FileSystemException` naming the source path. If `llvm-objdump.exe` is missing, `Process.start` fails with a `ProcessException` naming the command. Both meet "names the input, step, or importing DLL".
    - Verification repeats the rejection against the extracted bundle and reports the bundle-relative path (`:395`).
  - **A1 makes the copy rule a no-op for M1 but keeps it safe.** The executable imports no VC++ DLL, so nothing is copied. If a future executable gains such an import and it isn't copied, the audit (`:398-409`) fails, because it never accepts a VC++ name from System32.
  - **The named test exists.** `MCP native asset cannot depend on the executable runtime folder` is at `release_zip_test.dart:172`. I took the owner's word that it passed and did not run it.
- **Runtime module origin:**
  - `_probeMcpModules` (`:552-602`) starts the extracted MCP with `--library`, the restricted environment and its own scratch folder.
  - It treats the "could not open the library" line as a failure before the ready line. That matches the source order at `assetweave_mcp.dart:54,59`, where `AssetWeave.open` and therefore the SQLite load come first.
  - It reads loaded modules under the shared `expired` signal.
  - `requireBundledMcpModules` (`:615-633`) requires `sqlite3.dll` to come from `mcp/lib`, rejects a run where SQLite didn't load, and requires every loaded VC++ module to come from `mcp/bin`. 8.3 aliases are handled at `:604-613`.
  - If the probe fails, `waitForReleaseChild` kills the child and waits for it to exit before scratch is deleted (`:281-285`).
- **Scope:**
  - The Windows Sandbox check stays manual for each release candidate. C5, the spec requirement "Explain how to run an unsigned build", the two `n/a` test-map rows, Risks and `tasks.md` Workflow follow-up all say so.
  - M2 is out of scope in the proposal's Impact section. The ADRs section keeps M2's Repair agent setup out of the M1 first-run instructions.
- **Standard checklist:**
  - **Ownership:** the State & ownership rows match the code. That includes the core seeder run as a child process (`:670-676`), per-child scratch with the environment copied from the system keys only (`:487-508`), and removal of the verification root in `finally` (`:707-710`).
  - **Failure:** each row has a matching code path. See Suggestion 1 for one place the spec is narrower than the design.
  - **Bounds:**
    - One 10-minute guard (`:659`) covers every verification subprocess, inside a 12-minute step and a 45-minute job (`windows.yml:19,64`).
    - The assembly-time `llvm-objdump` runs have no guard of their own and rely on the job deadline, as Resource bounds states.
    - Copies and compression stream to disk and are never held in memory.
  - **Ordering:**
    - Build: desktop, then MCP, then assembly. The rejection guard runs before the ZIP is written.
    - Verify: extract, import audit, seed, desktop smoke, MCP self-test, module probe, then the catalog comparison (`:663-706`). The workflow verifies before it uploads (`windows.yml:56-84`).
  - **Decisions:** S1 and D1–D3 each record the choice, the rejected alternative, reversal cost, importance and who chose. The D3 "Chosen by" note records the later refusal of VC++ imports in `mcp/lib`.
  - **Mechanisms:** every ledger row still applies, and its citations are current (`main.cpp:45`, `Get-Process -Module`).
  - **Specs:** each of the four requirements has scenarios. C1, C2, C3, C5 and C6 point to existing requirements, and C4's doc-comment destination exists at `release.dart:61`.
  - **Test map:** the cited test names exist in `release_zip_test.dart`, `desktop_smoke_test.dart` and `windows_tools_test.dart`. The CI row cites run 47395143910 on `ef0346c`.
  - **Claims:** A1 and A2 are recorded as checked against the built bundle and the resolved graph. Task 2.1 says the findings are in the group commit.
  - **Carried constraints:** C1–C6 each have a kind and a destination.

## Findings

### Critical (blocking)

None.

### Moderate

None.

### Suggestions

1. **The verification scenario doesn't name two of the gates the design depends on.**
   - The import audit and the MCP module-origin check run in CI, and A3 depends on the module check: "the loaded-module check rejects a fallback to System32".
   - The spec scenario "An archive fails a release check" covers only missing files, extraction failure, or "either extracted program fails its check". Its test-map row cites only `incomplete ZIP is rejected before launch` and `nonzero child exit rejects verification`.
   - Consider adding to the WHEN clause: "a packaged PE import does not resolve inside the bundle, or the MCP loads SQLite or a Visual C++ module from outside its bundle folders".
   - In the test map, add `rejects SQLite and VC++ modules from the wrong folders` and `accepts an alias for the extracted module directory`. Note that the import-resolution branch (`release.dart:398-409`) is covered only by the CI run.
   - The code already enforces all of this. The gap is in the contract only.
2. **Pre-ship note on the kept code.** The rejection message (`release.dart:356`) says "Dart 3.14 loads MCP native assets from mcp/lib, not mcp/bin". A3's constraint is about the asset's dependencies. "Dart 3.14 resolves a native asset's dependencies from mcp/lib, not mcp/bin" would match it. The owner kept the verified code, so leave this for pre-ship review or a later edit.
3. **Some Context line citations point to the old code.**
   - `tool/release.dart:11-37` and `:47-64` describe the file before this change. The build sequence is now at `:45-86` and per-target cleanup in `_build` at `:88-114`.
   - `main.cpp:20-25` is now `:22-27`.
   - Either label these as baseline lines or update them.

## Verdict

VERDICT: APPROVE

## Required Changes

CHANGES_APPLIED: n/a

## Rebuttals

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6NSwic2NvcGVfcm91bmQiOjUsImV4dGVuZGVkIjp0cnVlLCJsb2ciOlt7InJvdW5kIjoyLCJyZXBhaXJzIjoiRG9jdW1lbnQgcmVhZHktZnJhbWUgZ2F0aW5nLCBkaXJlY3Qgc21va2UgZXhpdCBhbmQgY2xlYW51cCwgYXBwLWxvY2FsIGltcG9ydCBzZWFyY2gsIGlzb2xhdGVkIHZlcmlmaWVyIHByb2Nlc3MgaW5wdXRzLCBpbmplY3RlZCB0aW1lb3V0IGNvdmVyYWdlLCBNQ1AgcmVuYW1lLCBhbmQgcmF3IFpJUCB1cGxvYWQuIn0seyJyb3VuZCI6MywicmVwYWlycyI6Ik5hbWUgdGhlIHNtb2tlIHJ1bm5lciBmYWxsYmFjayByZXN1bHQsIGF1ZGl0IGFjdHVhbCBNQ1AgbG9hZGVkIG1vZHVsZSBwYXRocywgcHJlc2VydmUgV2luZG93cyBzeXN0ZW0gZW52aXJvbm1lbnQga2V5cywgYW5kIGdpdmUgdGhlIGNvcmUgc2VlZGVyIG93bmVyc2hpcCBvZiB0aGUgY29uZmlndXJlZCBjYXRhbG9nLiJ9LHsicm91bmQiOjQsInJlcGFpcnMiOiJBbGlnbiB0aGUgTUNQIFZDKysgcnVsZSB3aXRoIHRoZSBhcHByb3ZlZCBmYWlsLWNsb3NlZCBiZWhhdmlvciBhbmQgcmVjb3JkIHN1Y2Nlc3NmdWwgY29kZSBDSS4ifSx7InJvdW5kIjo0LCJjaG9pY2UiOiJzY29wZWQtcGFzcyIsImRldGFpbCI6IlN0YW5kaW5nIG93bmVyIGF1dGhvcml6YXRpb24gZm9yIGRvY3VtZW50YXRpb24tb25seSBhbWVuZG1lbnRzIHdpdGggbm8gQ3JpdGljYWwgZmluZGluZyBvciBiZWhhdmlvciwgY29udHJhY3QsIG9yIHNjb3BlIGNoYW5nZTogZG9jdW1lbnQgZXhpc3RpbmcgYXNzZW1ibHkgYW5kIG1vZHVsZS1vcmlnaW4gZmFpbHVyZSBwYXRocyBhbmQgZXhpc3RpbmcgdmVyaWZpY2F0aW9uIGV2aWRlbmNlLiJ9LHsicm91bmQiOjUsInJlcGFpcnMiOiJEb2N1bWVudCBleGlzdGluZyBhc3NlbWJseSBhbmQgbW9kdWxlLW9yaWdpbiBmYWlsdXJlIHBhdGhzLCBjYXJyaWVkIGNvbnN0cmFpbnQsIHZlcmlmaWVkIHByZWRpY2F0ZSBhbmQgYXNzZW1ibHkgb3JkZXJpbmcsIGFuZCBydW50aW1lIHZlcmlmaWNhdGlvbiBtZWNoYW5pc207IG5vIGNvZGUgb3Igc2NvcGUgY2hhbmdlLiJ9XX0= -->

## Review progress

- Validated round: 5 (scope round 5)
- Repairs before round 2: "Document ready-frame gating, direct smoke exit and cleanup, app-local import search, isolated verifier process inputs, injected timeout coverage, MCP rename, and raw ZIP upload."
- Repairs before round 3: "Name the smoke runner fallback result, audit actual MCP loaded module paths, preserve Windows system environment keys, and give the core seeder ownership of the configured catalog."
- Repairs before round 4: "Align the MCP VC++ rule with the approved fail-closed behavior and record successful code CI."
- Owner round 4: `scoped-pass` — "Standing owner authorization for documentation-only amendments with no Critical finding or behavior, contract, or scope change: document existing assembly and module-origin failure paths and existing verification evidence."
- Repairs before round 5: "Document existing assembly and module-origin failure paths, carried constraint, verified predicate and assembly ordering, and runtime verification mechanism; no code or scope change."
