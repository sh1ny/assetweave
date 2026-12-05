# Proposal

## Why

M3 needs assets and named slots before capture can register artwork against them. The catalog also records candidate placement and visibility independently of review, so the milestone can hide rejected work without losing its record. The user verifies that outcome at M3 close after capture, the viewer, and the sample artwork are available.

## What Changes

- Add assets, slots, and whole-artifact candidates to the shared catalog. Add project-filtered asset lists, slot names unique after NFKC normalization, and cursor-paged lists and histories.
- Record each asset and slot edit as a revision, even when its values are unchanged. Record candidate placement and hide and unhide in candidate history. Placement leaves the candidate unreviewed and the slot's selection unchanged.
- Publish `catalog_update_project`, `catalog_create_asset`, `catalog_update_asset`, `catalog_create_slot`, `catalog_update_slot`, and `catalog_place_candidate` over MCP. The core gets the corresponding reads and histories now. `media-and-viewer` registers the six MCP reads.
- Keep capture, artwork bytes, and Flutter UI out of this change. `capture-core` introduces the artifact metadata table and artifact visibility. M5 introduces clips. This change adds no MCP history or visibility tools.

## Capabilities

### New Capabilities

- `asset-slot-catalog`: Asset and slot records, revision history, catalog paging, and candidate placement and visibility.

### Modified Capabilities

- `library-storage`: Upgrade existing M1 catalogs without losing data or history.
- `mcp-stdio`: Register six more catalog mutations with the existing stdio result and error formats.

## Impact

The shared Dart core adds catalog methods, a numbered SQLite migration, and the dependency for NFKC normalization. The stdio executable gets its new tools from the shared operation catalogue. The desktop app uses the same upgraded library without a UI change.

The manual branch gate from [Specwright #258](https://github.com/sh1ny/specwright/issues/258) verified that `feat/catalog-assets-slots` was clean and pointed to the fetched `origin/main` tip, `fc8791b`, and that neither local nor fetched main held an archive for this change. The existing linked worktree branch was retained.

## Decision Making

DECISION_MAKING: important

Source: setting

### S1. Whole-artifact placement

- Choice: Accept whole-artifact placements only. Keep clip inputs and tables in M5, per ADR-017.
- Rejected: Ship clip placement without the clip feature that supplies targets.
- Reversal cost: Medium. Clip placement extends the wire format and the target uniqueness rule.
- Important: yes, wire contract.
- Chosen by: user.

### S2. Candidate and artifact visibility

- Choice: Hide and unhide candidates with audited revisions here. Add the artifact metadata table and artifact visibility in `capture-core`, which first produces artifacts.
- Rejected: Introduce artifact metadata and visibility before capture.
- Reversal cost: Medium. Moving artifact metadata sooner changes migration and feature ownership.
- Important: yes, cross-change scope and persisted data.
- Chosen by: user.

### S3. MCP rollout

- Choice: Register the six catalog mutation tools in this change. Keep core reads and histories here and register the six MCP reads in `media-and-viewer`. No new Flutter UI.
- Rejected: Register all twelve new catalog tools or add catalog UI in this change.
- Reversal cost: Low. The later tool registrations are additive.
- Important: yes, user-visible tool discovery and UI scope.
- Chosen by: user.
