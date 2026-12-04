# AssetWeave

AssetWeave is a local Windows workbench for game artwork. Keep generated art with its prompt and source images, compare candidates, and send the selected file to a game project. AssetWeave keeps a record of what you select; it doesn't generate art.

The first release targets Darksail and Godot. A Flutter app and a command-line MCP server will share one library on disk. Neither needs an HTTP server or a browser. The Dart version starts with a new library instead of importing data from the TypeScript prototype.

- [Roadmap](ROADMAP.md): what's planned for version 1 and what comes later.
- [Design](DESIGN.md): how the app, MCP server, and shared library fit together, including the architecture decisions in §7.

## Run a Windows build

Download `AssetWeave-<version>-windows-x64.zip` from a successful
[Windows CI run for a push to `main`](https://github.com/sh1ny/assetweave/actions/workflows/windows.yml?query=branch%3Amain+event%3Apush)
in `sh1ny/assetweave`. Do not use a pull request artifact as a release copy.
Extract all files, then open `AssetWeave.exe`. The ZIP includes
`README-FIRST.txt` with instructions for unsigned builds.

## Develop on Windows

Install Visual Studio with Desktop development with C++ and Windows SDK support. Install LLVM and make `llvm-objdump.exe` available on PATH. From the repository root, install the pinned tools with `mise install`. Flutter 3.50.1 includes Dart 3.14.0.

```powershell
mise exec -- flutter pub get --enforce-lockfile
mise exec -- dart format --output=none --set-exit-if-changed packages apps tool
mise exec -- dart analyze --fatal-infos
mise exec -- dart run tool/release.dart
mise exec -- dart run tool/release.dart --verify
```

The build writes `build/release/AssetWeave-<version>-windows-x64.zip`.
Verification extracts that ZIP to a temporary directory, checks its DLLs,
and runs both packaged executables outside their folders.
See [Check a Windows release candidate](docs/windows-release-check.md) for
the manual Windows Sandbox check.

## License

AssetWeave is licensed under the [Apache License 2.0](LICENSE).
