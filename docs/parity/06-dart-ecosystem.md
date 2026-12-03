# 06 — Dart/Flutter ecosystem check for the AssetWeave port

Research date: 2026-10-08. Versions and dates come from the pub.dev JSON API (`https://pub.dev/api/packages/<name>`), the Flutter release feed, the GitHub APIs, and official docs. **[UNVERIFIED]** marks claims I could not confirm from a primary source.

## TL;DR: decisions this changes

1. **`dart compile exe` cannot build the MCP console exe once `sqlite3` 3.x is a dependency.** sqlite3 3.x ships SQLite through a Dart *build hook*. dart.dev states: "The `dart compile exe` and `dart compile aot-snapshot` commands don't run build hooks, and will fail if hooks are present." Use **`dart build cli`** instead. It outputs `bundle/bin/<exe>` plus `bundle/lib/<dlls>`, and that relative layout must be kept in the zip. Drift and sqlite_async pull in sqlite3 3.x too, so the same rule applies to them.
2. **MCP: use `dart_mcp` 0.5.2** (labs.dart.dev, from the Dart team). It supports a stdio server, tools, resources and resource templates, prompts, `outputSchema`/`structuredContent`, logging, completions and progress. It is labelled experimental, and 0.6.0 (currently `-wip` on main) contains breaking API changes. Pin it exactly and wrap it behind a thin adapter.
3. **SQLite: use `sqlite3` 3.7.0 directly with hand-written SQL migrations (`PRAGMA user_version`).** Drift is not needed for about 5 migrations plus triggers and FTS5. FTS5 is enabled in the default bundled binaries. The prebuilt Windows `sqlite3.dll` imports only `KERNEL32.dll` (verified locally), so it needs no VC++ runtime.
4. **To see writes from the other process**, poll `PRAGMA data_version`. The update, commit and rollback hooks (`db.updates`, `db.commits`) fire only for the connection that made the change.
5. **The GIF compositing in `image` 4.10.1 is not spec-accurate.** Disposal is driven by the current frame's flag, disposal 3 is not really supported, and the output is palette-remapped. Parse frames and metadata with `GifDecoder`, then composite RGBA yourself.
6. **Signing:** Azure *Artifact Signing* (the renamed Trusted Signing) issues Public Trust certificates to **individual developers only in the US and Canada**. EU organizations are eligible. The alternatives are below. Without signing, expect the SmartScreen prompt and possible **Smart App Control** blocks on Windows 11.
7. **Gemini CLI is no longer the target for consumers.** Google replaced it with **Antigravity CLI (`agy`)** for free, AI Pro and AI Ultra accounts on 2026-06-18. Its project MCP file is `.agents/mcp_config.json`.

---

## 1. MCP server in Dart

### `dart_mcp` (recommended)
- **Version:** 0.5.2, published 2026-06-29. Publisher is verified `labs.dart.dev`; repo is dart-lang/ai (286 stars, last push 2026-10-07). It needs Dart SDK `^3.7.0`. Dependencies are async, collection, json_rpc_2, meta, stream_channel and stream_transform, all pure Dart.
- **Transport:** stdio, through `stdioChannel` in `package:dart_mcp/stdio.dart`. Servers extend `MCPServer` and mix in `ToolsSupport`, `ResourcesSupport`, `PromptsSupport` and `LoggingSupport`; the example servers end in `_server.dart`. Streamable HTTP lands in 0.6.0-wip. AssetWeave does not need it.
- **Feature table (README):** tools ✔, resources ✔ (resource templates since 0.2.0), prompts ✔, sampling, roots and elicitation (client side) ✔, logging ✔, completion ✔, ping and progress ✔. **Pagination is partial (#28).** **Cancellation is partial (#37)**: a handler keeps running after cancel. **Authorization is not supported. Batch requests are not supported.**
- **Structured output is supported.** `Tool(outputSchema: ObjectSchema)` and `CallToolResult(structuredContent: ...)` were added in 0.3.0 (verified in `lib/src/api/tools.dart` on main). Since 0.3.0, schemas are validated automatically.
- **Protocol revisions:** 2024-11-05, 2025-03-26, 2025-06-18 and 2025-11-25. The README on main adds 2026-07-28, which is served over Streamable HTTP only and has no initialize handshake. **The stdio handshake negotiates up to 2025-11-25.**
- **Maturity:** "still experimental and is likely to evolve quickly." Breaking changes in **0.6.0-wip**: Map-based channels, `initialize` deprecated, `elicit`/`listRoots`/`createMessage` removed, and JSON-RPC batch frames rejected. The Dart team's own Dart/Flutter MCP server (`dart mcp-server`) is built on it, which is a reasonable maturity signal.
- Sources: https://pub.dev/packages/dart_mcp · https://github.com/dart-lang/ai/blob/main/pkgs/dart_mcp/README.md · https://github.com/dart-lang/ai/blob/main/pkgs/dart_mcp/CHANGELOG.md · https://github.com/dart-lang/ai/blob/main/pkgs/dart_mcp/lib/src/api/tools.dart

### Alternative: `mcp_dart`
- **Version:** 2.4.2, published 2026-09-03, verified publisher leehack.com. About 216k downloads, 78 likes, 116 GitHub stars. It is a community package.
- Transports are stdio, Streamable HTTP and custom. It supports the 2026-07-28 protocol by default (`McpProtocol.stable`), with a `legacy` profile that negotiates 2025-11-25 down to 2024-10-07. It also has an experimental Tasks extension.
- It claims to pass all scored requirements in the official MCP conformance suite (alpha.11) and to interoperate with the TS SDK 2.2.0 and Python SDK 2.1.1.
- It is more feature-complete on the transport side and has a higher version number, but it has a single maintainer. **[UNVERIFIED]** I did not confirm `outputSchema`/`structuredContent` support from its README.
- Source: https://pub.dev/packages/mcp_dart · https://github.com/leehack/mcp_dart

**Recommendation:** use `dart_mcp` 0.5.2, pinned exactly. It has first-party backing and everything a local stdio server needs. Keep the MCP layer thin, with the tool registry in the core package, so a move to 0.6 or to `mcp_dart` touches one file.

Stdio hygiene: never `print()` to stdout from the server. Send logs to stderr or to MCP logging notifications.

---

## 2. SQLite

### `sqlite3` 3.7.0 (published 2026-09-30)
- **Native library:** since 3.0.0, SQLite is provided by a **build hook**. The package downloads prebuilt binaries from its GitHub releases, which include `sqlite3.x64.windows.dll`, arm64 and ia32 builds, and binaries for Linux, macOS, Android and iOS. Changelog 3.0.0: "drop your dependencies on `sqlite3_flutter_libs`". `sqlite3_flutter_libs` is now `0.6.0+eol`.
- **Hook options** go under `hooks: user_defines: sqlite3:` in pubspec. `source` can be `sqlite3` (default), `sqlite3mc` (encryption), `sqlcipher`, `system` (optional `name`, e.g. `winsqlite3`), `process`, `executable`, or a custom `source` (your own `sqlite3.c` plus `defines`). `url_pattern` mirrors the binary downloads, which helps offline CI. Per-OS maps are supported.
- **FTS5 is enabled in the default binaries**, along with RTREE, DBSTAT_VTAB, math functions, the session extension and the preupdate hook. Disabled: authorizer, declared types, deprecated APIs, progress callbacks, shared cache and trace. DQS=0, so **double-quoted string literals are errors**; watch for this when porting SQL. JSON functions are built into SQLite core since 3.38, so they are available.
- **Bundled SQLite version:** the changelog last names 3.53.4 (in sqlite3 3.5.1). **[UNVERIFIED]** whether 3.7.0 bundles a newer one; run `select sqlite_version()` to check.
- **Windows DLL dependencies:** I downloaded `sqlite3.x64.windows.dll` from release `sqlite3-3.7.0` (1.7 MB) and checked it with `llvm-objdump -p`. Its only import is **`KERNEL32.dll`**, so it needs no VC++ redistributable.
- **Flutter:** `flutter build windows` runs hooks. Hooks were introduced in Dart 3.10, and current Flutter stable 3.47.6 ships Dart 3.13.5. Flutter copies the DLL next to the runner exe. **[UNVERIFIED]** I did not run a local build; no Dart or Flutter SDK is installed on this machine.
- **CLI exe:** `dart compile exe` fails when hooks are present (https://dart.dev/tools/dart-compile; also dart-lang/sdk#62320). Use `dart build cli -t bin/assetweave_mcp.dart -o out` instead. That produces `out/bundle/bin/assetweave_mcp.exe` and `out/bundle/lib/sqlite3.dll`; the exe loads the DLL by a relative path, so keep `bin/` and `lib/` side by side. Per a user report, `dart build` has **no cross-compilation**, so build each OS on its own CI runner. **[UNVERIFIED]** The dart.dev page does not mark `dart build cli` as stable or experimental.
- **API notes:** `Database.updates` and `updatesSync` (update hook), `commits`, `rollbacks`, `busyHandler`, and `close()` (which replaces `dispose()`). All calls are **synchronous FFI**. In Flutter, run the DB on a background isolate (or use `sqlite_async`) so the UI thread never blocks on SQLite. A synchronous connection is fine in the MCP exe.
- Sources: https://pub.dev/packages/sqlite3 · https://github.com/simolus3/sqlite3.dart/blob/main/sqlite3/doc/hook.md · https://github.com/simolus3/sqlite3.dart/blob/main/sqlite3/CHANGELOG.md · https://dart.dev/tools/hooks · https://dart.dev/tools/dart-build · https://github.com/dart-lang/sdk/issues/62320

### `drift` 2.35.2 (published 2026-10-07; drift_dev 2.35.1)
- Depends on `sqlite3 ^3.4.0`, so it has the same hook and `dart build cli` constraint.
- **FTS5:** the virtual table has to be declared in a `.drift` file (`CREATE VIRTUAL TABLE ... USING fts5(...)`), and `fts5` must be enabled under `sqlite_modules` in the drift_dev options in `build.yaml`. `bm25`, `highlight` and `snippet` are usable in drift-file queries, and Dart helpers live in `package:drift/extensions/fts5.dart`. Triggers can be written in `.drift` files. Schema migrations come with tooling (schema dumps, step-by-step migrations, generated migration tests).
- **Multi-process:** drift's stream queries only see writes made through drift's own executor. Its isolate support covers isolates in **one process**. To see writes from the MCP process you must poll `data_version` yourself and call `markTablesUpdated`/`notifyUpdates`. This last part is my inference from the docs; the drift docs do not address multi-process.
- Source: https://pub.dev/packages/drift · https://drift.simonbinder.eu/sql_api/extensions/ · https://drift.simonbinder.eu/dart_api/streams

### `sqlite_async` 0.14.6 (PowerSync)
- An async wrapper over `sqlite3 ^3.5.0`. It uses WAL, runs one writer with a pool of readers in isolates, and offers `watch()` queries. The watches are single-process as well. It is a good GUI-side option if you want async without drift.
- Source: https://pub.dev/packages/sqlite_async

### Recommendation
**Use raw `sqlite3` in the pure-Dart core, with SQL migration files applied in a transaction and versioned by `PRAGMA user_version`.**
- Triggers and FTS5 are just SQL, so porting the existing schema is mechanical.
- There is no build_runner codegen in the core package that both exes share.
- The GUI wraps the core in a background isolate, or uses `sqlite_async` for reads.
- Choose drift only if typed queries and generated migration tests are worth the codegen.

### WAL and change detection
- Open each connection with `PRAGMA journal_mode=WAL; PRAGMA busy_timeout=5000; PRAGMA foreign_keys=ON; PRAGMA synchronous=NORMAL;`.
- Start every write transaction with **`BEGIN IMMEDIATE`**. A deferred transaction that upgrades from read to write can get `SQLITE_BUSY` (BUSY_SNAPSHOT) *without* the busy handler being invoked.
- **Detecting the other process's writes:** `PRAGMA data_version` "will be different if changes were committed to the database by any other connection in the interim". This works across processes. The value is per-connection and unchanged by that connection's own commits. Poll it about every 250–1000 ms from the GUI and re-query when it changes.
- A sqlite forum post notes the value only advances when it is read outside a held transaction. **[UNVERIFIED nuance]** Test this case.
- Alternatives are a change-log table (`changes(id, table, row_id, op)` filled by triggers, with the GUI reading `WHERE id > last_seen`) or an IPC ping. The trigger-fed change log pairs well with `data_version` because it tells you *what* changed.
- Sources: https://www.sqlite.org/wal.html · https://www.sqlite.org/pragma.html#pragma_data_version · https://www.sqlite.org/lang_transaction.html

---

## 3. Image decoding and hashing

### `image` 4.10.1 (published 2026-09-13; pure Dart; depends on `archive ^4.0.9`)
- **Formats:** read and write PNG (including APNG), GIF (including animated), WebP (including animated), JPEG, BMP, TIFF, TGA, ICO and PVR. Read-only: PSD, EXR and PNM.
- **PNG performance:** pixel processing is pure Dart. The inflate step uses `archive`'s `ZLibDecoder`, which on dart:io platforms delegates to the **native `ZLibCodec`** (verified in archive source: "In a 'dart:io' based platform, like Flutter, the native ZLibCodec will be used"). So zlib is native and filtering and unpacking are Dart. Expect roughly 5–20× slower than libpng or stb. **[UNVERIFIED: no official benchmarks; measure on representative sprite sheets.]** Run decodes in an isolate with `Isolate.run` or `Command().executeThread()`.
- **GIF, verified by reading `gif_decoder.dart` on main:**
  - Per-frame `x`, `y`, `disposal` and `duration` (in 1/100 s) are parsed. `decode()` sets `frameDuration = duration*10` ms and `loopCount` from NETSCAPE2.0. The default per-frame duration is 80 when no GCE is present.
  - **Compositing caveats:**
    - It chooses how to initialise each new canvas from the **current** frame's disposal value. Per the spec, it should use the previous frame's.
    - Disposal 2 clears the **whole** canvas instead of only the previous frame's rectangle.
    - Disposal 3 (restore to previous) is not implemented.
    - Output frames are **paletted**. When local colour tables differ, colours are remapped with `findColor`, which can be lossy.
    - The clear uses `fillRange(0, length-1, …)`, an off-by-one.
    - A zero delay stays 0. Browsers clamp delays of ≤10 ms to 100 ms.
  - **Recommendation:** call `GifDecoder().startDecode(bytes)` to get `info.frames` (geometry, disposal and duration), then `decodeFrame(i)` for each raw sub-image, and composite into RGBA yourself with spec-correct disposal (about 60 lines). Golden-test against a browser-rendered reference.
- **Limits:** there is no built-in max-dimension or decompression-bomb guard. Read the header first (`PngDecoder().startDecode(bytes)` returns width and height without decoding) and reject anything over a cap, e.g. 8192² or 64 MP. Memory use is width × height × channels × bytes per channel, and 16-bit PNGs stay at 16 bits per channel.
- **Alternatives:**
  - Inside Flutter only, `dart:ui` `instantiateImageCodec` uses Skia/Impeller's native codecs. It is much faster and handles GIF/APNG correctly, but it is **not available in the console exe**, so the core cannot depend on it.
  - `image_size_getter` 2.4.1 reads headers only.
  - FFI to libspng/stb_image through a build hook gives native speed but adds a native dependency.
- Sources: https://pub.dev/packages/image · https://github.com/brendan-duncan/image/blob/main/lib/src/formats/gif_decoder.dart · https://github.com/brendan-duncan/archive/blob/main/lib/src/codecs/zlib_decoder.dart

### Hashing: `crypto` 3.0.7 (published 2025-11-04)
- Streaming SHA-256: `final digest = await sha256.bind(File(p).openRead()).first;`. `Hash` is a `Converter`, so `bind` works.
- Alternatively, use `sha256.startChunkedConversion(AccumulatorSink<Digest>())` (from `package:convert` 3.1.2) and call `add` for each chunk, then `close()`.
- Pure Dart: roughly 100–300 MB/s on desktop. **[UNVERIFIED estimate]** This is fine for game assets.
- The package notes that support is "best effort" and the code has not been security-audited. That is irrelevant for content addressing.
- Source: https://pub.dev/packages/crypto

---

## 4. Flutter desktop on Windows

- **Flutter stable:** **3.47.6** (2026-10-01, Dart 3.13.5). Earlier releases: 3.47.5 on 2026-09-18 and 3.47.0 in mid-2026. Source: https://storage.googleapis.com/flutter_infra_release/releases/releases_windows.json
- **File and folder pickers:**
  - `file_selector` 1.1.0 (flutter.dev, first party) provides `openFile`, `openFiles`, `getDirectoryPath`, `getDirectoryPaths` and `getSaveLocation`, and needs Windows 10+. **Recommended.**
  - `file_picker` 13.1.0 (2026-09-15) is the popular third-party alternative.
- **Drag and drop from Explorer:**
  - **`desktop_drop` 0.8.4** (mixin.dev, 2026-09-01) offers a `DropTarget` widget. A `DropItem` is an `XFile` whose path can be a file **or a directory**. It covers Windows, macOS and Linux, and on Linux the 0.8.1 portal support makes Flatpak/Snap sources work. It is simple, has no Rust dependency, and is **recommended**.
  - `super_drag_and_drop` 0.9.1 (nativeshell.dev, 2025-06-11, 16 months stale; 0.10.0-dev.2 is a prerelease) is Rust-based and downloads precompiled binaries if Rust is absent. It supports drag-out and virtual files. Use it only if you need to drag *out* to Explorer or Godot.
  - **Pitfall:** if the app runs **elevated**, Windows UIPI blocks drops from a non-elevated Explorer. This is a standard Win32 behaviour and not specific to the package. **[not re-verified]**
- **Window management:**
  - `window_manager` 0.5.2 (leanflutter, 2026-07-04) handles size, min size, title, centring, close interception and the title bar.
  - `bitsdojo_window` was last released in 2023 and is stale.
- **Single instance:** see §6.
- **`flutter build windows` output:** `build\windows\x64\runner\Release\`. The docs show `build\windows\runner\Release` and note that some toolchains insert `x64`. It contains:
  - `<app>.exe` and `flutter_windows.dll`
  - plugin DLLs, including `sqlite3.dll` via the hook
  - `data\app.so`, `data\icudtl.dat` and `data\flutter_assets\`
- **Clean-machine requirements:** the Flutter docs say to ship the **VC++ runtime**. Either copy `msvcp140.dll`, `vcruntime140.dll` and `vcruntime140_1.dll` app-locally next to the exe (Microsoft supports this "application-local" deployment), or require the VC++ 2015–2022 redistributable. **Zip the Release folder plus those three DLLs.** Test in **Windows Sandbox**, which is a clean image.
  - **[UNVERIFIED]** Whether `dart build cli` executables need the VC++ runtime. I believe the Dart AOT runtime is statically linked against the CRT and imports only system DLLs, but I could not check because no Dart SDK is installed locally. Check with `dumpbin /dependents` or `llvm-objdump -p`.
- Sources: https://docs.flutter.dev/platform-integration/windows/building · https://pub.dev/packages/file_selector · https://pub.dev/packages/desktop_drop · https://pub.dev/packages/super_drag_and_drop · https://pub.dev/packages/window_manager

---

## 5. Packaging and signing

| Option | Unsigned behaviour | Notes |
|---|---|---|
| **Zip (portable)** | When extracted with Explorer, the files inherit Mark-of-the-Web. Launching the exe by double-click shows SmartScreen "Windows protected your PC", and the user must choose More info → Run anyway. Users can also "Unblock" the zip in its Properties before extracting. | Simplest. This is what the Flutter docs list as "your own zip file". Needs no admin rights. The app must store data in the user profile and **not** next to the exe, because the folder may be read-only, e.g. under Program Files. |
| **Inno Setup** | The unsigned installer gets the SmartScreen prompt, and installed exes are then free of MOTW. | Adds Start-menu entries and an uninstaller. It also does not help the reputation problem. |
| **MSIX** | **Cannot be installed unsigned.** It needs a certificate trusted by the machine; a self-signed one must be imported into Trusted Root, which is for testing only. Store distribution is the exception, because the Store signs the package. | Sandboxing and virtualised AppData can complicate a CLI that agents launch by path. **Avoid MSIX for v1.** |

- **SmartScreen:**
  - Reputation is per file hash and per signing certificate. Since about August 2024, **EV certificates no longer bypass it**: OV and EV are treated the same and both build reputation over time.
  - SmartScreen's file check is triggered by shell launches of MOTW files. **[UNVERIFIED]** Whether `CreateProcess` launches by agents trigger SmartScreen for the MCP exe. In my understanding they usually don't.
  - **Smart App Control** (Windows 11, on some clean installs) blocks unsigned or unknown apps, with **no per-app override** documented in Microsoft's FAQ; the only ways out are signing or turning SAC off for the whole system. This is the strongest argument for signing. Source: https://support.microsoft.com/kb/5008908
- **Signing options:**
  - **Azure Artifact Signing** (formerly Trusted Signing). Basic tier: 5,000 signatures a month, about **US$9.99 a month**. That price comes from a third-party post; the official page renders "$-". Premium: 100,000 signatures a month. It needs a paid Azure subscription, is not pro-rated, and issues short-lived certificates from Microsoft's HSM. It works with SignTool and GitHub Actions. **Public Trust is available to organizations in the US, CA, EU, UK, AU, NZ, JP, KR, SG, CH, NO and IL. Individual developers must be in the US or Canada.** An EU individual would therefore need a registered business entity. It does not issue EV certificates.
  - **SignPath Foundation:** free for OSS projects. The certificate is issued in SignPath Foundation's name, and the build must come from the public repo on CI.
  - **Certum Open Source Code Signing:** about €25–70 a year, per a third-party forum and resellers. **[UNVERIFIED price]** The key lives on a smartcard or in the SimplySign cloud HSM. Standard Certum OV is roughly €109–169 a year.
  - **Commercial OV:** about US$200–400 a year. Since June 2023, keys must be on an HSM or token. **[approximate]**
- Sources:
  - https://learn.microsoft.com/en-us/azure/artifact-signing/quickstart
  - https://learn.microsoft.com/en-us/azure/artifact-signing/faq
  - https://azure.microsoft.com/en-us/pricing/details/artifact-signing/
  - https://www.itwriting.com/blog/?p=12462
  - https://www.todesktop.com/blog/posts/windows-apps-psa-ev-certs-do-not-grant-immediate-reputation-anymore
  - https://knowledge.digicert.com/alerts/ev-signed-application-showing-microsoft-defender-smartscreen-warnings
  - https://signpath.org/
  - https://en.delphipraxis.net/topic/15454-cheapest-codesign-149-anyone-used-this/

**Recommendation:** v1 ships as a zip with a README explaining the "More info → Run anyway / Unblock" step. In parallel, apply to SignPath Foundation (if open source) or set up Artifact Signing through a business entity. Revisit Inno Setup once the build is signed.

---

## 6. GUI and MCP exe sharing one DB; single instance; "GUI + CLI in one zip"

- **Sharing the DB is safe:** SQLite WAL supports concurrent readers plus one writer **across processes on the same host**. It needs the `-wal` and `-shm` files next to the DB and does **not work on network filesystems**. Keep the DB under `%LOCALAPPDATA%\AssetWeave\` (or `XDG_DATA_HOME`, or `~/Library/Application Support`), never on a network share, and avoid cloud-synced folders (OneDrive, Dropbox).
- **Windows pitfalls:**
  1. Antivirus and indexer scanners briefly lock new files. Use `busy_timeout` and retry file renames.
  2. Open files cannot be deleted or renamed on Windows. Close every connection before restore or "reset DB" operations, and coordinate through the DB, e.g. a maintenance flag.
  3. Don't copy the DB file while it is in use. Use `VACUUM INTO` or the backup API.
  4. Both processes must open the DB with the same pragmas. A `journal_mode=WAL` setting is persistent once set.
  5. Every process needs write access to the `-shm` file, including read-only ones.
  6. Long-lived read transactions in the GUI cause checkpoint starvation, and the WAL grows. Keep read transactions short.
- **Multiple MCP instances:** each agent session spawns its own MCP exe, so expect *N* MCP processes plus the GUI. That is fine with WAL plus `BEGIN IMMEDIATE` plus `busy_timeout`.
- **Single-instance GUI, cross-platform without a Windows-only mechanism:**
  - Take an exclusive `RandomAccessFile.lock(FileLock.exclusive)` on `<datadir>/gui.lock`. It maps to LockFileEx on Windows and fcntl on POSIX, and the OS releases it when the process dies.
  - Write the GUI's loopback port into a sidecar file, so a second launch can connect over `127.0.0.1` and send "focus/open <path>".
  - Windows locks are mandatory, so lock a dedicated file and never the DB.
  - `windows_single_instance` 1.2.0 is Windows-only. `flutter_single_instance` 1.7.0 also exists. **[UNVERIFIED]** I did not check its implementation.
- **"GUI + CLI in one zip" precedents:**
  - **Godot** ships `Godot_v4.x_win64.exe` (GUI subsystem) next to `Godot_v4.x_win64_console.exe` (a console wrapper).
  - **VS Code** ships `Code.exe` plus `bin\code.cmd`.
  - **Blender** and others ship a console-subsystem launcher.
  - The underlying reason: a Windows GUI-subsystem exe (the Flutter runner) has no usable stdio for MCP. A separate **console-subsystem** exe built by `dart build cli` is the correct design.
- **Proposed zip layout:**
  ```
  AssetWeave/
    AssetWeave.exe  flutter_windows.dll  sqlite3.dll  <plugin dlls>  msvcp140.dll vcruntime140*.dll
    data/...
    mcp/bin/assetweave-mcp.exe
    mcp/lib/sqlite3.dll
  ```
  The `bin/` + `lib/` pair must stay together. There will be two copies of `sqlite3.dll`, which is harmless. The DB is not in the zip.
- Sources: https://www.sqlite.org/wal.html · https://api.dart.dev/dart-io/RandomAccessFile/lock.html · https://pub.dev/packages/windows_single_instance

---

## 7. How MCP clients find project-level servers

| Client | Project file | Format | Trust and approval |
|---|---|---|---|
| **Claude Code** | `.mcp.json` at the project root (`claude mcp add --scope project`) | `{"mcpServers":{"assetweave":{"type":"stdio","command":"…","args":[…],"env":{…}}}}`. `${VAR}` and `${VAR:-default}` are expanded in command, args and env. `${CLAUDE_PROJECT_DIR:-.}` works for project stdio servers only with a default. | **Interactive sessions prompt to approve each project server.** Settings `enableAllProjectMcpServers`, `enabledMcpjsonServers` and `disabledMcpjsonServers` control this, and approvals committed in a repo's `.claude/settings.json` are ignored in an untrusted folder. `claude -p` and the SDK load project servers **without prompting**. `claude mcp reset-project-choices` resets the choices. |
| **Codex CLI** | `~/.codex/config.toml`, plus project `.codex/config.toml` **only for trusted projects**. It does **not** read `.mcp.json` as a server source. | `[mcp_servers.assetweave]` with `command`, `args`, `env`, `env_vars`, `cwd`, `startup_timeout_sec` (default 10), `tool_timeout_sec` (default 60), and `enabled_tools`/`disabled_tools`. Register with `codex mcp add assetweave -- <exe>`. | Project config requires the project to be trusted. Per-server `default_tools_approval_mode` (`auto`, `prompt`, `writes`, `approve`) and per-tool `tools.<t>.approval_mode`. Mark read-only tools with the MCP `readOnlyHint` annotation so `writes` mode only prompts for mutations. |
| **Cursor** | `.cursor/mcp.json` (project), `~/.cursor/mcp.json` (global) | `mcpServers` with `type:"stdio"`, `command`, `args`, `env` and `envFile`. Interpolates `${workspaceFolder}`, `${userHome}`, `${env:NAME}` and `${/}`. | The docs do not describe a project-server approval gate. Servers can be toggled in settings, and **each tool call needs approval by default**. |
| **Gemini CLI** | `.gemini/settings.json` (project), `~/.gemini/settings.json` (user) | `mcpServers` with `command`, `args`, `env` (`$VAR`), `cwd`, `timeout` (ms), `trust` (bypasses confirmations), `includeTools`/`excludeTools`. `gemini mcp add -s project` is the default scope. | Folder trust is **off by default**. When `security.folderTrust.enabled` is on, untrusted folders ignore project settings and **don't connect MCP servers**. **Note:** as of 2026-06-18, Gemini CLI stopped serving free, AI Pro and Ultra accounts; only enterprise and API-key users remain. |
| **Antigravity CLI (`agy`)**, Gemini CLI's successor | `.agents/mcp_config.json` (workspace), `~/.gemini/config/mcp_config.json` (global) | `mcpServers` with `command`, `args`, `env`, `cwd`. Remote servers use `serverUrl`. | Tools without configuration run in "Ask" mode. **[UNVERIFIED]** whether project servers need a trust step. |

- **Practical guidance for the wizard:**
  - Write per-client files with the **absolute path** to `assetweave-mcp.exe`, and pass the project root explicitly (e.g. `args: ["--project", "<abs path>"]`), because the client's working directory is not guaranteed.
  - Absolute paths make `.mcp.json` non-portable for teams. Either offer a user-scope registration (`claude mcp add --scope user`, `codex mcp add`), or use an env var: `${ASSETWEAVE_HOME}` in Claude Code, `${env:ASSETWEAVE_HOME}` in Cursor.
  - Tell the user that Claude Code will ask for approval and that Codex needs the project trusted.
- Sources:
  - https://code.claude.com/docs/en/mcp
  - https://learn.chatgpt.com/docs/extend/mcp?surface=cli (developers.openai.com/codex/mcp redirects here)
  - https://cursor.com/docs/context/mcp
  - https://geminicli.com/docs/tools/mcp-server/
  - https://geminicli.com/docs/cli/trusted-folders/
  - https://antigravity.google/docs/mcp?tab=cli
  - https://amux.io/guides/gemini-cli-to-antigravity-cli/ (secondary source for the Gemini CLI shutdown)

---

## 8. Godot 4.x integration

- **Current versions:** 4.7.2-stable (2026-08-18) and 4.7.1 (2026-07-14), with 4.7-stable on 2026-06-18 and 4.6.3 on 2026-05-20. The docs are at 4.7.
- **Import model:**
  - Godot writes `<file>.png.import` next to each source file. It holds the importer, the `uid=` and the params, and should be committed. Imported data goes to `res://.godot/imported/`, which should not be committed.
  - Godot reimports when the source file's MD5 changes or the cache is missing.
  - Project-wide import defaults live under Project Settings → Import Defaults. For pixel art, texture filtering is a project setting (`rendering/textures/canvas_textures/default_texture_filter`), not an import setting.
- **Writing into `res://` while the editor is open:**
  - The editor calls `EditorFileSystem::scan_changes()` on **`NOTIFICATION_APPLICATION_FOCUS_IN`**. When the editor setting `interface/editor/behavior/import_resources_when_unfocused` is enabled (default **false**), it also rescans on a 0.5 s timer while unfocused. Verified in `editor/editor_node.cpp` and `editor_settings.cpp` at 4.7.2.
  - So external writes are picked up when the user switches back to Godot, and new PNGs get `.import` files at that point.
  - To make writes safe, write to a temp name *outside* the recognised extensions (e.g. `foo.png.tmp`), then do an atomic rename to `foo.png`. That way a scan never sees a half-written file.
  - Don't overwrite a `.tres`/`.tscn` that is **open in the editor**. The editor keeps its in-memory copy and may save over yours, or ask the user to reload. **[behaviour partly UNVERIFIED]**
  - Don't hand-write `.import` files unless you also want to set importer params. If you do, omit `uid`, or generate a valid one, and let Godot fill in `dest_files`.
  - For CI or headless use, `godot --headless --import` ("Starts the editor, waits for any resources to be imported, and then quits") is verified in `main/main.cpp` at 4.7.2.
- **SpriteFrames `.tres` basics.** Serialised keys were verified in `scene/resources/sprite_frames.cpp`:
  ```
  [gd_resource type="SpriteFrames" format=3 uid="uid://<optional>"]

  [ext_resource type="Texture2D" path="res://art/hero/run_0.png" id="1_a"]
  [ext_resource type="Texture2D" path="res://art/hero/run_1.png" id="2_b"]

  [resource]
  animations = [{
  "frames": [{"duration": 1.0, "texture": ExtResource("1_a")}, {"duration": 1.0, "texture": ExtResource("2_b")}],
  "loop": true,
  "name": &"run",
  "speed": 10.0
  }]
  ```
  - Each animation needs `name`, `speed` (FPS), `loop` and `frames`. Each frame needs `texture` and `duration`; duration is a *relative* multiplier with a minimum clamp. A GIF's per-frame delay can be mapped as `speed = 1000/base_ms` and `duration = delay_ms/base_ms`.
  - **4.7 change:** `loop` became an int `LoopMode` (0 none, 1 linear, 2 ping-pong). The loader does `(int)loop`, so writing `true` or `1` works on 4.4–4.7. Use `true` for compatibility unless you need ping-pong.
  - **`load_steps`** was written by 4.4 and 4.5 but dropped in 4.6+. Omit it; it is optional.
  - `uid` on `ext_resource` is optional. Godot falls back to `path`, and adds the uid when it re-saves the file. Frames can also be `AtlasTexture` sub-resources (`[sub_resource type="AtlasTexture" id=…]` with `atlas = ExtResource(..)` and `region = Rect2(x, y, w, h)`) for sprite sheets.
- **Detecting a project:** look for `project.godot` and read the `config_version=5` line under `[application]`, which means Godot 4.x.
- Sources:
  - https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/import_process.html
  - https://docs.godotengine.org/en/stable/classes/class_spriteframes.html
  - https://github.com/godotengine/godot/blob/4.7.2-stable/scene/resources/sprite_frames.cpp
  - https://github.com/godotengine/godot/blob/4.7.2-stable/editor/editor_node.cpp
  - https://github.com/godotengine/godot/blob/4.7.2-stable/main/main.cpp

---

## Package version table (pub.dev API, 2026-10-08)

| Package | Version | Published | Note |
|---|---|---|---|
| dart_mcp | 0.5.2 | 2026-06-29 | experimental; 0.6.0-wip is breaking |
| mcp_dart | 2.4.2 | 2026-09-03 | alternative |
| sqlite3 | 3.7.0 | 2026-09-30 | build hook; FTS5 on |
| sqlite3_flutter_libs | 0.6.0+eol | 2026-02-15 | **EOL, do not use** |
| drift / drift_dev | 2.35.2 / 2.35.1 | 2026-10-07 / 09-30 | |
| sqlite_async | 0.14.6 | 2026-10-06 | |
| image | 4.10.1 | 2026-09-13 | |
| archive | 4.3.0 | 2026-09-13 | |
| crypto / convert | 3.0.7 / 3.1.2 | 2025-11-04 / 2024-10-16 | |
| file_selector | 1.1.0 | 2025-11-21 | first party |
| file_picker | 13.1.0 | 2026-09-15 | |
| desktop_drop | 0.8.4 | 2026-09-01 | |
| super_drag_and_drop | 0.9.1 | 2025-06-11 | stale-ish, Rust |
| window_manager | 0.5.2 | 2026-07-04 | |
| windows_single_instance | 1.2.0 | 2026-06-16 | Windows-only |
| path_provider | 2.1.6 | 2026-06-15 | Flutter-only; not usable in the console exe, so compute data dirs in the core from env vars |
| Flutter stable | 3.47.6 | 2026-10-01 | Dart 3.13.5 |
| Godot | 4.7.2 | 2026-08-18 | |

## Open items to verify by building
1. Run `dart build cli` with `sqlite3` 3.7.0 on Windows, then check the bundle layout, that the exe runs from a different working directory, and the exe's DLL imports (does it need VC++?).
2. Confirm that `flutter build windows` places `sqlite3.dll` in the Release folder, and that the runner launches in Windows Sandbox with app-local VC++ DLLs.
3. Test cross-process `PRAGMA data_version` polling between the two exes, including the transaction nuance.
4. Benchmark `image` PNG decode at 1k, 2k and 4k sizes, and test GIF compositing against browser reference frames.
5. Run the `dart_mcp` stdio server under Claude Code, Codex CLI and Cursor on Windows. Check the negotiated protocol version and how `structuredContent` renders.
