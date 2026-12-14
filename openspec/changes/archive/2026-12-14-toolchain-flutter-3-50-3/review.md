# Review

## Scope

A toolchain move. The change replaces the Flutter and Dart pins and every
place that names them. No library behaviour, schema, tool contract or
milestone exit criterion changes.

## Checks

- `openspec validate --all --strict` passes for the change and for the specs.
- `mise exec -- flutter pub get --enforce-lockfile` resolves the workspace on
  Flutter 3.50.3 and Dart 3.14.3.
- `dart format --output=none --set-exit-if-changed packages apps tool` and
  `dart analyze --fatal-infos` pass.
- The tooling, core and app test suites pass.
- `dart run tool/release.dart` builds the Windows release ZIP and the
  compiled console tests pass.

## Findings

None. The requirement's scenarios cover the new pins without a wording
change, and the Windows job already fails when the installed SDK differs
from the pins.

VERDICT: APPROVED
