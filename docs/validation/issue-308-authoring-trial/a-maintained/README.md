# Preset Workbench

Build and launch with `./vendor/alicorn/tools/run.sh main.odin --odin /private/tmp/alicorn-307-308-sdk/odin`. Use Tab/Space or pointer to edit the workspace field, toggle profiles, reverse their order, and change Monitoring. Monitoring uses a stronger selected tab treatment; Home and End select Mono and Stereo while one option is focused. Actions opens a menu; Restore defaults opens a confirmation dialog with separate Confirm and Cancel actions. Escape closes the menu or dialog.

The catalog status card reports its ready count and displays “Available for this session” on a wrapping line. The preset catalog uses Alicorn's virtual list so only the visible range is realized and the catalog remains scrollable.

For deterministic replay, initialize `App.workspace` with `ui.text_buffer`, pass `render(&app, ctx)` and `render_overlays` to TestUI, and destroy the buffer after closing the harness. Native `ui.run` owns the app for the blocking session; its catalog thread is joined in `on_stop`. Browser `ui.run` returns immediately, so app state needs program lifetime. The native worker path requires a browser-specific alternative because browser builds have no Odin worker threads.
