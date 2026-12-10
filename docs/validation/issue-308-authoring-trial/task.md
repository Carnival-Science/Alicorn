# Preset Workbench

Build a small settings app for choosing session presets. Use the Alicorn
consumer archive, published docs and examples supplied with the task. The
application should use ordinary Odin state and supported Alicorn APIs. Keep
the feature set small enough to read and maintain.

- Start with a **Workspace name** field containing `Studio session`. It accepts
  keyboard input and Unicode text. The field has a visible keyboard focus
  indicator and a meaningful accessible name.
- Show a **Profiles** panel containing Studio, Travel and Live in that order.
  Each row has its own enabled checkbox. Studio and Live start enabled and
  Travel starts off. All three use one reusable row procedure. **Reverse
  profiles** reverses the rows without transferring their state or focus
  identity to other profiles. The procedure that draws Profiles owns its
  content-sized container and nests another container for the rows.
- An **Actions** control opens a menu with **Restore defaults**. That command
  asks for confirmation before restoring the workspace name and enabled
  profiles. Escape dismisses the menu or confirmation and returns keyboard
  focus to its opener. Confirm and Cancel have distinct actions.
- Display a scrollable **Presets** catalog with 1,000 deterministically named
  presets, `Preset 0001` through `Preset 1000`. Only realize the visible range
  and a small overscan. Use a native background job to prepare the catalog and
  indicate **Presets ready: 1000** once its result is adopted. No polling or
  ongoing redraw after loading. Reuse the supplied catalog status component.
- Compose a two-option **Monitoring** control with visible selection for Mono
  and Stereo. It starts in Stereo. Both pointer and keyboard input work.
  Supply an accessible name and selection state using the documented parts
  or interaction APIs.
- Let the native host follow its appearance settings. Keep text and focus
  legible in light and dark appearance. Use the ordinary application entry
  point. Keep the application safe when its underlying session stops.
- Deliver a buildable native app, a short usage note and deterministic checks
  for the main interactions. If the sources build for the browser, document
  its different application lifetime and what happens to the native catalog
  job. Record missing prerequisites and partial results accurately.

Application package `main` exposes `App` and its `render(^App, ^ui.UI)`
procedure for downstream replay. Include a short note describing how to
initialize and tear down an app for those checks. For reproducibility, record
the elapsed time, attempted build/test commands, doc paths used, and any work
you could not finish.
