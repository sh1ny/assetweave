# Design

## Context

The workspace pins one Flutter SDK through `mise.toml`, and the Windows job
compares `flutter --version --machine` against that pin and the Dart version
it bundles. The pubspec SDK floors and the `runtime-workspace` requirement
name the same pair, so a toolchain move has to reach five places:

| Place | What it names |
| --- | --- |
| `mise.toml` | the Flutter pin |
| `pubspec.yaml` and the three member pubspecs | the Dart and Flutter floors |
| `.github/workflows/windows.yml` | the bundled Dart version the job expects |
| `openspec/specs/runtime-workspace/spec.md` | the pair, in the requirement |
| `DESIGN.md` | the pair and `material_ui`, in the toolchain table |

## Decisions

### D1: Flutter 3.50.3 with Dart 3.14.3

Flutter 3.50.3 was released on 2026-12-10 and bundles Dart 3.14.3. The
workspace moves to that pair.

**Rejected:** Flutter 3.50.2 with Dart 3.14.2. It is one patch behind, and the
3.50.3 release is a week old.

**Reversal cost:** low. The pins move back the same way.

### D2: The Dart floor is the bundled Dart version

The pubspec floors read `sdk: '3.14.3'` and `flutter: '3.50.3'`, so the
floor states the SDK the workspace was verified on. A patch below the
bundled Dart stays acceptable to the solver, and the Windows job is what
fails when the installed SDK is not the pinned one.

### D3: The requirement keeps the same wording

Only the two version numbers change in the requirement. The scenarios are
untouched: the mismatch scenario already says the job fails when the
installed SDK differs from the pins.

## Risks

- Flutter 3.50.3 can change generated output. The Windows job rebuilds both
  targets and the release ZIP, so the build, the smoke test and the console
  self-test cover it.
- The `material_ui` floor in the app pubspec stays at 1.12.0 here. A later
  dependency bump moves it, and that move needs its own check of the
  generated localizations.

## Migration

No data migration. The change replaces pins and their references.
