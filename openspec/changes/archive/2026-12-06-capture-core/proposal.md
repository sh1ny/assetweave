# Proposal

## Why

M3 change 3 (item 334) turns preserved artwork into catalog records with a receipt, provenance, and optional slot placement. It advances the M3 automated capture, interruption and replay, and atomic provenance checks. The Explorer and agent capture checks remain milestone-exit checks because they need `capture-sources` and `media-and-viewer`.

## What Changes

- Add a typed core command that captures ordered local files, verifies their hashes across staging, and publishes before registering an artifact. Report operation progress across processes, and replay committed or orphaned operations without rewriting artwork.
- Register the artifact, its members, initial claims, artifact-level inputs, optional candidate, and receipt in one audited transaction. Add artifact detail, original reads, paging, visibility changes, and history.
- Add core claim reads and revision history. A correction can change a claim's state, value, and source without changing its field or rewriting history.
- Supply registration facts to reconciliation. The Windows MCP executable still prints path-free counts on stderr, but catalog tools no longer wait for the scan. No app UI, MCP tool, or desktop startup notice ships in this change.

## Capabilities

### New Capabilities

- `artwork-capture`: Capture, artifact catalog and visibility, operation receipts, recovery, and artifact-level inputs recorded at capture.
- `artifact-provenance`: Typed assertions about artwork, with current claim reads, revision history, and corrections.

### Modified Capabilities

- `content-store`: Bound asynchronous staging writes against the pre-hash and compare registered fingerprints during reconciliation.
- `mcp-stdio`: Let tools proceed after the library opens, without waiting for the startup reconciliation report.

## Impact

`assetweave_core` gains typed operations and an additive SQLite migration. Both executables continue to share the same library. Existing catalog placement accepts the artifacts created by capture; placement still does not review or select them. No new dependencies are planned.

The manual linked-worktree gate from [Specwright #258](https://github.com/sh1ny/specwright/issues/258) verified that `feat/capture-core` was clean, matched fetched `origin/main`, and had no existing or archived change. The branch was rebased onto `282a1a2` after `process-coordination` merged and before scaffolding.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Core copy and source stability

- **Choice:** Capture core takes explicit local files, enforces size, time, and digest limits, hashes every file before staging, and rejects a staged copy that differs. `capture-sources` adds file-handle identity, size, and mtime stability checks and the app and MCP entry points.
- **Rejected:** Move the entire copy to `capture-sources`; the core could not prove that the bytes it preserves match the operation it registers.
- **Reversal cost:** medium
- **Important:** yes, binds the boundary between the two changes
- **Chosen by:** user

### S2: Requests, gaps, and clip pins

- **Choice:** Keep requests and gaps in M6 and clip pins in M5. This change records only artifact-level input edges.
- **Rejected:** Add request, gap, or clip records to satisfy the older capture composition. That would move planned behavior into M3.
- **Reversal cost:** high
- **Important:** yes, affects durable records and milestone scope
- **Chosen by:** user

### S3: Claim operations

- **Choice:** Ship typed claim reads, revision history, and correction in capture core (PRV-1 through PRV-7). Add their UI and MCP tools in `media-and-viewer`.
- **Rejected:** Defer claim history and correction with the adapters. That would split ownership of the claim revision contract across two changes.
- **Reversal cost:** medium
- **Important:** yes, binds the claim API and SQLite schema
- **Chosen by:** user

### S4: Startup reconciliation and MCP tools

- **Choice:** Keep the Windows startup diagnostic and its stderr format. Tool calls can proceed as soon as the catalog opens, even while the scan is running.
- **Rejected:** Make every first tool call wait for a scan that grows with the catalog and filesystem.
- **Reversal cost:** low
- **Important:** yes, changes when an MCP tool can respond
- **Chosen by:** user
