# Contributing to AssetWeave

AssetWeave is a local Windows workbench for game artwork. It keeps generated art with its prompts and source images so you can compare candidates and send the one you choose to a game project.

The Dart and Flutter rewrite is in progress. The [TypeScript prototype](https://github.com/sh1ny/assetweave/tree/a8b9bef) shows how the old version behaved. The rewrite doesn't read prototype data or use its protocol.

## Ways to help

- Use the [bug form](https://github.com/sh1ny/assetweave/issues/new?template=bug.yml) to say what went wrong. If you can, include the steps, the commit or version, and your Windows version. Use the [docs form](https://github.com/sh1ny/assetweave/issues/new?template=docs.yml) for missing or incorrect docs.
- Check the [roadmap](ROADMAP.md) before proposing a feature. In the [feature form](https://github.com/sh1ny/assetweave/issues/new?template=feature.yml), describe what you're trying to do and what's in the way.
- Send a pull request directly for a typo or small fix. Open an issue first for a feature, a new dependency, or a change to the MCP protocol or on-disk library format.
- Report security problems privately as described in [SECURITY.md](SECURITY.md).

## How the project is planned

[ROADMAP.md](ROADMAP.md) lists the milestones. Maintainers use [Specwright](https://github.com/sh1ny/specwright) and [OpenSpec](https://github.com/Fission-AI/OpenSpec) to plan larger work in `openspec/changes/`. You don't need either tool to contribute. Describe your proposal in an issue before editing the specs.

## Setup on Windows

Install [mise](https://mise.jdx.dev/) and Visual Studio with the **Desktop development with C++** workload and Windows SDK support. From the repository root, run:

```powershell
mise install
mise exec -- flutter pub get --enforce-lockfile
mise exec -- dart format --output=none --set-exit-if-changed packages apps tool
mise exec -- dart analyze --fatal-infos
```

`mise exec` uses the pinned Flutter SDK and the Dart SDK it includes. Run the tests that cover your change:

| Working directory | Command |
| --- | --- |
| Repository root | `mise exec -- dart test tool/test` |
| `packages/assetweave_core` | `mise exec -- dart test` |
| `apps/assetweave_mcp` | `mise exec -- dart test` |
| `apps/assetweave_app` | `mise exec -- flutter test --no-pub --timeout 5m` |

If the core package has no tests, skip its test command. The [README](README.md#develop-on-windows) shows how to build and verify the Windows release ZIP. Run the [Windows Sandbox check](docs/windows-release-check.md) once per release candidate.

## Making a change

- Branch from `main` and keep each pull request to one change. Use [Conventional Commits](https://www.conventionalcommits.org/), for example `fix(mcp): send diagnostics to stderr`.
- Keep shared library rules in `packages/assetweave_core`, which doesn't depend on Flutter. The app and MCP server both use the core.
- Add or update tests for behavior you change. For work that depends on another process, wait for the expected result instead of sleeping for a fixed time.

## Pull requests

Say what changed and why, link the issue or OpenSpec change if there is one, and list the checks you ran. Say what you couldn't test. Add screenshots for changes to the app's interface.

Windows CI analyzes the workspace, runs tests, and uploads the ZIP after both extracted executables pass their release checks. A maintainer reviews and merges.

## Licence

Contributions are accepted under the [Apache License 2.0](LICENSE). No contributor licence agreement is required.
