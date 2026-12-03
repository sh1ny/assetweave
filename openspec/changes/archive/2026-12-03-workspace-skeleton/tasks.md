# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Shared Dart workspace | Resolve and run the Windows targets | `tool/test/workspace_boundaries_test.dart`, app `test/startup_test.dart`, MCP `test/console_test.dart` | `both apps share the local pure-Dart core`, `first frame shows AssetWeave`, `help exits successfully from outside the checkout` | green |
| Shared Dart workspace | Locked dependency or SDK mismatch | `.github/workflows/windows.yml` | SDK version comparison and `flutter pub get --enforce-lockfile`; exercise the stale lockfile with an isolated copy | n/a (CI setup commands) |
| Shared Dart workspace | Unsupported console option | MCP `test/console_test.dart` | `invalid invocations only write usage to stderr` | green |
| Verify Windows builds | Build artifacts on Windows | `.github/workflows/windows.yml` | `Build Windows targets`, then `Check the compiled console`; run both commands locally when the machine is available | n/a (native build and launch checks) |
| Verify Windows builds | An earlier build is followed by a failed rebuild | `tool/test/windows_tools_test.dart` | `a failed rebuild removes the old app and does not start the console build` | green |
| Verify Windows builds | Clean-machine launch succeeds | `tool/check_clean_machine.ps1` | Run against the two native targets and close the app; CI runs the same console check without a desktop session | n/a (native launch check) |
| Verify Windows builds | A launched executable fails | `tool/test/windows_tools_test.dart` | `a failed help process is named`, `successful exit without AssetWeave usage is rejected` | green |
| Verify Windows builds | A check fails | `tool/test/windows_tools_test.dart`, `.github/workflows/windows.yml` | `a failed rebuild removes the old app and does not start the console build`; independent, fatal CI steps | green |
| Verify Windows builds | A clean-machine executable is missing | `tool/test/windows_tools_test.dart` | `missing input is rejected before either program starts` | green |

## 1. Workspace and entry points

- [x] 1.1 Resolve the three workspace members with the pinned SDK and root lockfile. Write and run the workspace, first-frame, and console tests before adding the entry points; capture the missing behavior.
- [x] 1.2 Add the pure-Dart core and both Windows entry points (C1). Confirm the durable dependency requirement is in `specs/runtime-workspace/spec.md`. Run `dart test tool/test/workspace_boundaries_test.dart`, `dart test` in the MCP package, and `flutter test --no-pub` in the app.

## 2. Windows tools and CI

- [x] 2.1 Write and run the Windows script tests before adding the scripts. Verify they fail because the commands are missing.
- [x] 2.2 Implement `tool/release.dart` and `tool/check_clean_machine.ps1`, including the launch check's limits (C3). Run the Windows script tests and build and launch both native targets.
- [x] 2.3 Add lints, Windows CI, and contributor commands (C2). Confirm fatal build checks are specified in `specs/runtime-workspace/spec.md`. Verify with `actionlint`, SDK and lockfile checks, read-only formatting, and fatal analysis.

## Workflow follow-up

- Run Claude pre-ship review, then ship and watch the PR.
- Archive on the PR branch after code CI and reviews pass. The owner merges.
