# Compare and game-size design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The viewer dispatches actions through the media and review sessions (`apps/assetweave_app/lib/src/media/media_viewer.dart:127-136`). Compare adds a view over the same session. |
| T2 State | Yes | The viewer already keeps candidate identity, zoom and pan (`apps/assetweave_app/lib/src/media/media_session.dart:95-102`). The change adds marks and saved sizing settings. |
| T3 Concurrency | Yes | Media reads discard obsolete replies by generation and identity (`apps/assetweave_app/lib/src/media/media_session.dart:457-468`). Compare previews and picker queries require the same protection. |
| T4 Boundaries | Yes | `MediaCommand` crosses the host seam (`apps/assetweave_app/lib/src/media/media_commands.dart:6-9`). The catalog currently registers migrations 1 through 6 (`packages/assetweave_core/lib/src/library.dart:216-223`). |
| T5 Volume | Yes | The catalog pages slots by asset and name (`packages/assetweave_core/lib/src/asset_slot_catalog.dart:220-242`). The reference picker searches across those assets. |
| T6 Risk | Yes | Selecting from Compare uses the same guarded export call as review (`apps/assetweave_app/lib/src/media/review_session.dart:322-357`). Merely comparing or saving sizing settings must not write game files. |

TIER: FULL

## Context

Scope and the owner's verification are in `proposal.md`. The approved design and subsequent owner decisions are in `docs/design/decisions/design-note.md`, including the Reference slot subsection. Window width already drives the shell's 1280 breakpoint (`apps/assetweave_app/lib/src/workbench.dart:836-847`).

The viewer calls `fitMedia` for one preview; the helper chooses an integer scale at or above 1× and a fraction below it (`apps/assetweave_app/lib/src/media/media_viewer.dart:60-78`, `apps/assetweave_app/lib/src/media/media_stage.dart:14-21`). `mediaFilter` smooths a shrink and uses nearest-neighbour otherwise (`apps/assetweave_app/lib/src/media/media_stage.dart:38-39`). A still frame has a 4,194,304-pixel limit, about 16 MiB of RGBA pixels (`packages/assetweave_core/lib/src/media/media_types.dart:7-10,102-108`).

Review already validates the current placement ID, slot, artwork and hidden filter (`apps/assetweave_app/lib/src/media/review_session.dart:179-196`). Its submit accepts an observed candidate and slot and sends their applicable revisions, including the replacement revision (`apps/assetweave_app/lib/src/media/review_session.dart:266-301`).

`game_projects` identifies one library project per link (`packages/assetweave_core/lib/src/store/migrations/0004_game_projects.dart:5-16`). The registry rejects a second claim on the canonical folder and keeps the link ID across relinks (`packages/assetweave_core/lib/src/game_project_registry.dart:173-176,218-233,427-440`). V1 cannot delete slots or change their asset, change an asset's project, or retarget a link to another library project (`packages/assetweave_core/lib/src/store/migrations/0002_catalog.dart:92-114`, `packages/assetweave_core/lib/src/store/migrations/0004_game_projects.dart:25-27`). The unavailable-pin state covers a saved pin that lacks a matching slot, such as a future catalog version that allows slot removal.

The tree uses the host's ordered asset and slot pages (`apps/assetweave_app/lib/src/capture_workbench.dart:153-176`, `packages/assetweave_core/lib/src/asset_slot_catalog.dart:91-118,220-242`). A catalog watermark change increments `contentVersion` (`apps/assetweave_app/lib/src/catalog_session.dart:233-247`), which refreshes the media scope (`apps/assetweave_app/lib/src/media/media_session.dart:234-264`).

## Decisions

### D1. Compare through the existing review session

- **Choice:** Keep ordered candidate IDs in the active media scope. `MediaSession.viewer` and its current placement are the only active identity. Activating a column changes both synchronously before gathering the observed revisions; it does not wait on facts or media reads. On activation, re-scope the conflict and retry just as in single review: clear the previous candidate's failure and retry before a new action can run. Keep one transform across activations and reuse loaded compare stills. Use the same revision checks, rejection dialog, export feedback, Undo and inspector as single review.
- **Invariant:** While Compare is open, `viewer.candidateId` always names a displayed column. Only column activation changes it. Suspending Compare for an artwork-only view is not column activation.
- **Rejected:** A separate compare decision store or independently fitted viewers. They would allow two accounts of candidate state or distort relative size.
- **Reversal cost:** Medium.
- **Important:** yes, the owner chose the shared scale and existing decision behavior.
- **Chosen by:** user.

### D2. Save game-size settings and footprints separately from export state

- **Choice:** Migration `0007` adds one settings row keyed by stable game-link ID and one footprint row keyed by slot ID. Missing rows mean revision 0 and the approved defaults. Valid writes check the matching revision in the existing mutation transaction (`packages/assetweave_core/lib/src/mutation/mutation.dart:82-93,116-137`). An identical save at the current revision writes nothing. A changed save advances the watermark once and records `game-size-settings` against the link ID or `slot-footprint` against the slot ID. These edits never change registry revisions or ownership epochs or take the export lease. Store a nullable pin ID without a slot foreign key and verify its ownership at save time. This permits retaining an unavailable pin; the saved label is shown only when the slot no longer resolves.
- **Rejected:** An app settings file or an update to selection/export fields. The former lacks shared catalog identity and the latter changes a game decision's revision for a preview edit.
- **Reversal cost:** Medium for the approved ownership and persistence. The internal row layout is not exposed to MCP.
- **Important:** yes, binds saved behavior to the link and slot identities the owner chose.
- **Chosen by:** user for ownership and durability; internal table and revision layout by agent.

The `GameSizeCatalog` module owns the typed methods used by `ReadGameSize`, `SaveGameSize`, `SaveSlotFootprint` and `ListGameReferenceSlots`. A settings snapshot contains game-link ID and name, tile size, pin ID and revision, the resolved reference summary (or unavailable label), and the viewed slot's committed footprint and revision. It uses catalog data only, not connection probes. A settings write checks its link ID and settings revision before validating reference membership. Numeric bounds and malformed IDs return `INVALID_REQUEST`; a missing link, slot or foreign reference returns `NOT_FOUND`; a stale revision returns `CONFLICT` with the current settings or footprint. Footprint writes carry both dimensions. Neither command changes a candidate, selects artwork, or touches a game folder.

### D3. Page the reference picker within the owning project

- **Choice:** Return at most 50 slot summaries per request, sorted by asset name and ID, then slot name and ID. Search the asset and slot names for a literal substring after lowercasing both names and the query with Dart's Unicode lowercase mapping. `%` and `_` are ordinary characters. This changes neither other searches nor catalog sort order. On a watermark change, read through the loaded depth with the same search; keep the cursor row and scroll anchor by slot ID when still present. Decode thumbnails only for visible rows.
- **Rejected:** Reset the list to its first page on an external edit, use ASCII-only matching, or inspect all projects.
- **Reversal cost:** Low.
- **Important:** yes, affects matches and what stays in view during refresh.
- **Chosen by:** user.

### D4. Compare with no marked alternative

- **Choice:** Stay in review and announce “Mark one or more alternatives in the filmstrip with X, then compare.”
- **Rejected:** Disable the action before it can explain how to mark an alternative.
- **Reversal cost:** Low.
- **Important:** yes, visible entry behavior.
- **Chosen by:** user.

### D5. Compare with four marks and a different viewed candidate

- **Choice:** Refuse the fifth mark and stay in review with the four marks unchanged.
- **Rejected:** Open a comparison that omits the viewed candidate.
- **Reversal cost:** Low.
- **Important:** yes, visible entry behavior.
- **Chosen by:** user.

### D6. Remove marks until comparison cannot continue

- **Choice:** Open review of the remaining eligible mark, or go back to the same grid when there are none.
- **Rejected:** Always return to the grid when removing the second-to-last candidate.
- **Reversal cost:** Low.
- **Important:** yes, changes navigation.
- **Chosen by:** user.

### D7. Limit each footprint dimension to 64 tiles

- **Choice:** Accept 1 to 64 whole tiles in each dimension and fit the still at the exact contain scale. With the maximum tile size, each dimension is at most 16,384 logical pixels.
- **Rejected:** Unbounded integer input or the whole-number Fit scale of the normal viewer.
- **Reversal cost:** Medium.
- **Important:** yes, affects validation and rendering.
- **Chosen by:** user.

### D8. Game size follows the saved game link

- **Choice:** A disconnected saved link still provides Game size. With no saved link, the segment is disabled and G leaves the mode unchanged.
- **Rejected:** Block Game size when the folder is temporarily inaccessible.
- **Reversal cost:** Low.
- **Important:** yes, changes mode availability.
- **Chosen by:** user.

### D9. Submit sizing edits explicitly and retain conflicts

- **Choice:** Enter or Ctrl+Enter commits both footprint values. The popover commits both settings on Save or Ctrl+Enter. A conflict keeps text and choice drafts and offers Use latest or Adopt without replaying the write.
- **Rejected:** Save on blur or automatically resubmit against a newer revision.
- **Reversal cost:** Medium.
- **Important:** yes, changes when values take effect.
- **Chosen by:** user.

### D10. Choose which still appears in Game size

- **Choice:** Compare starts from the first still of each candidate. Single Game size keeps the current still. The compare inset follows the active candidate.
- **Rejected:** Reset the single viewer to the first still when entering the mode, or fix the inset on the first marked candidate.
- **Reversal cost:** Low.
- **Important:** yes, changes the artwork shown.
- **Chosen by:** user.

### D11. Start on the viewed or first marked candidate

- **Choice:** From review, start on the viewed candidate. From the grid, start on the first marked candidate.
- **Rejected:** Always start on the first mark, even when coming from another candidate's review.
- **Reversal cost:** Low.
- **Important:** yes, identifies the initial decision target.
- **Chosen by:** user.

### D12. Keep the decision candidate active until its write settles

- **Choice:** Do not activate another column while a compare decision or export is pending. Reuse existing feedback and Undo in one strip under the columns or shared grid, with the same dialogs. Pending means an unsettled review or selection write started from Compare, or an in-flight export retry or overwrite. It does not mean the catalog's `Export pending` state.
- **Rejected:** Allow activation and move feedback off the active view into the previous column.
- **Reversal cost:** Medium.
- **Important:** yes, preserves decision and export feedback.
- **Chosen by:** user.

### D13. Keep a mismatched column after an external edit

- **Choice:** Keep the still and show the existing placement mismatch notice. Disable decisions for that candidate until it returns to scope or the user removes it.
- **Rejected:** Remove the column automatically and risk leaving Compare without user input.
- **Reversal cost:** Low.
- **Important:** yes, determines how an open comparison reacts to edits from another process.
- **Chosen by:** user.

### D14. Identify unavailable reference media

- **Choice:** Use the pinned selection's first still. A refused preview keeps its footprint outline and displays the actual failure label.
- **Rejected:** Hide a refused reference or label it as though nothing had been selected.
- **Reversal cost:** Low.
- **Important:** yes, distinguishes an unreadable selection from an empty slot.
- **Chosen by:** user.

### D15. Separate active-column keys from pan

- **Choice:** Left and Right select the active column, including on the focused stage. Up and Down, pointer drag and wheel pan together; Home re-centres. Shift+arrows pan every column by 160 logical pixels per press in either axis, clamped at the edge, including on the shared Game size stage. The filmstrip and text fields retain their own keys.
- **Rejected:** Pan horizontally with Left and Right whenever the stage has focus.
- **Reversal cost:** Low.
- **Important:** yes, affects keyboard navigation.
- **Chosen by:** user.

### D16. Pan the game-size stage without changing scale

- **Choice:** Re-centre on entry. Clamp pan so the user can reach the edges of an oversized sprite or row without zooming it to fit.
- **Rejected:** Crop the artwork without navigation or fit oversized artwork at a smaller scale.
- **Reversal cost:** Medium.
- **Important:** yes, affects what the user can inspect at true scale.
- **Chosen by:** user.

### D17. Keep marks only while eligible outside Compare

- **Choice:** In the grid or review, drop only marks that leave the active filter or current slot. An externally mismatched column stays visible inside Compare under D13.
- **Rejected:** Keep invisible marks in the grid, or clear all marks when toggling the filter.
- **Reversal cost:** Low.
- **Important:** yes, changes the mark count and entry candidates.
- **Chosen by:** user.

### D18. Use the filmstrip without leaving Compare

- **Choice:** Enter or click activates a marked column, and leaves the view unchanged on an unmarked row. X adds or removes a column, up to four, preserving the active column when it remains.
- **Rejected:** Open single review from an unmarked filmstrip row.
- **Reversal cost:** Low.
- **Important:** yes, affects Compare navigation and the decision target.
- **Chosen by:** user.

### D19. Return to Compare after inspecting an input

- **Choice:** Made-from links open the existing artwork-only viewer. Back restores the ordered columns, active candidate and shared transform.
- **Rejected:** Disable input navigation while comparing.
- **Reversal cost:** Low.
- **Important:** yes, affects inspector navigation.
- **Chosen by:** user.

### D20. Keep Hide and single-candidate stepping out of Compare

- **Choice:** Do not bind H, Page Up, Page Down, comma or period in Compare. Keep the existing Remove mark control and first-still previews.
- **Rejected:** Hide or step through candidates or stills from the comparison.
- **Reversal cost:** Low.
- **Important:** yes, prevents an unseen candidate from becoming the target of an action.
- **Chosen by:** user.

### D21. Remove an active compare column

- **Choice:** While the active candidate's decision or export is pending, its remove button or X leaves it marked and announces why. Otherwise, when Compare still has at least two columns, activate the next column on the right, or the one on the left if the removed column was last. Preserve shared zoom and pan. The approved one- and no-column exits in D6 still apply.
- **Rejected:** Move the pending write's active candidate or restart with the first column whenever the active column is removed.
- **Reversal cost:** Low.
- **Important:** yes, affects the next decision target and visibility of the pending result.
- **Chosen by:** user.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | M4 scope | UI-77 and UI-78 with approved picker | Independent scale or transient settings | Medium | Yes | User |
| S2 | Ownership | One library project per game folder | Shared game links | High | Yes | User |
| D1 | Compare | Reuse review and share the stage scale | Parallel decision store or per-column Fit | Medium | Yes | User |
| D2 | Settings | Game link and slot own separate revisions | App file or export revision reuse | Medium | Yes | User for ownership; agent for row layout |
| D3 | Picker query | Scoped Unicode search and retained depth and anchor | Reset the list or match ASCII only | Low | Yes | User |
| D4 | No alternatives | Keep review and explain marking | Disable Compare | Low | Yes | User |
| D5 | Fifth mark on entry | Refuse and keep review | Open without the viewed candidate | Low | Yes | User |
| D6 | Comparison falls below two | Review the remaining mark, otherwise grid | Always grid | Low | Yes | User |
| D7 | Footprint | 1 to 64 per dimension; exact contain | Unbounded input or whole-number Fit | Medium | Yes | User |
| D8 | Availability | Use saved link even when disconnected | Require folder access | Low | Yes | User |
| D9 | Save and conflict | Explicit save, preserve draft | Blur or automatic retry | Medium | Yes | User |
| D10 | Stills | First in Compare, current in single, active inset | Reset single or pin inset | Low | Yes | User |
| D11 | Initial active candidate | Viewed or first marked | Always first marked | Low | Yes | User |
| D12 | Pending Compare write | Keep active; show feedback below the stage | Switch and move feedback | Medium | Yes | User |
| D13 | Placement mismatch | Keep still and disable its decisions | Auto-remove column | Low | Yes | User |
| D14 | Reference preview | First still; outline with refusal | Hide or imply empty selection | Low | Yes | User |
| D15 | Compare arrows | Plain Left/Right activate; Shift+arrows pan 160 px; Home centres | Change arrow meaning on stage focus | Low | Yes | User |
| D16 | Game-size overflow | True scale with clamped pan | Crop without navigation or fit | Medium | Yes | User |
| D17 | Marks leaving scope | Drop ineligible marks only outside Compare | Keep invisible marks or clear all on a filter change | Low | Yes | User |
| D18 | Compare filmstrip | Activate marked rows; X adds or removes | Open single review on unmarked rows | Low | Yes | User |
| D19 | Made-from navigation | Artwork-only viewer and restore Compare | Disable links in Compare | Low | Yes | User |
| D20 | Review-only keys | Disable Hide and candidate or still stepping in Compare | Change placement or navigate beyond the columns | Low | Yes | User |
| D21 | Active column removal | Refuse while pending; otherwise activate adjacent column | Drop pending target or always activate first column | Low | Yes | User |

## Assumptions

None.

## Carried constraints

- **C1:** Marks do not carry to a different slot or change the catalog. Kind: invariant. Destination: spec: `specs/desktop-workbench/spec.md` → Requirement: Mark candidates for comparison in one slot.
- **C2:** Compare preserves relative size and uses the existing decision guards. Kind: invariant. Destination: spec: `specs/desktop-workbench/spec.md` → Requirement: Compare at one scale with an active candidate.
- **C3:** Tile size and the pin survive a relink and never write game files. An unavailable pin remains until explicit Save. Kind: invariant. Destination: spec: `specs/game-project-registry/spec.md` → Requirement: Keep the game-size settings on the game link.
- **C4:** Footprint edits do not change selections, decisions or export targets. Kind: invariant. Destination: spec: `specs/asset-slot-catalog/spec.md` → Requirement: Keep a game-size footprint for each slot.
- **C5:** A settings save cannot create, move or claim a game folder. Kind: invariant. Destination: spec: `specs/game-project-registry/spec.md` → Requirement: Keep the game-size settings on the game link.
- **C6:** Sizing edits never change game-link revision, ownership epoch or export leases. Kind: rejected alternative. Destination: doc comment: `packages/assetweave_core/lib/src/game_size_catalog.dart` `GameSizeCatalog`.
- **C7:** The reference picker is scoped to the owning library project. Kind: invariant. Destination: spec: `specs/desktop-workbench/spec.md` → Requirement: Set game-size scale and choose a reference.
- **C8:** The saved reference label is used only while its slot does not resolve. Kind: invariant. Destination: doc comment: `packages/assetweave_core/lib/src/game_size_catalog.dart` `GameSizeSettings`.
- **C9:** The active comparison candidate always names a displayed column. Single-review shortcuts never change it. Kind: invariant. Destination: spec: `specs/desktop-workbench/spec.md` → Requirement: Compare at one scale with an active candidate.
- **C10:** While a compare decision write or in-flight export has not settled, its candidate stays active and its column cannot be removed. Kind: invariant. Destination: spec: `specs/desktop-workbench/spec.md` → Requirement: Compare at one scale with an active candidate.

## Diagrams

### View and host modules

```mermaid
flowchart LR
  Grid --> MediaSession
  Review --> MediaSession
  Compare --> MediaSession
  MediaSession --> ReviewSession
  MediaSession --> Host[Core host isolate]
  Host --> Verified[Verified still reader]
  Host --> Sizing[Game-size catalog]
  Sizing --> SQLite
```

### View state

```mermaid
stateDiagram-v2
  Grid --> Review: Open candidate
  Grid --> Compare: Compare marks
  Review --> Compare: Compare with viewed candidate
  Compare --> Review: One eligible mark remains
  Compare --> Grid: No eligible marks remain
  Review --> Grid: Back or Escape
  Compare --> Grid: Back or Escape
```

### Selection changing outside the app

```mermaid
sequenceDiagram
  participant UI as Game-size stage
  participant Host as Core host
  participant Agent
  UI->>Host: Read current pin and selection
  Agent->>Host: Commit a different selection via shared catalog
  Note over UI: Catalog watcher observes the new watermark
  UI->>Host: Read pin and its current selection again
  Host-->>UI: Same pin, new artwork ID
  Note over UI: Ignore any old image reply
```

### Saved data

```mermaid
flowchart LR
  Settings[Game size settings] -->|Game-link ID| Link[Saved game link]
  Settings -->|Optional slot ID| Ref[Reference slot]
  Footprint[Game size footprint] -->|Slot ID| Slot[Catalog slot]
  Ref -->|Current selected candidate| Art[Verified artwork]
```

## State & ownership

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Marks, active column and linked transform | Media session | Slot or current compare view | New slot or library clears marks. Grid and review reconcile marks to the hidden filter. In Compare, an external mismatch disables that candidate's writes without removing its column. Only column activation changes the ordinary viewer and current placement while comparing; the active candidate must be a displayed column. Suspend and restore the comparison through the existing Back stack for artwork-only navigation. | Candidate IDs in the active catalog scope |
| Decision state and drafts | Existing review session | Candidate or slot | Use existing refresh and revision checks | Catalog decisions |
| Tile size, pin and footprint | Core game-size catalog | Saved | Re-read on catalog watermark, scoped to the current project, game link and slot | SQLite |
| Settings draft and picker rows | Popover | Open popover or current search | Cancel drops edits. Query changes invalidate old pages. Only Save writes. | Scoped memory until Save |
| Footprint draft | Game-size view bar | Active Game size slot | Keep typed values and observed revision across watermark re-reads or column activation. Esc in a field, leaving Game size, or leaving the slot discards the draft. | Scoped memory until explicit Enter or Ctrl+Enter |
| Compare and reference stills | Visible stage | Current order and identity | Key by artwork and still member. Dispose replaced images and discard late replies. | Existing verified media reader |

## Failure & visibility

| Operation | Failure | Recovery | Retry safe? | Who sees it |
|---|---|---|---|---|
| Add mark | Already four | Announce refusal without changing order or active identity | Explicit retry after removing one | Grid, review, filmstrip |
| Decide on a compare candidate | Placement or observed revision changed | Use existing mismatch and conflict handling. Clear failure and retry when activation leaves the failed candidate. | Existing explicit choices for that candidate only | Strip below the columns or shared grid |
| Draw a still | Reader refuses preview | Use the existing refusal label (`apps/assetweave_app/lib/src/media/media_stage.dart:115-124`); a refused reference keeps its outline | As in the still viewer | The affected stage |
| Save settings | Stale record, invalid data, or host failure | Keep draft and committed stage. For a conflict offer Use latest or Adopt the returned revision and keep the draft. | Explicit submit after adoption only | Popover or footprint field |
| Resolve pin | Saved slot missing or outside owning project | Draw no reference and show the saved-name explanation; replace or clear on the next Save | A read never changes the pin | Popover |
| Read picker | Obsolete or failed page | Ignore obsolete replies. Distinguish an I/O failure from no search matches. | Explicit read retry | Open picker |
| Read settings or footprint | Busy, unavailable host or storage read failure | Show a load alert with Try again and disable editing. Do not draw at an assumed scale. | Explicit read retry | Game-size stage |

## Resource bounds

| Resource | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Compare state and stills | Four candidates plus one reference; one stage decode in flight; at most 80 MiB of current source RGBA plus render copies | Refuse a fifth. Skip obsolete queued reads and release replaced stills. The inset reuses the active still. | Existing per-frame limit (`packages/assetweave_core/lib/src/media/media_types.dart:7-10`) | At most five current source stills regardless of slot size |
| Picker metadata | At most 50 rows per request; fetch more at the list boundary; coalesce searches | On refresh read through the loaded depth and preserve anchors by ID. Keep the cursor out of unrelated search scopes; virtualize rows. | Existing host and SQLite behavior | The database may scan an owning project's slot names for a substring; transferred metadata stays bounded per page |
| Picker thumbnails | Reuse the two-decode queue (`apps/assetweave_app/lib/src/media/media_thumbnails.dart:37-48`) for visible rows | Scroll or search invalidates obsolete work | Existing preview limit (`packages/assetweave_core/lib/src/media/media_types.dart:7-11`) | Independent of total slots |
| Game area | Fixed tile size in logical pixels; draw only the visible grid and clip art to the viewport | Large footprints do not create an image or texture of the footprint size | None | Work depends on the viewport and current stills, not footprint area |

## Flow & state gaps

1. Add checkboxes without changing grid activation or its one Tab stop. Keep compare mark order. In review, add the viewed candidate before entry if there is another mark and space to add it. Reconcile marks outside Compare against the active filter, not just against the first loaded page. During Compare leave a mismatched column in place. Apply D21 on explicit removal; if fewer than two marks remain, follow D6.
2. Activate a compare column by identity before using its review action. Before accepting another shortcut, clear the previous candidate's conflict and retry as single review does (`apps/assetweave_app/lib/src/media/review_session.dart:63-70`). Do not await preview or facts before capturing its observed candidate and slot. While a compare decision or export is pending, neither shortcuts nor clicks can activate another column. Reuse the feedback below the columns or shared grid. The filmstrip's existing focus shortcuts (`apps/assetweave_app/lib/src/media/review_widgets.dart:392-407`) take precedence over the compare bindings and route Enter, click and X through D18. Do not bind H, Page Up, Page Down, comma or period in Compare. Made-from navigation suspends the comparison in the Back stack and restores it without carrying an artwork-only target into Compare. Keep the footprint field's typing keys, including digits and `+`/`−`, out of the stage bindings.
3. Use the smallest per-cell Fit of the eligible stills, using the described first member's dimensions (`packages/assetweave_core/lib/src/media/media_types.dart:49-55`) rather than waiting for pixel buffers. Clamp shared pan once against the largest scaled extents. A refused media item shows its reason instead of entering the Fit calculation. Keep plain Left and Right for column activation even on the stage. Shift+arrows keep the existing 160-pixel pan step (`apps/assetweave_app/lib/src/media/media_viewer.dart:321-334`) for the whole Compare view. Up and Down, pointer, wheel and Home follow D15.
4. Open Game size for a saved link even if disconnected. Keep the 1920 × 1080 scale label and start on the approved mid-grey grid. Multiply the footprint dimensions by the tile size in pixels, then use the smaller ratio of those dimensions to source width and height. Do not floor fractional upscales. The shared stage aligns numbered candidates and the optional reference on the same baseline. The inset uses the active candidate. The selected reference uses the same contain rule with its own footprint, and only the stage names the reference. Re-centre on entry, then clamp pan to the bounds of the sprite or row at true scale.
5. Save tile size and pin with one mutation. Verify the proposed reference's ownership in that transaction. The picker presents a separate draft, restores focus as specified, and debounces the results announcement by 500 ms with the catalog scheduler. An unavailable pin opens the draft at None; Cancel leaves the stored ID unchanged. A failed picker read cannot masquerade as an empty result, and a failed settings read cannot masquerade as the default size.
6. Use disposable libraries and one injected clock per test. For an unavailable pin, seed the settings row with a well-formed slot ID that is absent from the fixture catalog and a saved label. Use a temporary game folder and library for the Windows screenshots. Keep the Godot editor and agent hand check at milestone close because it uses the owner's Darksail project.

## Mechanism ledger

| Mechanism | Build? | Reason |
|---|---|---|
| Compare view, common stage geometry and marked IDs | Yes | Independent Fit would distort the comparison. |
| New viewer decoder or decision path | No | Existing verified media and deliberate decision operations already handle the bytes and writes. |
| Audited sizing preferences and paged reference metadata | Yes | Preview settings persist independently of exports; the picker needs more than the loaded tree window. |
| Saved reference label | Yes | Needed only to name a reference that no longer resolves. Remove it only if a future design replaces the named unavailable-pin message. |
| Cross-project game links, MCP writes or new screen | No | Not part of M4 compare or game size. |

## Risks / trade-offs

- Comparing four large stills retains more pixels than single review. Reuse shared artwork frames, bound pending reads, and release frames when no longer shown.
- Searching slot names by substring may scan the owning project. Only open the query while the picker is in use, and never eagerly read media for matches.
- Fixed game scale can exceed the viewport. Clamp pan to the overflowing extent; resizing the viewport does not fit the artwork.

## ADRs

- **In force:** ADR-008 (selection), ADR-016 (host isolate), ADR-024 (paging), ADR-025, ADR-026 and ADR-028 (schema migrations), ADR-027 (catalog ordering), ADR-030 (game claims), ADR-031 (export leases).
- **To record during apply:** None.
