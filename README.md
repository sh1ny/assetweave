# AssetWeave

AssetWeave is a local Windows workbench for game artwork. Keep generated art with its prompt and source images, compare candidates, and send the selected file to a game project. AssetWeave keeps a record of what you select; it doesn't generate art.

The Darksail and Godot workflow is complete on `main` (milestones M1–M4). The Flutter app and the command-line MCP server share one library on disk. Neither needs an HTTP server or a browser. The Dart version starts with a new library instead of importing data from the TypeScript prototype.

- [Roadmap](ROADMAP.md): what version 1 includes and what remains in the backlog, including publication of a tagged 1.0 release.
- [Design](DESIGN.md): how the app, MCP server, and shared library fit together, including the architecture decisions in §7.

## Run a Windows build

Download `AssetWeave-<version>-windows-x64.zip` from a successful
[Windows CI run for a push to `main`](https://github.com/sh1ny/assetweave/actions/workflows/windows.yml?query=branch%3Amain+event%3Apush)
in `sh1ny/assetweave`. Do not use a pull request artifact as a release copy.
Extract all files, then open `AssetWeave.exe`. The ZIP includes
`README-FIRST.txt` with instructions for unsigned builds.

## Capture artwork and check disk space

Capture up to 128 files, 128 MiB each and 128 MiB in total per artwork.
For separate artworks, the space estimate covers the entire list.
The status bar shows the size of the library folder and how much space
is free on its drive. If space is short, remove files or free space and
choose **Check again**. If Windows can't report free space, you can still
capture. If the drive fills up, **Try again** saves only the remaining files.

The viewer shows PNGs up to 20,971,520 pixels. GIFs can have up to 64 frames,
4,194,304 pixels per frame and 16,777,216 pixels in total. Both formats have
a limit of 8,192 pixels per side and 20,971,520 decoded pixels per artwork.
Use **Save original as…** for files too large to preview or to retrieve
through MCP, which returns original bytes only up to 32 MiB.

## Compare artwork and check game size

Only the library is required at first run. You can connect a game folder
later in Settings. Setup writes project configs only for the agents you
choose. Follow each client's approval or trust instructions on the Done page.

In one slot, mark two to four candidates with the checkboxes or `X`, then
choose **Compare**. In review, mark an alternative in the filmstrip and
press `C` to include the artwork you're viewing. The images share a scale.
Marking a candidate doesn't approve or select it.

With a saved game link, press `G` for **Game size**. Open **Change…** to
set the tile size and optionally choose a reference slot under **Show next to**.
Choose **Save** to apply both settings. Set the slot's width and height in
tiles in the view bar and press Enter to save them together.
See the [Windows walkthrough](openspec/changes/archive/2026-12-11-compare-and-game-size/evidence/windows-screenshots.md)
for examples in both themes.

**Select** saves your choice before export. If the game file has changed,
**Keep the game file** leaves your edit intact without undoing the selection.
**Overwrite…** opens the confirmation dialog if you want to replace it later.

Default exports keep `.glb`, `.gltf`, `.fbx`, `.blend`, `.obj`, `.dae`,
`.stl` and `.ply` in lowercase. AssetWeave trusts the file name and doesn't
check the model. It exports a `.gltf` alone. Put any separate buffers and
textures where the `.gltf` expects them.

If a game still refers to an earlier `.bin`, set that exact custom path
before retrying or selecting again. Otherwise export moves the unchanged
file to the new name.

## Develop on Windows

Install Visual Studio with Desktop development with C++ and Windows SDK support. Install LLVM and make `llvm-objdump.exe` available on PATH. From the repository root, install the pinned tools with `mise install`. Flutter 3.50.3 includes Dart 3.14.3.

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
