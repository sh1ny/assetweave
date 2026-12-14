# Tasks

## Test map

| Requirement | Scenario | Test file or check | Test name or evidence | State |
|---|---|---|---|---|
| Shared Dart workspace | Resolve and run the Windows targets | `mise exec -- flutter pub get --enforce-lockfile`, `dart analyze --fatal-infos`, the app and core test suites, `tool/release.dart` | the workspace resolves on Flutter 3.50.3, the app and console build and run | green |
| Shared Dart workspace | Locked dependency or SDK mismatch | `.github/workflows/windows.yml` SDK check | the job compares the Flutter pin and the bundled Dart 3.14.3 and fails on a mismatch | green |
| Shared Dart workspace | Unsupported console option | `apps/assetweave_mcp` console tests | the console prints a usage error and exits nonzero | green |

## 1. Move the pins

- [x] 1.1 Set the Flutter pin to 3.50.3 in `mise.toml` and the Dart pin to
  3.14.3 in the pubspec floors of the root, the core, the app and the console.
- [x] 1.2 Change the Windows job's expected Dart version to 3.14.3 and run
  `mise exec -- flutter pub get --enforce-lockfile` to refresh the lockfile.
- [x] 1.3 Update the toolchain rows in DESIGN.md and the requirement in the
  `runtime-workspace` spec delta.

## 2. Verify

- [x] 2.1 Run `dart format --output=none --set-exit-if-changed packages apps
  tool` and `dart analyze --fatal-infos`.
- [x] 2.2 Run the tooling tests, the core tests and the app tests.
- [x] 2.3 Run `dart run tool/release.dart` and the compiled console tests.

The build-failure fixture in `tool/test/windows_tools_test.dart` pins its own
SDK at `3.14.0`, so it moved to `3.14.3` with the rest.

## Workflow follow-up

- Archive the change so the live requirement carries the new pins.
