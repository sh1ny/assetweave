# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Refuse unsafe content roots at open | Open with unused or existing content roots | `packages/assetweave_core/test/library_location_test.dart` | opens with missing or ordinary content roots | green |
| Refuse unsafe content roots at open | Refuse an alias before opening its target | `packages/assetweave_core/test/library_location_test.dart` | refuses the requested library junction before initializing its target | green |
| Refuse unsafe content roots at open | Refuse an unsafe store directory | `packages/assetweave_core/test/library_location_test.dart` | refuses linked or non-directory content roots without writing | green |
| Exclusively stage content by artifact | Stage two artifacts with equal bytes | `packages/assetweave_core/test/content_store_test.dart` | stages equal bytes separately and records ordered digests | green |
| Exclusively stage content by artifact | Existing staging is evidence | `packages/assetweave_core/test/content_store_test.dart` | refuses to overwrite an existing stage, member or manifest | green |
| Publish without replacing artwork | Publish and reopen without a source | `packages/assetweave_core/test/content_store_test.dart` | publishes and reads exact bytes after reopening without the source | green |
| Publish without replacing artwork | Reservation or destination already exists | `packages/assetweave_core/test/content_store_test.dart` | one contender reserves and no contender replaces a destination | green |
| Publish without replacing artwork | Reject invalid staged members before publication | `packages/assetweave_core/test/content_store_test.dart` | refuses unpublishable stages before removing the marker | green |
| Publish without replacing artwork | Interrupted after marker removal | `packages/assetweave_core/test/content_store_test.dart` | reads the operation ID of an interrupted markerless stage | green |
| Publish without replacing artwork | Explicitly retry a failed rename | `packages/assetweave_core/test/content_store_test.dart` | revalidates the markerless stage on explicit retry | green |
| Publish without replacing artwork | Parent flush fails after rename | `packages/assetweave_core/test/content_store_test.dart` | retains moved content and reservation on parent flush failure | green |
| Validate versioned manifests on read | Canonical fingerprint is stable | `packages/assetweave_core/test/content_store_test.dart` | accepts equivalent manifests with a JCS fixture fingerprint | green |
| Validate versioned manifests on read | Canonicalize numbers as binary64 | `packages/assetweave_core/test/content_store_test.dart` | canonicalizes large metadata numbers as binary64 | green |
| Validate versioned manifests on read | Refuse malformed or changed descriptors | `packages/assetweave_core/test/content_store_test.dart` | refuses oversized, malformed or changed manifests | green |
| Verify bytes before returning an original | Read a preserved original repeatedly | `packages/assetweave_core/test/content_store_test.dart` | publishes and reads exact bytes after reopening without the source | green |
| Verify bytes before returning an original | Reject links and corruption without returning bytes | `packages/assetweave_core/test/content_store_test.dart` | refuses linked, absent and corrupted originals | green |
| Reconcile without repairing | Report a mix of healthy and unavailable content | `packages/assetweave_core/test/content_store_test.dart` | reconciles the supplied registration set without writing | green |
| Reconcile without repairing | An orphan and its leftover reservation | `packages/assetweave_core/test/content_store_test.dart` | reports a moved orphan and its leftover reservation in separate categories | green |
| Reconcile without repairing | Keep names for unreadable or unknown entries | `packages/assetweave_core/test/content_store_test.dart` | keeps unknown artwork names without trusting links or stray markers | green |
| Reconcile without repairing | A same-size edit needs a digest check | `packages/assetweave_core/test/content_store_test.dart` | leaves same-size edits to explicit verification and original reads | green |
| Report content reconciliation on startup | Report preserved evidence before serving | `apps/assetweave_mcp/test/stdio_test.dart` | reports content counts before ready without paths or IDs | green |
| Report content reconciliation on startup | Clean or refused library | `apps/assetweave_mcp/test/stdio_test.dart` | omits content counts for a clean or refused library | green |
| Report content reconciliation on startup | The library opens but the scan fails | `apps/assetweave_mcp/test/stdio_test.dart` | keeps catalog tools available after a failed startup scan | green |
| Report content reconciliation on startup | Start on non-Windows | `apps/assetweave_mcp/test/stdio_test.dart` | omits content counts for a clean or refused library (WSL Ubuntu) | green |

## 1. Guard Windows library paths

- [x] 1.1 Run the new real Windows root and content-root cases in `library_location_test.dart` before the guards and confirm unsafe opens fail the expected assertions.
- [x] 1.2 Check the requested leaf before canonicalization and existing content roots before SQLite. Rerun `library_location_test.dart` and `library_test.dart`; mark the library rows green.

## 2. Stage, publish, and verify originals

- [x] 2.1 Verify A1 with the Win32 temporary-directory flush probe and the real publish round trip in `content_store_test.dart`. A filesystem that refuses the flush must not be reported as durable.
- [x] 2.2 Add the staging, manifest, publication and verified-read tests first. Run the new tests and capture the failure against the missing store.
- [x] 2.3 Implement the exclusive staging files, canonical manifest, reservation, durable rename, explicit pre-rename retry, and verified original reads. Cover the approved format and verification rules (C2, C3) against the delta specs. Run the matching `content_store_test.dart` cases; mark those rows green.
- [x] 2.4 Update DESIGN §9.1, §13.1 and §13.2 for staging-only marker and manifest-only identity, and align ROADMAP CS-3 with ADR-010. Check the edited text against the specs and run strict OpenSpec validation.

## 3. Reconcile and report on MCP startup

- [x] 3.1 Add reconciliation and MCP startup tests first and run their selected cases before the implementation.
- [x] 3.2 Implement read-only reconciliation and the registration handoff (C1, C5). Expose the report through core and record desktop-notice ownership (C4). Run `content_store_test.dart` and mark the reconciliation rows and interrupted markerless stage row green.
- [x] 3.3 Add Windows-only path-free MCP startup counts and scan-failure diagnostics. Keep the desktop notice with capture and align DESIGN startup and ROADMAP CS-13 wording. Run `stdio_test.dart` and `console_test.dart`; mark startup rows green and record any platform case that cannot execute locally.

## 4. Check the integrated change

- [ ] 4.1 Run strict OpenSpec validation, format and analyzer checks for changed Dart files, the targeted core library and content tests, and MCP startup/stdio coverage. Confirm no schema migration or UI changes were needed.

## Workflow follow-up

- Pass Claude pre-ship review, push the branch, and watch Windows CI and both GitHub reviews.
- Check the fetched main for migration conflicts, archive on the PR branch after checks and reviews pass, and leave the merge to the owner.
