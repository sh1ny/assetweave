# Tasks

## Test map

All tests below are in `packages/assetweave_core/test/agent_config_test.dart`.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Register the selected clients | Write all four project configs | `agent_config_test.dart` | writes four native client configs | green |
| Register the selected clients | Preserve options on an existing AssetWeave entry | `agent_config_test.dart` | updates only launcher fields in existing entries | green |
| Register the selected clients | Stop one client without stopping the rest | `agent_config_test.dart` | isolates a selected client failure | green |
| Register the selected clients | Reject invalid launch paths and project IDs | `agent_config_test.dart` | refuses invalid shared inputs without writes | green |
| Register at user scope only by request | Register against the selected user config | `agent_config_test.dart` | writes only explicit user configs | green |
| Register at user scope only by request | Keep a global registration for another project | `agent_config_test.dart` | refuses to retarget an existing user registration | green |
| Register at user scope only by request | Refuse an invalid user config location | `agent_config_test.dart` | isolates an invalid user config location | green |
| Limit agent configuration to Windows | Operate on a supported platform | `agent_config_test.dart` | updates only launcher fields in existing entries | green |
| Limit agent configuration to Windows | Refuse operations on another platform | `agent_config_test.dart` (WSL Linux) | refuses file operations outside Windows | green |
| Preserve unrelated config bytes | Merge and repeat without reformatting | `agent_config_test.dart` | preserves unrelated JSON and TOML bytes on write and repeat | green |
| Preserve unrelated config bytes | Reject damage and leave the prior bytes intact | `agent_config_test.dart` | refuses malformed and redirected files; preserves a locked destination | green |
| Preserve unrelated config bytes | Refuse a config changed during the edit | `agent_config_test.dart` | refuses changes before the source check | green |
| Preserve unrelated config bytes | Do not replace a late first write | `agent_config_test.dart` | preserves a late first write | green |
| Preserve unrelated config bytes | Refuse an oversized file | `agent_config_test.dart` | bounds input and output file sizes | green |
| Preserve unrelated config bytes | Keep existing Windows file permissions | `agent_config_test.dart` | keeps the existing DACL on the stage and replacement | green |
| Preserve unrelated config bytes | Refuse a file whose permissions changed during the edit | `agent_config_test.dart` | refuses an intervening DACL edit and removes the stage | green |
| Preserve unrelated config bytes | Refuse unsafe replacement | `agent_config_test.dart` | refuses to break a hard-linked config | green |
| Preserve unrelated config bytes | Refuse unsafe replacement | `agent_config_test.dart` (administrator token) | refuses a target owned by another principal | skipped locally |
| Ignore machine-local project configs by default | Add only selected project ignore rules | `agent_config_test.dart` | adds selected ignore and staging rules once | green |
| Ignore machine-local project configs by default | Reinstate rules after negations | `agent_config_test.dart` | reinstates root ignore rules after negations only once | green |
| Ignore machine-local project configs by default | Leave ignore handling to the caller | `agent_config_test.dart` | leaves existing Git rules when opted out | green |
| Ignore machine-local project configs by default | Refuse publication if ignore setup fails | `agent_config_test.dart` | refuses dependent configs when ignore cannot be saved | green |
| Manage the marked agent note | Add and remove a single section | `agent_config_test.dart` | restores the exact note file bytes | green |
| Manage the marked agent note | Refuse ambiguous note markers | `agent_config_test.dart` | refuses malformed note markers | green |
| Manage the marked agent note | Note file is absent | `agent_config_test.dart` | adds and removes against an absent note file | green |
| Detect and explicitly repair stale executable paths | Inspect and repair after an install move | `agent_config_test.dart` | inspects and repairs only the executable path | green |
| Detect and explicitly repair stale executable paths | Inspect a missing or invalid registration | `agent_config_test.dart` | distinguishes missing from invalid without writes | green |
| Detect and explicitly repair stale executable paths | Recognize equivalent Windows paths | `agent_config_test.dart` | recognizes equivalent Windows paths without rewriting | green |
| Detect and explicitly repair stale executable paths | Do not recreate or retarget entries during repair | `agent_config_test.dart` | does not recreate or retarget registrations during repair | green |

## 1. Register, inspect, and repair agent configs

- [x] 1.1 Verify A2: resolve the pinned TOML grammar and parser packages, and exercise retained spans for quoted and dotted keys, inline tables, multiline values and child tables in the merge tests.
- [x] 1.2 Write the mapped tests against temporary project and user roots, observe the red test run, and keep the publication races deterministic without sleeping.
- [x] 1.3 Implement and export the core registration, inspection, repair, and note interface. Verify the mapped tests and mark the map green.
- [x] 1.4 Carry C1–C6 to the named spec requirements and the `AgentConfigWriter` doc comment. Update DESIGN §19.1/19.2 with documented client paths and ownership of saved registrations and app-start repair. Keep ROADMAP changes to the M2 reorder. Run strict OpenSpec validation.

## 2. Address registration review findings

- [x] 2.1 Reproduce the regressions on the prior writer with Windows and Linux test fixtures. The owner-change fixture skips without an administrator token.
- [x] 2.2 Enforce the Windows-only contract (C7), preserve file DACLs and existing entry settings, restore the requested root ignore rules, and leave Git rules untouched on repair. Refuse replacement for an owner mismatch or multiple hard links. Check DESIGN §19.2 against the amended contract. Exercise the owner mismatch with an administrator token; skip when unprivileged. CI runs only on Windows; verify the unsupported-platform result with `dart test` on Linux and cite it in the PR. Run the new regressions and existing focused tests.

## Workflow follow-up

- Run Claude pre-ship review, open and watch the PR, then archive on the same branch once the code checks and reviews pass.
- Check the current default branch before reporting ready. Leave the merge to the owner.
