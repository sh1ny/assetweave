# Proposal

## Why

M3 change 4 (item 339) lets the artist capture Explorer files and lets agents pass explicit file paths over MCP. It advances the ordered, byte-exact capture and provenance checks. The user verifies the full Explorer and agent walkthrough and nine-prop workflow at M3 close, when `media-and-viewer` can show the saved facts and filter hidden artwork.

## What Changes

- Add the approved capture form, file picker and Explorer drop targets to the workbench. The project pane expands into assets and slots, and the asset view lists captured artwork. Capture places an unreviewed candidate when the user picks a slot.
- Let the artist order and name files, record prompt, model and producer claims, and choose existing artwork as inputs. Show progress, allow Stop before copying, and keep drafts and retry IDs in memory.
- Check Windows source identity, size and modified time on the handles used by the existing two-pass reader. Return a path-free failure reason and zero-based member ordinal on source failure.
- Register `capture_files`, `capture_operation`, `capture_artifact`, `capture_artifacts` and `capture_recovery` over stdio MCP. Finish accepted asynchronous calls before closing the session. Show desktop startup reconciliation counts without waiting for the scan or changing the library.
- Leave asset and slot creation UI, the viewer, thumbnails and claim correction out of this change. Clips stay in M5; requests, gaps and a recovery view stay outside this change.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `artwork-capture`: Verify source stability and pinpoint failures without disclosing paths. Allow a desktop attempt to stop before staging.
- `desktop-workbench`: Browse capture destinations, capture local files and see committed artwork and startup check counts.
- `mcp-stdio`: Expose the five capture tools through the shared core and the existing stdio envelopes.

## Impact

The app and MCP console use the existing core capture transaction. There is no SQLite migration, manifest change or durable draft. The manual linked-worktree gate from [Specwright #258](https://github.com/sh1ny/specwright/issues/258) verified that `feat/capture-sources` was clean, that its only commit above fetched `origin/main` (`178e066`) was the approved capture UI design (`4542d69`), and that neither main ref held an archive for this change. The existing branch was retained.

## Decision Making

DECISION_MAKING: important

Source: setting

### S1. Capture surfaces

- Choice: Build the approved asset and slot tree, artwork list, file picker, drop targets and capture form. Register the five capture tools. Capture whole artifacts only.
- Rejected: Start from a project-wide picker, defer the tree, or introduce asset/slot editing and artwork review controls here.
- Reversal cost: medium.
- Important: yes, determines which actions the app and MCP expose.
- Chosen by: user.

### S2. Capture and recovery state

- Choice: Keep a draft per opening asset or slot row in memory and append when a picker or drop targets that row. Show agent captures only after commit. Show startup counts each run; use amber only for damaged artwork. Do not repair or add a recovery view.
- Rejected: Discard drafts on navigation, poll other writers' locks for progress, or save dismissals across restarts.
- Reversal cost: low.
- Important: yes, changes visible behavior and what persists.
- Chosen by: user.

### S3. Failure and retry

- Choice: Return a path-free reason and member ordinal only for source failures. Stop a separate-file batch at its first failure and retain the failed and remaining files. An unchanged retry reuses only the failed or unconfirmed operation ID; a lost reply does not prove that nothing committed. When the window closes, stop before copy or finish the copy already started.
- Rejected: Hide the failing member, rerun a partial batch from the start, or mint a new ID when the outcome is unknown.
- Reversal cost: medium.
- Important: yes, binds the failure contract and prevents duplicate artifacts.
- Chosen by: user.

### S4. Source availability and console capacity

- Choice: Accept hydrated cloud files through the checked no-follow handle, refuse links or unavailable placeholders, and tell desktop users how to make a source available locally. Allow at most two active or still-closing Windows source readers per MCP console. At capacity refuse another source read as retryable; keep read tools available.
- Rejected: Refuse every reparse-tagged source, follow links or hydrate placeholders on capture, or start unrestricted readers on retries.
- Reversal cost: medium.
- Important: yes, determines which sources can be captured and what agents see under load.
- Chosen by: user (item 339).
