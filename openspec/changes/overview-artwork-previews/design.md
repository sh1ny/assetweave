# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components (new component, or 3+ with directed relationships) | Yes | The asset page starts using the media session and the viewer pane. Today only the slot page does (`apps/assetweave_app/lib/src/workbench.dart:1801-1832`). |
| T2 State (persistent state, caches, 3+ state machine) | Yes | A picture tile moves between waiting, loading, shown, refused and busy. Nothing new is stored. |
| T3 Concurrency (background work, workers/isolates, async, retries) | Yes | Previews and facts arrive from the app host after the user may have moved on. |
| T4 Boundaries (data format, migration, shared interface, IPC, external) | Yes | Two typed records of the core's overview read gain a field (`packages/assetweave_core/lib/src/catalog_overview.dart:11-32`). |
| T5 Volume (grows without a fixed bound) | Yes | A slot can hold any number of candidates, and an asset any number of artworks. |
| T6 Risk (security, money, data loss, unrecoverable user data) | No | Every new path reads. |

TIER: FULL

## Context

Scope and the owner's answers are in `proposal.md`.

**Approved mockup.** `docs/design/overview-artwork-previews/mockup.html` at commit `0cbea902dc9c1646aedaf7ae773117a4c775993b`, approved by the owner on 2026-12-22. Its look is binding. `design-note.md` beside it lists the measurements, the words and the few details the mockup does not draw. A difference in the built app is fixed or listed for the owner to accept.

**The grouped read.** `CatalogOverview.project` returns each asset's first selected artwork, and `CatalogOverview.asset` returns each slot's selected candidate. Each runs in one `BEGIN` snapshot over at most 50 IDs. Neither returns anything for a slot without a selection. The slot grid orders candidates by `placed_at DESC, id DESC` (`packages/assetweave_core/lib/src/candidates.dart:295-297`), and an index on `(slot_id, placed_at, id)` exists (`packages/assetweave_core/lib/src/store/migrations/0002_catalog.dart:62`).

**The rows.** Both pages draw an `OverviewRow` with one plain `details` string and an `OverviewThumbnail` (`apps/assetweave_app/lib/src/project_panes.dart:393-597`).

**The Artwork grid.** `_ArtworkTile` prints the artwork's kind and has no tap handler (`apps/assetweave_app/lib/src/capture_panels.dart:651-733`). `_ArtworkGrid` keeps the page at the visible rows when items are inserted, using a fixed 136 px stride (`capture_panels.dart:562-596`). `ArtworkPane` already owns one `ThumbnailQueue` for its slot rows (`capture_panels.dart:406`). A queue runs at most two reads and drops a cancelled ticket that has not started (`apps/assetweave_app/lib/src/media/media_thumbnails.dart:37-49`).

**The slot tile.** `_TileState` already handles everything an Artwork tile needs: the one-second Loading tag, one retry after a busy decode, the damaged note for the session, and the refusal words (`apps/assetweave_app/lib/src/media/media_pane.dart:673-752`).

**The viewer.** `MediaSession.openArtwork` opens artwork with no candidate and no decisions (`apps/assetweave_app/lib/src/media/media_session.dart:505-512`). The inspector and Escape already work when a viewer is open without a slot (`workbench.dart:921-927`, `workbench.dart:986-996`). Two things assume a slot:

- `_sync` resets the session only when the library or the slot ID changes (`media_session.dart:249`). Moving from one asset page to another would leave the old artwork open.
- `refresh` returns at once without a slot (`media_session.dart:322`), so an outside change would not reach the open artwork's facts.

**Interface rules.** The rows follow "status sits on the picture" and the grid follows "keyboard first" from the owner's interface principles. The empty box with a border breaks "quiet fallbacks" on purpose: it is today's empty marker, and the approved mockup keeps it.

## Decisions

### D1: Return the fallback in its own field of the grouped read

- **Choice:** Add `newestUnselected` (the existing `OverviewSelection` record, or null) to `OverviewSlot` and `newestUnselectedArtworkId` to `ProjectAssetOverview`. Each is filled only where nothing is selected. One correlated subquery per read picks the newest candidate with `hidden = 0 AND review_state <> 'rejected'`, inside the existing snapshot.
- **Rejected:** Put the fallback in the existing `selected` and `firstSelectedArtworkId` fields with a flag. `ReviewSession` reads `selected` as the slot's selection (`apps/assetweave_app/lib/src/media/review_session.dart:222`), so a missed flag would present unselected artwork as selected. Reading each slot's first grid page from the app was also rejected, because it makes one host call per row.
- **Reversal cost:** Low. The only caller is the app in this repository.
- **Important:** Yes; binds the shared core interface.
- **Chosen by:** user. The brief says the grouped read returns the fallback and rows make no reads of their own.

### D2: Show the existing viewer pane inside the asset page

- **Choice:** `ArtworkPane` receives the media session. While `media.viewer` is set it shows `MediaPane`, which already draws the viewer, focuses the stage and reports a save. Otherwise it shows its slot rows and grid. The grid leaves the tree while the viewer is open, which cancels its waiting previews. The pane's state keeps the scroll offset and the ID of the focused tile, and restores both on return. If the tile is no longer in the loaded list, the pane keeps the offset and focuses the grid (S5). It checks only the loaded list, so it needs no facts and reads nothing. A save that finishes after Escape shows its notice on the asset page through the same notice widget, which stops being private to `media_pane.dart`.
- **Rejected:** Keep the grid mounted but hidden behind the viewer. It would keep its scroll position for free, but its waiting previews would still run, and the spec says work for items out of view does not start. A separate route or window was also rejected, because it would need a second way to handle Escape, focus and the inspector.
- **Reversal cost:** Low.
- **Important:** No; it is how the approved click-to-open behaviour is built.
- **Chosen by:** agent.

### D3: Tie the viewer to the asset when no slot is open

- **Choice:** `_sync` also counts a changed asset ID as a change and resets the session. `refresh` without a slot reads the open artwork's facts and does nothing else.
- **Rejected:** Have `ArtworkPane` close the viewer when it is disposed. The session would then depend on widget lifetime, and opening the capture form over a viewer would close it.
- **Reversal cost:** Low.
- **Important:** No.
- **Chosen by:** agent.

### D4: Share the slot tile's preview loading

- **Choice:** Move the loading part of `_TileState` into one widget, `TilePreview` in `media/media_tile_preview.dart`, that owns the ticket, the Loading timer and the busy retry, and passes the result to a builder. Move the drawing of the picture, refusal and tags beside it. The slot tile and the Artwork tile both use them. The widget takes separate width and height limits, because an Artwork tile is wider than it is tall. It also takes a flag that says whether its grid is in view, and requests nothing until the flag is true. The Artwork grid sets the flag from `SliverConstraints.remainingPaintExtent > 0`, read with a `SliverLayoutBuilder` around the grid. Flutter builds the first tile of a grid that is entirely below the viewport, to measure it. Without the flag that tile would load. The slot grid fills its pane and always passes true.
- **Rejected:** Use `OverviewThumbnail` in the grid. It shows one icon for every failure, so damaged and unsupported artwork would look the same. Copying the slot tile's code was rejected because the two copies would have to change together.
- **Reversal cost:** Low.
- **Important:** No.
- **Chosen by:** agent.

### D5: Give the Artwork grid one Tab stop, like the slot grid

- **Choice:** One focus node for the grid. Arrow keys, Home and End move the focused tile and scroll it into view. Enter and Space open it.
- **Rejected:** Make every tile a Tab stop. The grid builds only visible tiles, so Tab would leave the grid at the last built tile and never reach the ones below.
- **Reversal cost:** Low.
- **Important:** No; it applies the slot grid's existing keyboard behaviour (`media_pane.dart:543-570`).
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Artwork grid, slot rows and asset rows | History panel, new actions, caches, jobs, settings | Low | Yes | user |
| S2 | Fallback | Newest candidate not hidden and not rejected | Newest shown candidate whatever its review | Low | Yes | user |
| S3 | Marking | Dashed frame and words | Corner badge, or text alone | Low | Yes | user |
| S4 | Small slot pictures | Selections only | Fallback there too | Low | Yes | user |
| S5 | Return when the tile left the loaded page | Keep the scroll position and focus the grid | Load pages until the tile is found | Low | Yes | user |
| D1 | Read shape | Separate fields filled only where nothing is selected | Reuse the selection fields with a flag; a read per row | Low | Yes | user |
| D2 | Viewer on the asset page | `MediaPane` in place of the grid; position kept by the pane | Hidden mounted grid; separate route | Low | No | agent |
| D3 | Viewer lifetime | Reset on asset change; refresh facts without a slot | Close from widget disposal | Low | No | agent |
| D4 | Tile previews | One shared loading widget that waits until its grid is in view | `OverviewThumbnail`; a copy | Low | No | agent |
| D5 | Keyboard | One Tab stop with arrow keys | A Tab stop per tile | Low | No | agent |

## Assumptions

None.

## Carried constraints

- **C1:** An unselected candidate is never returned in a selection field. Kind: invariant. Destination: spec: `specs/asset-slot-catalog/spec.md` → Requirement: Return the newest eligible candidate where nothing is selected.
- **C2:** The fallback skips hidden and rejected candidates, and a row that shows it always says so in words. Kind: invariant. Destination: spec: `specs/desktop-workbench/spec.md` → Requirement: Show the newest candidate where nothing is selected.
- **C3:** Slot rows and Artwork tiles on the asset page share one thumbnail queue, so the page never runs more than two loads. Kind: invariant. Destination: spec: `specs/desktop-workbench/spec.md` → Requirement: Show artwork pictures on the asset page.
- **C4:** A tile's grid can build its first tile while no part of the grid is in view, so building a tile must not start a load by itself. Kind: invariant. Destination: doc comment: `apps/assetweave_app/lib/src/media/media_tile_preview.dart` `TilePreview`.
- **C5:** The viewer can be open without a slot, and then belongs to the asset. Kind: invariant. Destination: doc comment: `apps/assetweave_app/lib/src/media/media_session.dart` `MediaSession._sync`.

## Diagrams

### Who reads what (T1, T4)

```mermaid
flowchart LR
  Project[Project page rows] --> Capture[Capture workbench]
  Asset[Asset page rows and grid] --> Capture
  Asset -- open artwork --> Media[Media session]
  Asset -- while a viewer is open --> Pane[MediaPane and viewer]
  Pane --> Media
  Asset --> Queue[Page thumbnail queue, two at a time]
  Project --> Queue2[Page thumbnail queue, two at a time]
  Capture -- one overview read per page of 50 --> Host[App host]
  Media --> Host
  Queue --> Host
  Queue2 --> Host
  Host --> Core[Core catalog and media]
```

### Artwork tile (T2)

```mermaid
stateDiagram-v2
  [*] --> TextTile: opaque kind, no read
  [*] --> Waiting: picture kind comes into view
  Waiting --> LoadingTag: one second passes
  Waiting --> Picture: verified pixels
  LoadingTag --> Picture: verified pixels
  Waiting --> Refused: damaged, unsupported or over a limit
  LoadingTag --> Refused: damaged, unsupported or over a limit
  Waiting --> Busy: decode timed out
  LoadingTag --> Busy: decode timed out
  Busy --> Waiting: shown again, once
  Waiting --> [*]: scrolled away, ticket cancelled
```

### Open, change elsewhere, return (T3)

```mermaid
sequenceDiagram
  participant User
  participant Page as Asset page
  participant Media as Media session
  participant Agent
  User->>Page: Click a tile
  Page->>Page: Keep the scroll offset and tile ID
  Page->>Media: openArtwork(id)
  Page->>Page: Remove the grid, cancel waiting previews
  Agent->>Media: New artwork committed (watermark)
  Media->>Media: Read the open artwork's facts
  User->>Media: Escape
  Media-->>Page: viewer is null
  Page->>Page: Rebuild the grid at the kept offset
  alt The tile is in the loaded list
    Page->>Page: Find it by ID, reveal and focus it
  else It is not
    Page->>Page: Focus the grid, keep the offset
  end
```

## State & Ownership

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Fallback candidate | Core overview read | One read | Read again when the content version changes, with the rest of the overview (`capture_workbench.dart:119-121`) | Catalog rows |
| Open artwork and its facts | `MediaSession` | Until Back, or until the library, asset or slot changes | Facts are read again when the content version changes | Catalog and content store |
| Scroll offset and focused tile ID | `_ArtworkPaneState` | While the asset page is mounted, including under its viewer | A tile that is gone falls back to the kept offset | In memory |
| Tile preview, Loading tag | The shared preview widget | While the tile is built | Requested again when the artwork ID or the pixel limits change | Content store |
| Busy retry counts | `_ArtworkPaneState` | While the asset page is mounted | An entry is removed when its preview succeeds or is refused for another reason | In memory |

## Failure & Visibility

| Component | Fails / dies mid-operation | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Overview read | Host or storage error | Rows stay usable and say "Summary unavailable", as today | Yes, it only reads | User, in the row and the alert |
| Row picture | Damaged, unsupported, busy or failed | The row shows today's 14 px icon, in the dashed frame when not selected | Yes | User. Opening the slot or the artwork gives the reason. |
| Tile preview | Refused by the media reader | The tile shows the reason in words | Yes. A busy one is retried once when shown again. | User, on the tile |
| Tile preview | Host call throws | The tile shows "Preview unavailable" | Yes, when the tile is built again | User, on the tile |
| Viewer | Read fails | The viewer's existing error with Try again | Yes | User |
| Save started in the viewer, finished after Escape | Any result | The notice appears on the asset page (D2) | The user decides | User |

## Resource Bounds

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Overview read | 50 IDs and 24 selection previews per call, as today | `INVALID_REQUEST` | Existing | One call per loaded page at any size. The asset read already counts every candidate of the requested slots (`packages/assetweave_core/lib/src/candidates.dart:343-351`), so its cost keeps the same order. The project read gains a search through the candidates of assets with no selection. In a scratch SQLite database with 50 such assets, 500 slots and 100,000 candidates, two thirds of them rejected, that search averaged 0.7 ms. If every candidate is rejected it has to visit them all. A plain scan of the same 100,000 rows averaged 2.4 ms. |
| Previews on the asset page | Two running loads for rows and tiles together | Later tickets wait in order | Existing decode limits | A tile holds a ticket only while it is built and its grid is in view (D4). Slot rows keep today's rule: a built row holds one. |
| Pixels in memory | Visible tiles only, resized to the tile | Released when the tile leaves the view | None | Unchanged by library size |
| Busy retry map | One entry per artwork whose decode timed out on this page | Two attempts, then the tile keeps the reason | None | Bounded by loaded artwork |

## Flow & State Gaps

1. **The candidate changes between the overview read and the preview.** The row shows the artwork the overview named. The next refresh corrects it. The preview reads by artwork ID, so it cannot show a different picture.
2. **The user leaves while a preview or facts read is running.** The existing epoch and ticket checks drop the late result. D3 makes an asset change start a new epoch.
3. **New artwork arrives while the viewer is open.** On return the page looks up the tile by ID, not by index. If its row is outside the kept viewport, the page scrolls the least needed to show it. A refresh keeps the number of loaded pages, not the last artwork (`capture_workbench.dart:179-182`), so arrivals can push the tile out of the list. Gap 4 covers that.
4. **The opened tile is not in the loaded list on return,** because newer artwork pushed it out or an agent hid it. The page loads nothing, keeps the offset and focuses the grid (S5). The first tile in view becomes the focused tile, so arrow keys start there. Load more still reaches a tile that was pushed out.
5. **A made-from link is followed inside the viewer.** The session's existing back stack handles it. The last Back returns to the asset page.
6. **The capture form opens over the viewer.** The form replaces the content as today. Closing it shows the viewer again. The asset page was unmounted, so the later return finds the tile but not the exact offset.
7. **The newest eligible candidate is an opaque file or a damaged picture.** The row shows its icon. It does not skip to an older one, because the words name the newest candidate that is not hidden or rejected.
8. **The selected candidate is hidden.** Hiding keeps the selection, so the row still shows it as selected, as today. Only the fallback skips hidden candidates.
9. **An artwork record has its own hidden flag,** separate from the candidate's. The fallback uses the candidate's flag, as the slot grid and the shown count do.
10. **The words when a newer candidate is rejected.** The owner approved "Showing newest, not selected" for this case too.

## Mechanism Ledger

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| Separate fallback fields | Yes | A mixed field would show unselected artwork as selected, and nobody would notice | None |
| Shared preview widget | Yes, by moving code | Two copies of the busy and damage handling would drift apart | None |
| Asset check in `_sync` | Yes | Artwork from another asset would stay on screen after navigation | None |
| New index or stored fallback | No | The existing index serves the search | A measured slow overview on a real library |
| Thumbnail cache across pages | No | Out of scope, and previews load in view order | Owner request |
| Search for the opened tile on return | No | The owner chose to keep the scroll position (S5) | Owner request |
| Clearing the New tag on open | No | Not asked for. The tag keeps today's rule. | Owner request |

## Risks / Trade-offs

- The slot tile changes when its loading code moves. → Its existing tests in `media_workbench_test.dart` run unchanged and must stay green.
- Taller tiles show fewer artworks at once. → The owner saw the 168 px tiles in the mockup and did not object.
- Rows and tiles share two loads, so on a page with many slots the visible rows load before the tiles. → Only items in view queue, so the wait is one screen of pictures.

## ADRs

- **In force, constraining this change:** ADR-015 and ADR-018 in `DESIGN.md` §7, and the thumbnail bound in §6.1.
- **To record during apply:** None. No boundary, format or pattern changes.
