# Preset Workbench

Build and launch from this directory with:

```sh
ALICORN_ODIN=/path/to/odin ./vendor/alicorn/tools/run.sh main.odin
```

The app starts with Travel, Live, Studio in that order; Studio and Live are enabled, Travel is off. Stereo monitoring is selected and the workspace name is `Studio session`. **Reverse profiles** changes presentation order while each profile keeps its own enabled state. At 420×520, workbench content scrolls vertically; the preset list retains its own virtual scroll viewport. **Actions → Restore defaults** opens a confirmation surface. The preset catalog is virtualized and its 1,000-item completion is adopted from one native worker wake.

`main` exports `App` and `render(^App, ^ui.UI)` for downstream replay. A replay can initialize the text buffer with `ui.text_buffer`, call `render`, then destroy it with `ui.text_buffer_destroy`. For native lifecycle, `on_start` creates the catalog producer; `on_wake` adopts its synchronized result; `on_stop` joins and destroys the thread before app state is released.

Run the deterministic interaction checks with:

```sh
ALICORN_ODIN=/path/to/odin ./vendor/alicorn/tools/test.sh .
```

Escape dismisses an open Actions menu or confirmation and returns focus to Actions. The Monitoring options publish selected state on their button semantics and a group value. Appearance colors follow the host's default light/dark environment.
