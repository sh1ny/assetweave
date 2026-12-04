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

### Requirement: Build the portable Windows release

The Windows release command SHALL build the desktop app and MCP console and produce one unsigned `AssetWeave-<version>-windows-x64.zip`. The unpacked programs SHALL run on Windows 10 or 11 x64 without an installer, administrator rights, or a Dart or Flutter SDK (DIST-1, DIST-2).

#### Scenario: Assemble the Windows release
- **WHEN** both Windows x64 targets build successfully and their required files are available
- **THEN** the archive contains one `AssetWeave-<version>-windows-x64` directory with `AssetWeave.exe`, `flutter_windows.dll`, `sqlite3.dll`, the plugin DLLs, and `data/`
- **AND** `msvcp140.dll`, `vcruntime140.dll`, and `vcruntime140_1.dll` sit next to `AssetWeave.exe`
- **AND** the directory contains `mcp/bin/assetweave-mcp.exe`, `mcp/lib/sqlite3.dll`, `README-FIRST.txt`, `LICENSE`, and `THIRD-PARTY-NOTICES.txt`
- **AND** any Visual C++ DLLs required by the MCP executable sit beside it in `mcp/bin`

#### Scenario: A release input is missing
- **WHEN** packaging cannot find a required executable, runtime library, or asset
- **THEN** the command identifies the missing input and exits nonzero without producing a release ZIP for that invocation

#### Scenario: An MCP native asset depends on Visual C++
- **WHEN** a DLL under `mcp/lib` imports a Visual C++ redistributable DLL
- **THEN** the command identifies the importing DLL and exits nonzero without producing a release ZIP for that invocation

### Requirement: Verify the distributed executables on every Windows CI build

Windows CI SHALL extract the newly built ZIP to a fresh directory, check the release layout, and run the extracted app's `--smoke` and MCP console's `--self-test` from a working directory outside the extracted bundle. It SHALL upload the verified ZIP as a workflow artifact (DIST-2).

#### Scenario: Verify and upload the new ZIP
- **WHEN** the archive unpacks with the expected layout and both extracted programs exit zero in their check modes
- **THEN** CI uploads that ZIP as a workflow artifact

#### Scenario: An archive fails a release check
- **WHEN** the ZIP is missing required files, cannot be extracted, or either extracted program fails its check
- **THEN** the Windows build fails and does not upload that ZIP

### Requirement: Run an isolated desktop smoke test

`AssetWeave.exe --smoke` SHALL open a temporary library and wait for a rasterized workbench frame from that ready library. It SHALL close the library and remove its temporary files before exiting zero. It SHALL ignore the configured library and leave normal startup unchanged. Elapsed time SHALL NOT count as proof of a rendered frame.

#### Scenario: Render with a temporary library
- **WHEN** a caller launches the packaged app with `--smoke` and a configured library already exists
- **THEN** the workbench rasterizes a frame with the ready temporary library and the process exits zero after removing it
- **AND** the configured library is unchanged

#### Scenario: A smoke launch cannot finish
- **WHEN** the app cannot open its temporary library, cannot render the workbench, or cannot complete cleanup
- **THEN** the app exits with a distinct nonzero status for open, render, or cleanup failure
- **AND** if the process hangs, the verifier stops it and waits for exit before removing the verification workspace

### Requirement: Explain how to run an unsigned build

The ZIP SHALL include first-run instructions for Windows users. A contributor checklist SHALL describe the SDK-free Windows Sandbox check to perform on each release candidate (DIST-2, DIST-5).

#### Scenario: Start from an extracted ZIP
- **WHEN** a user reads `README-FIRST.txt`
- **THEN** it identifies the executable to open, tells the user to keep the extracted files together, and tells them where the default library lives

#### Scenario: Windows warns about an unsigned download
- **WHEN** a user sees a SmartScreen warning after downloading a trusted ZIP
- **THEN** `README-FIRST.txt` explains how to use **More info → Run anyway** or **Unblock** the ZIP before extraction if Windows offers those controls
- **AND** it distinguishes a Smart App Control or organization policy block from a warning the user can dismiss
