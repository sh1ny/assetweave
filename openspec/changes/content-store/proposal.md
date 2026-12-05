# Proposal

## Why

M3 capture needs to preserve exact artwork bytes before it records an artifact in SQLite. This change covers the storage part of the restart and orphan-replay exit criteria: bytes survive source deletion, and a published directory without a catalog record remains discoverable. Replay and the Explorer capture walkthrough are judged at M3 close, when capture and the viewer are available.

## What Changes

- Stage, hash, and flush numbered members and a fingerprinted manifest. Publish through a per-artifact reservation and an atomic no-replace rename, then flush the artwork parent directory.
- Refuse a requested library root that is a reparse point before canonicalization. Refuse unsafe content paths and verify the size and SHA-256 on every original read.
- Report incomplete staging, published orphans, and unavailable registered content without modifying files. Write non-zero startup counts to MCP stderr; the desktop notice comes with the capture UI.
- Use `manifest.json` to identify a published operation. Keep `operation.json` only in staging and remove it after the manifest and members pass publication checks.
- Leave the artifact table, visibility, registration, and receipt replay to `capture-core`. Where reconciliation needs registration facts, the caller supplies them; this change adds no migration, capture tool, or app UI.

## Capabilities

### New Capabilities

- `content-store`: Stage, publish, verify, and reconcile immutable artwork files.

### Modified Capabilities

- `library-storage`: Reject linked content roots when opening the selected library.
- `mcp-stdio`: Report non-zero content reconciliation counts on stderr at startup.

## Impact

The shared Dart core owns storage and reconciliation. The MCP executable calls the core report before serving stdin. The artifact foreign key in the existing catalog is unchanged. The manual branch gate from [Specwright #258](https://github.com/sh1ny/specwright/issues/258) verified that `feat/content-store` was clean at fetched `origin/main` tip `0aae74d` and that neither local nor fetched main had an archive for this change.

## Decision Making

DECISION_MAKING: important

- **Source:** setting

### S1: Content storage and registration

- **Choice:** Store and verify files here. Accept registration information from the caller for reconciliation. The artifact table and visibility land in `capture-core`.
- **Rejected:** Introduce an artifact table or a second registration record before capture.
- **Reversal cost:** Medium. A second registry would need migration and conflict rules.
- **Important:** yes, binds the capture interface and data ownership.
- **Chosen by:** user.

### S2: Startup reporting

- **Choice:** Deliver a read-only core report and path-free MCP stderr counts here. Keep the desktop notice with the capture UI.
- **Rejected:** Defer both adapters or add desktop UI in this change.
- **Reversal cost:** Low. The adapters can call the same core report.
- **Important:** yes, determines which startup behavior ships.
- **Chosen by:** user.

### S3: Published operation identity

- **Choice:** Read the operation ID only from a validated published `manifest.json`. Remove the staging marker after the manifest and members validate, before rename. If staging is interrupted after marker removal, recover the operation ID from the validated staging manifest.
- **Rejected:** Keep two operation records in the published directory.
- **Reversal cost:** Medium. The manifest and layout are persisted and used by later capture replay.
- **Important:** yes, binds the published file format and replay contract.
- **Chosen by:** user.
