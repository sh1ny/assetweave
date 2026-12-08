# Tasks

## Test map

No delta specs. The map tracks the exit-criteria checks in `design.md`. These tests cover existing behavior; they should pass on their first run. A product failure stops the change for an owner decision.

| Gap | Test file | Test name | State |
|---|---|---|---|
| 1. Windows drive types | `packages/assetweave_core/test/library_location_test.dart` | `Windows drive probe accepts only fixed drives` | pending |
| 2. OMP unrelated bytes | `packages/assetweave_core/test/agent_config_test.dart` | `preserves unrelated JSON and TOML bytes on write and repeat` | pending |
| 3. Idempotent config bytes | `packages/assetweave_core/test/agent_config_test.dart` | `preserves unrelated JSON and TOML bytes on write and repeat` | pending |
| 4. Appendix C case C5 | `packages/assetweave_core/test/capture_test.dart` | `commits an ordered sequence with claims, inputs, and foreign placement` | pending |
| 5. K1 durable receipt | `packages/assetweave_core/test/capture_recovery_test.dart` | `another process sees the committed receipt before the publisher releases its lock` | pending |
| 6. R2 read during reconciliation | `packages/assetweave_core/test/capture_recovery_test.dart` | `refuses a junction read while reconciliation is paused` | pending |
| 7. R3 replay revalidation | `packages/assetweave_core/test/capture_recovery_test.dart` | `orphan replay refuses a slot absent from the restored catalog`; `orphan replay refuses a new lineage cycle without writing` | pending |
| 8. R4 storage failures | `packages/assetweave_core/test/capture_recovery_test.dart` | `capture keeps existing bytes on staged member and destination collisions`; `capture reports a parent flush failure without registering the orphan` | pending |
| 9. R5 partial read errors | `packages/assetweave_core/test/capture_recovery_test.dart` | `partial source read failure retains staging only in the copy pass` | pending |
| 10. Exact GIF originals | `packages/assetweave_core/test/media_test.dart` | `later GIF LZW corruption prevents every preview`; `exposes each structural limit and known dimensions` | pending |
| 11. M4 thumbnail refusal | `packages/assetweave_core/test/media_test.dart` | `thumbnail has no pixels after the sole eligible member is corrupted` | pending |
| 12. M5 MCP preview | `apps/assetweave_mcp/test/stdio_test.dart` | `thumbnail finds member 4 when MCP preview refuses damaged artwork` | pending |

## 1. Verify onboarding files and drive checks

- [ ] 1.1 Test all Win32 drive types through the real probe's query callback. Record C1 at `Win32LocationProbe` and run `library_location_test.dart`.
- [ ] 1.2 Prove OMP byte preservation and compare the entire file after re-registering each client. Run `agent_config_test.dart`.

## 2. Verify capture and recovery boundaries

- [ ] 2.1 Extend the composition test to check three claim states, three named inputs, one audit event, and a reopened library. Run `capture_test.dart`.
- [ ] 2.2 Gate a real child publisher's lease close, then read the committed receipt from the parent. Run the K1 and existing killed-publisher tests in `capture_recovery_test.dart`.
- [ ] 2.3 Pause the content scan during a junction substitution and check the independent read and recovery results. Record C2 at `ContentStore.reconcile`. Run `capture_recovery_test.dart` and `content_store_test.dart`.
- [ ] 2.4 Refuse replay after a missing slot or a cycle, with no writes, and exercise capture-side storage failures and partial source reads in both passes. Run the R3–R5 cases in `capture_recovery_test.dart`.

## 3. Verify media originals and preview eligibility

- [ ] 3.1 Assert exact GIF originals and an empty thumbnail after its only eligible member is damaged. Run `media_test.dart`.
- [ ] 3.2 Use the same damaged five-member library for the successful thumbnail and refused stdio preview. Run the new M5 case and the existing stdio preview eligibility checks.

## Workflow follow-up

- Run Claude pre-ship review. Include the gap, test file, and test name table in the PR body. Request Codex and KintsugiReview and watch code CI.
- Archive on the PR branch after code CI and reviews pass. The owner merges and runs the manual milestone checks.
