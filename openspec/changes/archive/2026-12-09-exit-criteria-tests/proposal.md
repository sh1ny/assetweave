# Proposal

## Why

The audit of `origin/main` at `30ee39b5` found gaps in the automated M2 onboarding and M3 capture exit checks in `ROADMAP.md`, Appendices A and C. Add those tests before closing the milestones. The manual clean-machine onboarding and Explorer workflows stay with the owner at milestone close.

## What changes

- Verify the Windows drive-type mapping and byte-preserving, idempotent writes for the four project-level agent configs.
- Strengthen the capture checks for composition across reopen, a durable receipt during cross-process cleanup, concurrent reconciliation, orphan replay, and storage and source I/O errors.
- Check exact originals for two GIFs that cannot preview, a thumbnail with no eligible members, and the difference between a working thumbnail and a refused MCP preview on the same damaged sequence.
- Add narrow test seams for the Win32 drive query and pausing reconciliation. Production calls keep the real query and run without a pause. Keep request and gap records, ACL checks, and GIF timing values deferred as specified.

## Capabilities

No additions or modifications. `skip_specs: true` leaves the existing requirements in force.

## Impact

Windows core and MCP stdio tests use temporary libraries and fixtures. No production behavior, schema, migration, command, or UI changes. If a test exposes a production bug, stop for the owner's decision before changing behavior.

## Branch gate

The [linked-worktree workaround](https://github.com/sh1ny/specwright/issues/258) applied. The planning root and code checkout are the same worktree. The clean `feat/exit-criteria-tests` branch matched fetched `origin/main` at `30ee39b5`. Neither main ref contained an archive of this change.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Close the test gaps without changing behavior

- **Choice:** Add the twelve audited checks, including a partial read in each capture pass for R5. A pre-hash failure leaves no stage; a copy-pass failure retains incomplete staging and leaves no reservation or publication. Both leave the receipt absent.
- **Rejected:** Close the milestones with coverage issues open, or change capture cleanup to discard staging evidence.
- **Reversal cost:** Low for coverage; discarding staging would lose evidence and change the capture contract.
- **Important:** yes, milestone scope and capture contract.
- **Chosen by:** user, item 359 and the R5 clarification.
