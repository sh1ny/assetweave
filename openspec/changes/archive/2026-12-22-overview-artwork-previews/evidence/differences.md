# Differences between the mockup and the built app

Each picture shows the planned view on the left and the built one on the right, dark above light.

| Picture | What it compares |
|---|---|
| [asset-page.png](asset-page.png) | The asset page at 1440 × 900 |
| [project-page.png](project-page.png) | The project page at 1440 × 900 |
| [rows.png](rows.png) | The row states |
| [tiles.png](tiles.png) | The tile states |

The built side is a release build of the app with a temporary library and the mockup's invented pictures. A small start program, not part of this change, filled the library, opened the pages and saved what the app drew. It also put the pointer and the keyboard focus on a tile. The damaged and unsupported files and the slow loading are real. The app has no page like the mockup's `rows` and `tiles` boards, so those two pictures are put together from rows and tiles cut out of the built pages. The labels above them are not part of the app.

## Fixed during the comparison

A picture in a tile could start half a pixel down, and its stripes then broke in the middle. Pictures in tiles and rows now start on a whole pixel. A test covers the tiles.

## Accepted differences

The owner accepted all 11 on 2026-12-22 ("Yes, accept all 11 and open the PR").

Differences 1 to 5 were in the app before this change, and this change does not touch them.

1. **Top bar.** The app has the "Connect a game project" button and three icon buttons. The mockup leaves them out. The arrow in the breadcrumb is an icon, and the mockup draws a text character.
2. **Left panel.** The app also shows the project count, a plus button, the project's date, icons, "New slot" and "New asset". The highlighted project has a 1 px line at its left edge and keeps its highlight while an asset is open. Asset and slot names are heavier and start 13 to 16 px further right, after their icon. The open asset's name and the slot names use the normal text colour. The mockup draws the open asset in the highlight's text colour and the slots muted. Slot entries are 36 px tall, and the mockup draws them 32 px tall.
3. **Right panel.** The app also shows the stage, "Change stage…", "Edit notes" and the stage history. Its headings and lines sit a few pixels away from the drawn ones.
4. **Bottom bar.** The app adds a green dot, the time of the last change and "Exports up to date".
5. **Row size and order.** Rows are 82 px tall, and the mockup draws 84 px. The row contents start 1 px further left, the stage label is 2 px shorter, and the tiles below three rows start 6 px higher. The project page lists assets by name, so Beehive comes first. The mockup puts Watering can first.
6. **Dashed frame.** Size, colour, stroke, dash and gap match the design note. The dashes start at another point of the outline, so they meet the corners differently.
7. **Checker backdrop.** The app starts the checker with the other of its two squares in the light theme's tiles and in some rows. The colours and the square size match.
8. **Text position.** The breadcrumb, the "Slots", "Artwork" and "Assets" headings, the button labels and the file names in tiles sit 1 px lower than drawn.
9. **Hover in the light theme.** The hovered tile's fill is one colour step (of 255) lighter than drawn. The edge matches.
10. **Sample data.** The library has no game project, so slot rows say "Not exported: no game project is connected" and Watering can says "0 exported". The mockup shows an export and "Nothing selected, nothing exported". Held 48 has 4 candidates, because the mockup's own tiles list four, while its row says 3. In `rows.png` Watering can has 4 slots, because Shop 24 belongs to it there.
11. **Small slot pictures in `rows.png`.** The built asset rows show them at the right, as on the project page. The mockup's `rows` board leaves them out.
