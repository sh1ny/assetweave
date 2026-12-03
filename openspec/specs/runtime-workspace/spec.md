# runtime-workspace Specification

## Purpose

Build the Windows desktop and console targets from one Dart workspace without an HTTP service. Verify both targets before changes are merged.

## Requirements

### Requirement: Shared Dart workspace

The checkout SHALL resolve `packages/assetweave_core`, `apps/assetweave_app`, and `apps/assetweave_mcp` under one root lockfile. Both apps SHALL use the local pure-Dart core. The workspace SHALL use Dart 3.14.0 and Flutter 3.50.1. The desktop app SHALL use `material_ui`, not Flutter's SDK Material library.

#### Scenario: Resolve and run the Windows targets
- **WHEN** a contributor resolves the checkout with the pinned Flutter SDK and builds both Windows targets
- **THEN** the app renders the AssetWeave name and the console executable prints its usage on stdout and exits zero on `--help`
- **AND** these checks run without starting a browser or AssetWeave service

#### Scenario: Locked dependency or SDK mismatch
- **WHEN** the installed SDK differs from the pins or the committed lockfile cannot resolve the pubspecs
- **THEN** the Windows job fails before analysis and reports the mismatch

#### Scenario: Unsupported console option
- **WHEN** the console executable receives an unrecognized option
- **THEN** it prints a usage error to stderr, emits nothing to stdout, and exits nonzero

### Requirement: Verify Windows builds

A Windows GitHub Actions job SHALL resolve the committed lockfile with the pinned Flutter SDK, check Dart formatting, analyze the workspace, run its tests, and build the desktop and console targets. The same build command SHALL be available to contributors on Windows. The clean-machine check SHALL run the built console executable from outside its bundle and open the desktop app without using either SDK.

#### Scenario: Build artifacts on Windows
- **WHEN** the Windows job runs on a pull request with a passing workspace
- **THEN** it builds the desktop and console executables in order and runs the console help command from outside its bundle

#### Scenario: An earlier build is followed by a failed rebuild
- **WHEN** a native build fails after that target was built successfully
- **THEN** the failed target has no executable at its build output path

#### Scenario: Clean-machine launch succeeds
- **WHEN** the script receives both executable paths from a successful build
- **THEN** it verifies console help from outside the bundle, opens the app, and succeeds after both programs exit zero

#### Scenario: A launched executable fails
- **WHEN** either program exits nonzero, or console help does not report usage
- **THEN** the script identifies the failing program and exits nonzero

#### Scenario: A check fails
- **WHEN** dependency resolution, formatting, analysis, testing, or either native build fails
- **THEN** the Windows job fails and does not report a passing build check

#### Scenario: A clean-machine executable is missing
- **WHEN** either requested executable does not exist
- **THEN** the clean-machine script reports the missing input and exits nonzero without launching either executable
