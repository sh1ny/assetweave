# Review and selection

## Why

M4 needs a durable record of which candidates a person reviewed and which candidate they chose for each slot. This change covers the AE3/AE5 and AE4/AE8 decision cases and the mixed app/agent race across two processes. Check the milestone's user flow at M4 close, after the decision UI, comparison, and Godot export are available.

## What changes

- Record candidate reviews in all four review states. Keep review and selection independent unless someone rejects the selected candidate, which requires an explicit keep, clear, or replace choice.
- Expose per-slot selection, human-set asset stage, and typed decision histories. Keep catalog snapshots in step with decision revisions.
- In a single transaction, record what changed, who recorded it, when, the authority for the decision, and any rationale. The app records the action taken. An agent must supply the human's instruction.
- Expose typed core operations and the app's isolate service, without changing screens. Leave export, MCP decision tools, and clip fields to their own changes.

## Capabilities

### New capabilities

- `artwork-decisions`: Candidate review, per-slot selection, human stage, and their authority and history.

### Modified capabilities

- None. The catalog and capture still do not make decisions.

## Impact

The shared Dart core adds a catalog migration and typed decision methods. The app's isolate service forwards those methods. The existing MCP tool list and artwork files are unchanged.

The manual branch gate from [Specwright #258](https://github.com/sh1ny/specwright/issues/258) verified that `feat/review-and-selection` was clean, pointed at fetched `origin/main` (`7ec10e0`), and had no existing or archived change on either main ref. The code and planning roots are the same checkout.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Decision scope

- **Choice:** Deliver reviews, slot selection, human stage, and decision history through the shared core and app service.
- **Rejected:** Change the app screens or add the Godot export and MCP decision tools here. M4 assigns those to separate changes.
- **Reversal cost:** Medium.
- **Important:** Yes; downstream M4 changes use this interface.
- **Chosen by:** user.

### S2: Whole artwork only

- **Choice:** Review and select whole-artifact candidates. Accept and return no clip or playback fields.
- **Rejected:** Add fields for clip decisions before the catalog supports clips.
- **Reversal cost:** Medium.
- **Important:** Yes; it sets the decision interface and stored fields.
- **Chosen by:** user.
