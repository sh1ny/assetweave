# Tasks

## Test map

| Requirement | Scenario | Test file or check | Test name or evidence | State |
|---|---|---|---|---|
| Build the portable Windows release | Assemble the Windows release | `tool/test/release_zip_test.dart` and Windows CI | ZIP round trip keeps the desktop assets and MCP layout | green |
| Build the portable Windows release | A release input is missing | `tool/test/release_zip_test.dart` | missing runtime input fails without a ZIP | green |
| Build the portable Windows release | An MCP native asset depends on Visual C++ | `tool/test/release_zip_test.dart` and assembly call order | MCP native asset cannot depend on the executable runtime folder; assembly calls the guard before writing the ZIP | green |
| Verify the distributed executables on every Windows CI build | Verify and upload the new ZIP | [Windows CI](https://github.com/sh1ny/assetweave/actions/runs/47395143910) | Verified the extracted ZIP on `ef0346c` and uploaded the [PR test artifact](https://github.com/sh1ny/assetweave/actions/runs/47395143910/artifacts/15876030470) | green |
| Verify the distributed executables on every Windows CI build | An archive fails a release check | `tool/test/release_zip_test.dart` | incomplete ZIP is rejected before launch; nonzero child exit rejects verification | green |
| Run an isolated desktop smoke test | Render with a temporary library | `apps/assetweave_app/test/desktop_smoke_test.dart` and Windows CI | waits for render and close, then deletes the temporary library; extracted desktop `--smoke` succeeds without changing configured catalog | green |
| Run an isolated desktop smoke test | A smoke launch cannot finish | `apps/assetweave_app/test/desktop_smoke_test.dart`, `tool/test/release_zip_test.dart` | open, render, and close failures return distinct statuses; expiry kills and awaits the child | green |
| Explain how to run an unsigned build | Start from an extracted ZIP | Windows CI and Sandbox checklist | verify the archived `README-FIRST.txt`; open the app using its steps during a release candidate run | n/a (artifact check and operator instructions) |
| Explain how to run an unsigned build | Windows warns about an unsigned download | Windows Sandbox checklist | compare warning text and choices with Microsoft documentation; record actual behavior on the release candidate | n/a (Windows policy and user instructions) |

## 1. Desktop smoke mode

- [x] 1.1 Add lifecycle tests for readiness, teardown order, and distinct failure statuses. Run `flutter test --no-pub test/desktop_smoke_test.dart` and observe failure before the smoke implementation exists.
- [x] 1.2 Implement `--smoke` and the runner fallback status (C3). Keep the normal workbench startup path. Run the new lifecycle tests and the workbench, session, and core-host caller tests.

## 2. Package and verify the Windows release

- [x] 2.1 Check A1 and A3 against the pinned Dart source and an actual built MCP bundle, and A2 against the resolved production dependency graph and license paths. Record the import findings in the group commit. Add failing ZIP layout, rejected artifact, and event-driven child hang tests and run `dart test tool/test/release_zip_test.dart` before implementing assembly.
- [x] 2.2 Install app-local MSVC runtime DLLs, assemble the release, retain the MCP bundle layout (C1, C4), and write the pinned dependency notices. Run the release ZIP tests and the existing failed native build and clean-machine script tests.
- [x] 2.3 Implement `--verify`, including the configured-library seeder, ZIP extraction, PE audit, both check modes and the loaded-module probe. Wire the Windows workflow to upload the verified ZIP (C2). Keep the existing compiled MCP tests. Run the release ZIP tests and verify a native build locally only if the heavy build slot is available; verify on PR CI before archiving.
- [x] 2.4 Write `README-FIRST.txt` and the Windows Sandbox and M1 close instructions (C5). Edit with `ce-noslop` mode:edit. Update README, CONTRIBUTING, and DESIGN §22 to match the shipped behavior. Verify the archive includes the first-run instructions and the documented paths match the ZIP.

## Workflow follow-up

- Run Claude pre-ship review. Open and watch the PR as KintsugiBot; request Codex and KintsugiReview as sh1ny. Confirm the verified ZIP artifact on the reviewed code head, then archive on the PR branch. The owner merges and runs the interactive M1 clean-machine check at milestone close.
