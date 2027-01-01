AssetWeave for Windows x64

Before upgrading an existing library

Close AssetWeave and stop all agents that use the library. Back up the
entire closed library folder to a separate location. Opening it with
either new program upgrades the catalog to version 8. Older versions
cannot open it afterward.

Update both the app and the MCP server before restarting the agents.
To go back, close both programs and restore the backup to a separate
folder. Keep the upgraded folder: the backup lacks later captures.

Open AssetWeave

1. In File Explorer, right-click the ZIP and choose Extract All. Pick a
   folder you can write to. Keep the extracted files together.
2. Open the extracted folder and double-click AssetWeave.exe. Windows 10
   and 11 x64 can run this build without an installer, administrator
   rights, Dart, or Flutter.

On first launch, setup asks where to keep the library. You can connect a
game folder and set up coding agents now or later from Settings.

The default library lives in %LOCALAPPDATA%\AssetWeave, outside the
extracted folder. To update, extract the new ZIP to a new folder. When
AssetWeave offers to repair saved agent registrations, choose Repair to
update the executable path. If you configured an MCP client by hand,
update its command to point to mcp\bin\assetweave-mcp.exe in the new
folder. Keep mcp\bin and mcp\lib together.

If AssetWeave refuses a library folder

Use a folder on a fixed local drive, outside the extracted ZIP, OneDrive,
and other synced folders. The parent folder must already exist.

To move an existing library, close AssetWeave and stop the agents using
it before moving the folder. Set ASSETWEAVE_DATA_DIR to the new absolute
path before restarting AssetWeave or your agent client. If the MCP config
sets --library, update that path too; it takes precedence.

If Windows warns about the download

This ZIP is unsigned. Continue only if you downloaded it from a source
you trust. If Windows SmartScreen shows "Windows protected your PC",
choose More info, then Run anyway, if Windows offers that choice.

Before extracting a trusted ZIP, you can also right-click the ZIP,
choose Properties, select Unblock if it appears, and apply the change.

Smart App Control or your organization's policy can block unsigned
apps without offering Run anyway. Do not turn off those protections.
Ask your administrator about the policy, or wait for a signed build.
