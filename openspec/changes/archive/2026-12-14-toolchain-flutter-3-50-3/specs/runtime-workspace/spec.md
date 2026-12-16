# Spec Delta

## MODIFIED Requirements

### Requirement: Shared Dart workspace

The checkout SHALL resolve `packages/assetweave_core`, `apps/assetweave_app`, and `apps/assetweave_mcp` under one root lockfile. Both apps SHALL use the local pure-Dart core. The workspace SHALL use Dart 3.14.3 and Flutter 3.50.3. The desktop app SHALL use `material_ui`, not Flutter's SDK Material library.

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
