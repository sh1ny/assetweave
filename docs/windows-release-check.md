# Check a Windows release candidate

Run this check once per release candidate. Windows CI verifies the ZIP with
both executables' automated checks. Windows Sandbox checks the download on
a clean system without relying on the build runner's installed runtimes.

## Start a clean sandbox

1. Enable [Windows Sandbox](https://learn.microsoft.com/en-us/windows/security/application-security/application-isolation/windows-sandbox/windows-sandbox-install)
   on a supported Windows x64 host. Do not install Dart, Flutter, or the Visual
   C++ Redistributable in the sandbox.
2. Download `AssetWeave-<version>-windows-x64.zip` from a successful Windows CI
   run for a push to `main`. A ZIP with `-pr-<number>` in its name is a pull request
   test build, not a release copy. Use it only when checking that PR as a
   maintainer. Record the run URL and the SHA-256 from `Get-FileHash` for
   the ZIP.
3. Create `C:\AssetWeave-Sandbox-Input` on the host. Put only the ZIP in it. If
   you use a different absolute path, edit `<HostFolder>` in
   [`assetweave-release.wsb`](assetweave-release.wsb) to match.
4. Open the `.wsb` file. The input folder appears read-only at `C:\ReleaseInput`.
   Copy the ZIP into the sandbox's Downloads folder before opening it. Networking
   is off and the sandbox cannot write to the host folder.

## Check the downloaded build

- Follow `README-FIRST.txt` and extract the ZIP into a writable folder whose
  path contains a space. Verify that `AssetWeave.exe`, the app-local DLLs and
  `data/` are together. Check that `mcp\bin\assetweave-mcp.exe` and
  `mcp\lib\sqlite3.dll` retain their paths. Record any Windows warning and
  whether the documented choices are available. Do not change the sandbox's
  security policy to make a blocked build pass.
- Open `AssetWeave.exe`. Check that setup opens at Welcome, accept the
  default library, and finish without a game. The workbench should open
  with an empty Projects list. A DLL error dialog or missing workbench is
  a failure.
- In a PowerShell window outside the extracted folder, run the MCP check by
  absolute path, substituting your actual path. It should report `ok` and exit 0:

  ```powershell
  & 'C:\Users\WDAGUtilityAccount\Downloads\AssetWeave 0.1.0\mcp\bin\assetweave-mcp.exe' --self-test
  $LASTEXITCODE
  ```

- Close AssetWeave and Windows Sandbox. Record the guest Windows version,
  what launched, and any warnings or errors with the candidate SHA-256.
  Closing the sandbox removes its files and temporary profile.

## M1 milestone close: share a library with Claude Code

Use the same ZIP on a Windows machine without the Dart or Flutter SDK. You
need Claude Code with a working sign-in and network access. Use a separate
test machine or a fresh sandbox with networking enabled for this part. Start
with an empty default library and do not use a production library.

1. Start `AssetWeave.exe`. Finish setup without a game and leave the empty
   Projects list open.
2. In a scratch Claude Code working directory, register the extracted MCP
   executable with its absolute path. With no `--library` argument or
   `ASSETWEAVE_DATA_DIR` override, both programs use the same default library.

   ```powershell
   claude mcp add --transport stdio --scope local assetweave -- 'C:\AssetWeave 0.1.0\mcp\bin\assetweave-mcp.exe'
   ```

3. Start Claude Code from that directory and ask it to use
   `catalog_create_project` to create a project named `M1 release check`.
4. Confirm the new project appears in AssetWeave without restarting or
   refreshing the app. Record the result at milestone close.

## M2 milestone close: set up a game and agents

Use an extracted release and a scratch Godot 4 project on a fixed local
drive. Do not use a production library or agent configuration.

1. Start with no library pointer. On the Library page, pick a refused
   location and confirm that the reason is visible and the primary button
   does not advance. Pick an empty folder that passes the checks and accept it.
2. Select the game folder, choose the default `res://art/` export folder,
   then quit before Finish. Reopen AssetWeave and verify that the draft
   resumes and that setup has not added files to the game folder.
3. Select Claude Code, OMP, and Codex. Finish and open the workbench.
   Check the selected project and connected chip. Start each client in
   the game folder, follow its usual approval or trust prompt, and check
   that it can read the project's AssetWeave context.
4. Extract the release to a different directory and run it there. Check
   that startup offers Repair without changing the configs. Choose Repair
   and confirm that only the MCP executable path in each saved entry
   changes.
5. Close the clients and move the scratch game folder. The next status
   check should show Disconnected. Use the chip to relink the same project.
   Run setup from Settings and cancel an unapplied draft. No game files or
   settings from that draft should be applied.
