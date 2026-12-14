# Proposal

## Why

Flutter 3.50.3 and Dart 3.14.3 are the current patches of the 3.50 and 3.14
lines. The workspace still names Dart 3.14.0 and Flutter 3.50.1, and the
Windows job fails when the installed SDK differs from those pins.

## What Changes

- Move the pinned Flutter to 3.50.3 and the pinned Dart to 3.14.3 in
  `mise.toml`, in the pubspec SDK floors and in the Windows job's version
  check.
- Update the `runtime-workspace` requirement, which names the pair, and the
  toolchain rows in DESIGN.md.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `runtime-workspace`: the workspace uses Dart 3.14.3 and Flutter 3.50.3.

## Impact

The change touches the toolchain pins, the pubspec SDK floors, the Windows
workflow's SDK assertion, one requirement in the `runtime-workspace` spec and
the toolchain table in DESIGN.md. No library behaviour, schema, tool contract
or milestone exit criterion changes.
