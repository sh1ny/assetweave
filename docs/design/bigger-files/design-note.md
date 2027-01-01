# Disk use and free space design note

This note covers how AssetWeave shows the size of a library and how it warns before a capture that won't fit on the drive. It belongs to the change `bigger-files`. The owner approved it on 2027-01-01 with answers A, A and A. The look and the words are binding.

| File | What it is |
|---|---|
| `mockup.html` | The mockup. Open it in a browser and pick a state, or use `?state=short&theme=dark&size=1024x720`. |
| `screenshots/` | Every state in both themes at 1440 × 900, ten at 1024 × 720 (`compact-1024-`) and two at 1920 × 1080 (`wide-1920-`). `all-lines` shows every status bar and action bar text on one page. |
| `design-note.md` | This note. |

Every name, number and shape is invented. The mockup follows the merged app (160c2a9) where the app differs from the older capture mockup: field style, file rows, action bar and status bar. Browser text and icons only approximate Flutter's.

Hatched text marks a limit that isn't decided: `limit per file` and `total limit`. The total limit is 128 MiB today. It may have to rise with the limit per file, so it is a placeholder too. The hatching is not part of the app.

## Where the library size goes

It goes in the status bar, right after the library path. That is the one place in the workbench that names the library, and it is visible on every page. It uses the same small grey text as the path, so it adds no pane, button or colour.

| State | Text | Tooltip |
|---|---|---|
| First count running | Counting library size… · 212.4 GiB free | The same as "Counted" |
| Counted | Library 18.4 GiB · 212.4 GiB free | The library size covers artwork, files still being saved and the database. Drive F: has 212.4 GiB free. |
| Counting again | Library 18.4 GiB · 212.4 GiB free · Counting again… | The same as "Counted" |
| Couldn't count, no earlier number | Library size unknown · 212.4 GiB free | AssetWeave couldn't count the library folder. It counts again after the next capture or when you reopen the app. |
| Couldn't count again | Library 18.4 GiB at 13:31 · 212.4 GiB free | The last count failed, so this is the size at 13:31. AssetWeave counts again after the next capture or when you reopen the app. |
| Free space unknown | Library 18.4 GiB · Free space unknown | Windows didn't report the free space on drive F:. |
| Both unknown | Library size unknown · Free space unknown | AssetWeave couldn't count the library folder, and Windows didn't report the free space on drive F:. |

- AssetWeave counts when a library opens and after each capture, from the app or from an agent. There is no button for it.
- "Counting again…" appears only when a count takes longer than 400 ms, the same delay the capture progress uses. It comes last, so the numbers don't move.
- The time of the count appears only after a failed recount, because only then can the number be old. If that count was on an earlier day, the text gives the date: "at 28 Dec".
- While the library is opening or unavailable, this text is absent.
- "Files still being saved" is everything in the library's `staging` folder, including unfinished copies from earlier captures.
- A small library uses MiB.

## Before a capture

The action bar gets one line between Cancel and the shortcuts. The bar doesn't scroll, so the line is next to Capture wherever the user is in the form.

| State | Line in the action bar | Capture |
|---|---|---|
| No files | (nothing) | On, as today |
| Fits | Needs 412.6 MiB · 212.4 GiB free | On |
| Too little space | 316.4 MiB more needed (error icon, `errorInk`) | Off |
| Free space unknown, A | Needs 96.4 MiB · Free space unknown | On |
| Free space unknown, B | Needs 96.4 MiB · Free space unknown | Off |

The number covers all files in the list, whether they become one artwork or are captured separately. If Windows doesn't give the size of a file, the line says "Needs at least 96.4 MiB".

Too little space and unknown free space also show a notice at the top of the form, where the form's other messages already appear.

| State | Style | Title | Body | Button |
|---|---|---|---|---|
| Too little space | error | Drive F: doesn't have enough space | These 5 files need 412.6 MiB, and 96.2 MiB is free. Free up 316.4 MiB more, or remove files from the list. Your files and details are still here. | Check again |
| Too little space, one file | error | Drive F: doesn't have enough space | This file needs 28.4 MiB, and 12.0 MiB is free. Free up 16.4 MiB more. Your file and details are still here. | Check again |
| Free space unknown, A | neutral | The free space on drive F: is unknown | You can still capture. If the drive fills up, the artwork being saved is not added, and your files and details stay here. | None |
| Free space unknown, B | warning | Capture is off because the free space on drive F: is unknown | AssetWeave can't tell if these files fit. Make sure the drive is connected, then check again. Your files and details are still here. | Check again |

- AssetWeave reads the free space when the form opens, when the files change, when the window gets the focus back, and on Check again, Capture and Try again.
- If a check changes nothing, the notice adds "Checked at 14:07." Otherwise the button would seem to do nothing.
- When the files fit again, the notice goes away and Capture is on.
- While Capture is off, "Capture 5 separately" is off too, and Ctrl+Enter moves the focus to Check again.
- The notice is announced when it appears but does not take the focus. The line in the action bar is not announced, because it repeats the notice.

Recommendation for unknown free space: A. The capture already has to handle a full drive, so B protects nothing more. B would stop all captures on a drive that never reports its free space.

## When the drive fills up during a capture

The notice goes in the same place and takes the focus, like every failed capture today. During the capture, the progress display replaces the action bar as it does now, without a space line.

| Case | Title | Body | Buttons |
|---|---|---|---|
| One artwork | Drive F: filled up, so nothing was captured | Nothing was added to the library. Your files and details are still here. Free up 42.8 MiB more, then try again. | Try again |
| Separate artworks | Drive F: filled up after 2 of 5 artworks | Saved to Dock crane: crane_tower and crane_arm. The 3 files below are not saved, and your details are still here. Free up 188.0 MiB more, then try again. It saves only these 3. | Try again |
| Separate, more than 5 saved | Drive F: filled up after 19 of 24 artworks | Saved to Dock crane: crane_part_01, crane_part_02, crane_part_03 and 16 more. The 5 files below are not saved, and your details are still here. Free up 188.0 MiB more, then try again. It saves only these 5. | Try again, Back to Dock crane |

- Saved files leave the list, as they do today. Each file that stays says "Not saved" after its size.
- If the first of several separate artworks fails, the title is "Drive F: filled up, so nothing was captured".
- Up to 5 saved names are listed. With more, the notice lists 3 and a count. Back to Dock crane opens the asset page, which shows the saved artworks, and keeps the draft.
- Try again reads the free space first. If the files fit, it captures the files in the list, and no saved artwork is captured twice. If they don't, it copies nothing, and the notice gets the new numbers and "Checked at 14:07."
- If enough space is free by then, "Free up … more, then try again." becomes "There is enough space now. Try again." If the free space is unknown, it becomes "Free up space on the drive, then try again."
- Capture follows the table above, so it is off while the space is too small. Try again stays on because it also checks the space.

## Units

All sizes use B, KiB, MiB, GiB and TiB, with one decimal. The app writes MiB today, and Windows Explorer's "GB" is the same size as a GiB, so free space matches what Explorer shows. A size moves to the next unit at 1024. The existing formatter drops ".0" from exact sizes; free space, space needed and library size keep it, so the text doesn't change width.

Space needed and space missing round up. Free space rounds down. The text then never says that something fits when it doesn't.

## Narrow window

At 1024 × 720 all texts fit on one line in both bars. They also fit at 960 × 640. When the status bar is short of room, the library path is cut with "…" first, and the sizes stay whole. The notice takes one more line of text at most.

## Reused and new

Reused: `CapturePanel` for all notices, `AwButton`, the file row's status text, the `awCaption` style, and the existing colour roles. There are no new tokens, so this folder has no `tokens.json`.

New:

1. A text after the library path in the status bar, 16 px from it, `awCaption` in `subtle`.
2. A line in the action bar, 16 px after Cancel, `awCaption` in `muted`. When space is short it has the 16 px error icon and uses `errorInk`.
3. GiB and TiB in the size formatter.
4. "Not saved" as a file row status.

Numbers in both lines use tabular figures. Lowest contrast in either theme: `subtle` 6.4, `muted` 7.2 and `errorInk` 7.8 on `chrome`.

The mockup writes "1 file". The app writes "1 files" today, which should be fixed along with this.

## Design rules

The design follows these rules from the shared UI principles: 2 (tabular numbers), 16 (one status line), 22 (one notice place for one idea) and 23 (an old number shows its age). It adds no chart, setting, delete or clean-up.

## Questions for the owner

1. **What happens when the free space is unknown?** A, capturing stays possible with a notice (recommended). B, capturing is off until a check succeeds.
2. **What happens to the unfinished copy when the drive fills up?** Today AssetWeave keeps it in the library's `staging` folder, and trying again writes a second copy. On a full drive the unfinished copy takes the space the user needs. A, remove the unfinished copy that this capture just wrote; the original file is not touched (recommended). B, keep it as today, so the user has to free more space each time. The drawn numbers assume A. The words work for both.
3. **Should Capture be off when the space is too small?** A, off, with the missing amount next to it (recommended). B, on, and pressing it shows the notice.
