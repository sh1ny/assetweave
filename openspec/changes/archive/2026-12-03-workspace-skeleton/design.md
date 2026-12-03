# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | New desktop and console targets both depend on a new core package. |
| T2 State | No | The programs have no persistent runtime state in this change. |
| T3 Concurrency | No | CI and the build script run the native builds in order. |
| T4 Boundaries | Yes | Pub dependency resolution, native executables, and process exit codes. |
| T5 Volume | No | No user inputs or records accumulate. |
| T6 Risk | No | No changes to user libraries or release directories. |

TIER: FULL

## Context

The roadmap assigns the workspace, lints, scripts, and Windows CI to this change (ROADMAP.md:118-122). RT-1 and RT-2 require a shared core and no HTTP service (ROADMAP.md:502-503). The package layout and runtime dependency directions are in DESIGN.md:815-840. The Flutter/Dart pin and Material import follow DESIGN.md:737-745 and DESIGN.md:2214-2222. The native build commands follow DESIGN.md:1977-1986.

## Decisions

### D1: Build both processes from one workspace

- **Choice:** Commit the root pub lockfile. The desktop target and console target import a shared product name from the pure-Dart core; neither imports the other or connects to a service.
- **Rejected:** Separate dependency resolution or an HTTP adapter. The former can resolve a different core for each target; the latter requires a running service.
- **Reversal cost:** medium
- **Important:** yes, because the package boundary binds later changes.
- **Chosen by:** user

### D2: Separate build and launch checks

- **Choice:** `tool/release.dart` clears a target's generated output before its build and again on failure. It runs `flutter build windows --release --no-pub` and, on success, `dart build cli`. `tool/check_clean_machine.ps1` takes both executable paths, captures console help from a separate working directory, then waits for the operator to close the desktop window. It reports launch failures and nonzero exits.
- **Rejected:** Start desktop windows on the hosted runner or write a partial release ZIP. The widget test checks the first frame without a desktop session, and release assembly belongs to change 5.
- **Important:** no; these are contributor checks and can be changed without affecting either executable.
- **Chosen by:** agent

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | M1 change 1 | Whole M1 in one change | medium | yes | user |
| D1 | Dependency boundary | One lockfile and shared pure-Dart core | Separate resolution or HTTP | medium | yes | user |
| D2 | Build checks | Sequential builds, separate launch checks | Hosted desktop launch or partial ZIP | low | no | agent |

CI installs Flutter from `mise.toml`. The `flutter --version --machine` comparison step fails if Flutter differs from the 3.50.1 pin or its bundled Dart differs from 3.14.0. Only after that step passes does CI run `flutter pub get --enforce-lockfile`. Separate steps run `dart format --output=none --set-exit-if-changed packages apps tool`, `dart analyze --fatal-infos`, `dart test` for the tooling and MCP packages, and `flutter test --no-pub` in the app. A core test step runs `dart test` when the core gains test files; it has no independent behavior to test in this change. The final steps run `tool/release.dart` and `tool/check_clean_machine.ps1 -ConsoleOnly`.

The workspace boundary check reads Pub's resolved dependency graph. It verifies both targets resolve the same local core, neither target depends on the other, and the core has no Flutter dependency. The AOT console build also cannot link `dart:ui`. Flutter 3.50.1 marks its SDK Material library deprecated, which the fatal analysis step disallows. The widget and console checks launch without an AssetWeave service. They do not ban HTTP client dependencies, which by themselves do not add a listener.

The release failure test uses the real Flutter CLI on an isolated copy with an invalid app project and prior build output. It checks that the build fails, the old executable is gone, and the CLI build has not started. The clean-machine script is also checked with missing inputs and an actual native process that exits nonzero. The Flutter widget test checks the first frame; the manual clean-machine release acceptance remains at M1 close with a real release bundle.

## Assumptions

None.

## Carried constraints

- **C1:** The desktop and console targets share a pure-Dart core, not a local service. Kind: invariant. Destination: spec: specs/runtime-workspace/spec.md → Requirement: Shared Dart workspace
- **C2:** Build failures must fail the Windows job. Kind: invariant. Destination: spec: specs/runtime-workspace/spec.md → Requirement: Verify Windows builds
- **C3:** The launch check does not verify app-local VC++ runtime files or DLL imports. Change 5 owns that release verification. Kind: deliberate gap. Destination: doc comment: tool/check_clean_machine.ps1 script header

## Diagrams (FULL)

```mermaid
flowchart LR
    Desktop[Flutter desktop] --> Core[Pure Dart core]
    Console[Dart console] --> Core
```

```mermaid
flowchart LR
    Lock[Root lockfile] --> Checks[Format, analyze, test]
    Checks --> App[Windows desktop build]
    App --> CLI[Dart CLI build]
    CLI --> Help[Run console help]
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Dependency resolution | Pub workspace | Commit | Resolve again when constraints change | `pubspec.lock` |
| Native output | Flutter and Dart, each in its own build directory | Build | Rerun the failed build | Build directory for each target |
| Flutter/Dart SDK pin | `mise.toml` pins Flutter; Flutter ships Dart | Commit | Change with pubspec constraints and lockfile | `mise.toml` and the pinned Flutter SDK |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| SDK or pub | Dependency resolution stops | Use the pinned Flutter SDK and committed lockfile | Yes | Contributor or Windows job log |
| Native build | Tool emits output and returns nonzero; next command does not run | Fix the build error, then rebuild | Yes | Contributor or Windows job log |
| Clean-machine check | Missing input or nonzero program exit stops the script | Point at complete builds or fix the failing executable | Yes | Operator |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Windows CI job | One native build at a time | Wait for that build to exit | 20-minute job hang guard | No additional parallel builds are started |
| Console arguments | `--help` or `-h` | No arguments or an unsupported option exits nonzero and prints usage to stderr | None | No queue or retained requests |

## Flow & State Gaps (FULL)

A failed build may leave intermediate files. The script removes the failed target's generated output, returns a nonzero exit code, and does not run the next build. The clean-machine check validates both input paths before launching either executable. The operator closes the GUI to finish the manual check.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| Root lockfile enforcement in CI | Yes | A fresh runner must use the same resolution as a contributor. | None; remove only if the workspace is replaced. |
| Release ZIP and unpack smoke | No | They need the actual M1 shell and MCP self-test. | M1 change 5. |
| Storage, MCP protocol, and workbench shell | No | This change verifies the workspace and process boundaries. | M1 changes 2–4. |

## Risks / Trade-offs

- Windows needs Visual Studio C++ desktop tools. CI relies on the Windows runner image and surfaces missing prerequisites as a failed build.
- `material_ui` 1.12.0 is a [hosted package](https://pub.dev/packages/material_ui/versions/1.12.0). Its published constraints are Dart `^3.13.0` and Flutter `>=3.47.0`; Pub verifies the actual resolution in CI.

## ADRs

- **In force, constraining this change:** ADR-001, ADR-002, ADR-022.
- **To record during apply:** none.
