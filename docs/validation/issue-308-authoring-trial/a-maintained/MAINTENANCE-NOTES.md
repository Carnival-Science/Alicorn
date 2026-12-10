# Maintenance notes

Started 2026-12-10 16:47:53 CST; frozen approximately 16:53:20 CST (about 5 minutes 27 seconds).

## Stage A comparison snapshot

The preserved first version is in `stage-a/`: `main.odin`, `catalog_status.odin`, and `main_test.odin`.

## Changes and checks

- Changed initial profile presentation order to Travel, Live, Studio, preserving defaults by named profile. The row key remains profile-name based.
- Reworked `catalog_status.odin` into a padded compact card. The ready state shows the count and a separate full-width wrapping “Available for this session” line.
- Reduced root spacing and virtual-list viewport height to keep more upper controls visible in a 420 by 520 window. The existing Alicorn virtual list remains the scrollable catalog.
- Styled Monitoring options with the selected Tab variant; Home/End select Mono/Stereo only when the respective keyed Button is focused. Tab remains under normal retained focus traversal.
- TestUI coverage now includes Home/End, Tab leaving Stereo, enlarged-text compact layout, status content and first visible catalog row, as well as Stage A interactions.
- `./vendor/alicorn/tools/test.sh . --odin /private/tmp/alicorn-307-308-sdk/odin` — final run: 5 tests passed.
- `./vendor/alicorn/tools/build.sh main.odin --odin /private/tmp/alicorn-307-308-sdk/odin` — passed, with the same upstream Darwin compiler warning and duplicate `-lobjc` linker warning.
- `./vendor/alicorn/tools/check.sh . --odin /private/tmp/alicorn-307-308-sdk/odin` — completed without error (same upstream warning).

## Remaining verification

A compact-layout replay confirms Actions is present and the catalog's first row is realized, but the added attempt to open Restore defaults from that compact replay did not successfully open the menu, so compact modal reachability remains unverified. A direct TestUI lookup for the virtual-list node's internal scroll metrics also failed; the app still uses the documented `ui.virtual_list` API. Native visual inspection was not performed. The browser path remains unverified and needs program-lifetime state plus a browser-specific catalog path because browser builds have no Odin worker threads.
