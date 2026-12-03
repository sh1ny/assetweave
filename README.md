# AssetWeave

AssetWeave is a local Windows workbench for game artwork. Keep generated art with its prompt and source images, compare candidates, and send the selected file to a game project. AssetWeave keeps a record of what you select; it doesn't generate art.

The first release targets Darksail and Godot. A Flutter app and a command-line MCP server will share one library on disk. Neither needs an HTTP server or a browser. The Dart version starts with a new library instead of importing data from the TypeScript prototype.

- [Roadmap](ROADMAP.md): what's planned for version 1 and what comes later.
- [Design](DESIGN.md): how the app, MCP server, and shared library fit together, including the architecture decisions in §7.
