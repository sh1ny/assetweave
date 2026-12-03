# AssetWeave

AssetWeave is a local Windows workbench for game artwork. Keep generated art with its prompt and source images, compare candidates, and send the selected file to a game project. AssetWeave keeps a record of what you select; it doesn't generate art.

The first release targets Darksail and Godot. A Flutter app and a command-line MCP server will share one library on disk. Neither needs an HTTP server or a browser. The Dart version starts with a new library instead of importing data from the TypeScript prototype.

- [Roadmap](ROADMAP.md): what's planned for version 1 and what comes later.
- [Design](DESIGN.md): how the app, MCP server, and shared library fit together, including the architecture decisions in §7.

## Develop on Windows

Install Visual Studio with Desktop development with C++ and Windows SDK support. From the repository root, install the pinned tools with `mise install`. Flutter 3.50.1 includes Dart 3.14.0.

```powershell
mise exec -- flutter pub get --enforce-lockfile
mise exec -- dart format --output=none --set-exit-if-changed packages apps tool
mise exec -- dart analyze --fatal-infos
mise exec -- dart run tool/release.dart
```

The build command produces the desktop app and console bundle. It does not create a release ZIP. To check the builds on a Windows machine, keep each executable beside its build output files. Run the script with the two executable paths, then close the app window:

```powershell
.\tool\check_clean_machine.ps1 `
    -AppExecutable .\apps\assetweave_app\build\windows\x64\runner\Release\AssetWeave.exe `
    -McpExecutable .\build\mcp\bundle\bin\assetweave_mcp.exe
```

The launch check does not need Flutter or Dart. It does not verify the app-local VC++ runtime or DLL imports.

## License

AssetWeave is licensed under the [Apache License 2.0](LICENSE).
