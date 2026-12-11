# Field Session Cueboard

`App` and `render(^App, ^ui.UI)` are exported from `main.odin`. The native entry point starts async catalog preparation with `on_start`, adopts its published count on the waker-driven redraw, and joins the worker in `on_stop`. The session label buffer is destroyed after `ui.run` returns.

The native window opens at 430 × 540 logical points with text scale 1.5. Rundown has a content-sized card and stable keys tied to recording indexes. Its initial display order is Footsteps, Closing call, Wind pass, Opening ambience; Reverse changes display order only. The Cue library uses a fixed-height virtual list and scroll viewport. Monitoring uses three keyboard accessible Buttons with visible checkmark and selected treatment; a focused group scope maps Home and End to Stereo and Mono. The catalog status card shows the loaded count and, when ready, a wrapping “Available for this take” note.

Reset is a separate Actions choice followed by explicit Confirm or Cancel. Escape dismisses the menu or confirmation surface and restores focus to its opener.

Checks run with Odin `dev-2026-12-nightly:709b1cf` and Alicorn consumer revision `f6f824e0211cdc0be205d8b7f8f4b0475d76718a`:

```sh
ALICORN_ODIN=/private/tmp/alicorn-307-308-sdk/odin ./vendor/alicorn/tools/check.sh .
ALICORN_ODIN=/private/tmp/alicorn-307-308-sdk/odin ./vendor/alicorn/tools/test.sh .
```

Both commands passed. The five deterministic app checks cover defaults/reordering, reset cancel, cue label formatting, initial state association across reordered identities, and Monitoring Home/End selection. Alicorn emits a Darwin native-menu stack-lifetime warning during both checks; it is from the vendored library.

Maintenance changed `main.odin`, `main_test.odin`, `starter_cue_catalog_status.odin`, and this note. The six-minute maintenance work ran from 20:29 to 20:32 CST. The initial submission and Stage A snapshot were preserved separately. No native screenshot or TestUI geometry check was performed.
