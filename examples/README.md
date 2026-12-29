# Alicorn examples

## Learning path

Start with [Getting Started](../docs/getting-started.md). The directory numbers
are stable identifiers. For a first tour, follow these eight programs.

1. [Hello](01_hello/main.odin) keeps a counter in an ordinary struct.
2. [Form](02_form/main.odin) binds fields directly to your data.
3. [State and Reuse](22_state_and_reuse/README.md) measures one click and diagnoses a stale summary.
4. [Appearance](07_simple_appearance/main.odin) changes the look of a panel.
5. [Recording Review](20_responsive_overlays/README.md) keeps actions reachable in a small window and restores focus after confirmation.
6. [Inspector](05_inspector/main.odin) connects an interaction to the work it caused.
7. [Async List](03_async_list/main.odin) adopts worker results and displays a large collection.
8. [Secondary Windows](06_secondary_windows/main.odin) gives each window independent state.

For a small app to copy, try the [checklist](../docs/idiomatic-alicorn.md).
Use the [Control Gallery](08_control_gallery/README.md) to compare treatments,
study how controls work together and exercise the public API.

## Launch a specific example

Run from the full checkout. The scripts start the app in its package directory.
For PowerShell use `./tools/run.ps1`, replace `--alikit-root` with `-AliKitRoot`,
use `-Renderer SDL_GPU` for the explicit SDL_GPU override, and pass application
arguments with `-AppArgs`.

```powershell
./tools/run.ps1 examples/05_inspector
./tools/run.ps1 examples/10_live_theme -AppArgs @('--live-theme', 'theme.json')
./tools/run.ps1 examples/16_native_webgpu_ui
```

Prepare [AliKit](08_control_gallery/README.md) for the Gallery and AliKit
Showcase. Native `ui.run` examples use the WebGPU renderer by default and need
the [WebGPU toolchain](../dependencies/webgpu-toolchain.md); pass
`--renderer=sdl-gpu` / `-Renderer SDL_GPU` (or `--backend=sdl-gpu` on example
16 and `--renderer=sdl_gpu` on Timeline Lab) for the explicit SDL_GPU
comparison. The browser versions have their own build and serve instructions.

| ID | Example | What it teaches | From the checkout root (shell) |
|---|---|---|---|
| 1 | [Hello](01_hello/main.odin) | Typed `ui.run`, app-owned state, text, and a button | `./tools/run.sh examples/01_hello` |
| 2 | [Form](02_form/main.odin) | One-package controls, managed text buffers, accessible labels, and app-owned values | `./tools/run.sh examples/02_form` |
| 3 | [Async List](03_async_list/main.odin) | Typed `ui.run` lifecycle, app-owned worker/page storage, incremental wake adoption, `ui.key_scope`, scoped virtualization, and true idle | `./tools/run.sh examples/03_async_list` |
| 4 | [Custom Surface](04_custom_surface/main.odin) | Retained GPU geometry inside a clipped UI panel; resize and DPI-aware updates | `./tools/run.sh examples/04_custom_surface` |
| 5 | [Inspector](05_inspector/main.odin) | Retained tree, focus, semantic actions, and invalidation causes | `./tools/run.sh examples/05_inspector -- --inspector` |
| 6 | [Secondary Windows](06_secondary_windows/main.odin) | Opening and closing a tool window with independent application state | `./tools/run.sh examples/06_secondary_windows` |
| 7 | [Appearance](07_simple_appearance/main.odin) | Direct colors, panels, borders, rounded surfaces, and fixed-size boxes | `./tools/run.sh examples/07_simple_appearance` |
| 8 | [Control Gallery](08_control_gallery/README.md) | The complete public surface: controls and validation, virtualized collections, tabs, drag reorder, split/Grid layout, positioned text, surfaces, overlays, menus, notices, motion, and themes | `./tools/run.sh examples/08_control_gallery` |
| 9 | [Retained Motion](09_retained_motion/main.odin) | Native per-window demand scheduling, paint-only analytic translation, and opt-in layout continuity | `./tools/run.sh examples/09_retained_motion` |
| 10 | [Live Theme](10_live_theme/main.odin) | Compiled theme loading, validation, and live replacement | `./tools/run.sh examples/10_live_theme -- --live-theme theme.json` |
| 11 | [Third-Party Component](11_third_party_component/main.odin) | A reusable public-API compound control with a typed theme contract, unusual per-instance styling, adaptive focus identity, accessible Button behavior, and interruptible motion | `./tools/run.sh examples/11_third_party_component` |
| 12 | [Custom Segmented Control](12_custom_segmented_control/main.odin) | A third-party control that owns its complete visual presentation while public Button owners provide hit testing, focus, semantics, and activation | `./tools/run.sh examples/12_custom_segmented_control` |
| 13 | [Surface Gradients](13_surface_gradients/main.odin) | Theme-resolved horizontal and vertical two-stop semantic surface fills with rounded geometry and clipping | `./tools/run.sh examples/13_surface_gradients` |
| 14 | [Shape Primitives](14_shape_primitives/main.odin) | Bounded circle, arc, and cubic Bezier surfaces plus opt-in circular Button hit geometry | `./tools/run.sh examples/14_shape_primitives` |
| 15 | [Host-Owned SDL_GPU](15_host_owned_sdl_gpu/main.odin) | A host owning the SDL window, device, command buffer, target, and event loop while Alicorn supplies retained UI and the SDL_GPU presenter | `./tools/run.sh examples/15_host_owned_sdl_gpu` |
| 15* | [WebGPU Feasibility](15_webgpu_feasibility/main.odin) | The opt-in shared WebGPU fixture: offscreen readback, compositor slices, effects, and device-loss probes | `./tools/run.sh examples/15_webgpu_feasibility` |
| 16 | [Native WebGPU UI](16_native_webgpu_ui/main.odin) | Default `ui.run` using SDL3 input and the shared Hosted_Runtime/WebGPU surface presenter, with an app-owned wake callback probe; `--backend=sdl-gpu` selects the explicit SDL_GPU comparison | `./tools/run.sh examples/16_native_webgpu_ui` |
| 17 | [Browser WebGPU UI](17_browser_webgpu_ui/main.odin) | `ui.run` on `js_wasm32` with async WebGPU bootstrap, browser input, and demand-driven frames | [Build and serve](17_browser_webgpu_ui/README.md) |
| 18 | [Composable Select Parts](18_composable_select_parts/main.odin) | A copyable userland Select: custom trigger/row parts, semantic List_Box groups, virtual reveal, modal keyboard/type-ahead input, focus restoration, and an application-owned pinned Recent group | `./tools/run.sh examples/18_composable_select_parts` |
| 19 | [Timeline Lab](19_timeline_lab/main.odin) | Native scroll feel across a 100,000-row virtual list, horizontal waveform, nested controls, and pannable 2D session map; optional buffered trace; default WebGPU with `--renderer=sdl_gpu` override | `./tools/run.sh examples/19_timeline_lab` |
| 19 | [Browser AliKit Showcase](19_browser_alikit_showcase/README.md) | Real AliKit selection, progress, notice, and dialog packages on the shared native/browser WebGPU renderer | `./tools/run.sh examples/19_browser_alikit_showcase --alikit-root .deps/alicorn-kit` |
| 20 | [Recording Review](20_responsive_overlays/README.md) | Responsive fit-content panels, clipped scrolling, accessible application menus and confirmation dialogs | `./tools/run.sh examples/20_responsive_overlays` |
| 21 | [Portable Lifetime](21_portable_lifetime/README.md) | Application-owned resources and asynchronous completion across native and browser hosts | `./tools/run.sh examples/21_portable_lifetime` |
| 22 | [State and Reuse](22_state_and_reuse/README.md) | How the screen follows state, what a click costs, and a deliberate stale value that is reported with its source line | `./tools/run.sh examples/22_state_and_reuse` |
| 23 | [Equalizer](23_equalizer/README.md) | A curve, grid and markers described with the experimental `ui.canvas`, with no redraw code | `./tools/run.sh examples/23_equalizer` |

## What the lessons have in common

Applications started with `ui.run` change their state and stop there. They do not
request updates after a button, a key, a menu command or a worker result, because
the host does. The few `invalidate_root` calls left are in drag and scroll
callbacks, in after-frame work, in a component that closes itself while
describing (18), and in programs that own their loop (15, and the scripted checks
in 09). The guide has the
[full table](../docs/guide.md#when-the-interface-updates).

## Try each lesson

1. In `01_hello`, change the greeting or count label, then activate the count
   button.
2. In `02_form`, edit the name, toggle the checkbox, adjust the slider, and
   compare the application-owned values shown at the bottom.
3. In `03_async_list`, watch 500-row pages arrive, scroll while they load, and
   select rows. The list describes only visible records. The worker publishes
   completed prefixes under a mutex and calls `ui.wake`; `on_wake` adopts the
   latest prefix, and the host describes the list once afterward. Wakes can coalesce, and the host
   returns to event wait after the worker completes. Pass `--smoke` to check
   completion and bounded post-load descriptions
   (`./tools/run.sh examples/03_async_list -- --smoke`).
4. In `04_custom_surface`, change the waveform function or segment count. The
   application description stays idle while scheduled callbacks update the
   retained surface geometry.
5. In `05_inspector`, press **F9**, choose Tree, Focus, Work, and Causes, then
   press **P** and click an app control to pick it without activating it.
   Note the button identity in Tree. Press **Escape**, activate **Activate and
   record a cause**, then reopen with **F9**. Compare Work and Causes with the
   action count. The button should keep its identity. To keep it open while triggering the
   intentional duplicate-key diagnostic, run:

   ```sh
   ./tools/run.sh examples/05_inspector -- --inspector-open --identity-error
   ```

   In the diagnostic, find both calls to `emit_intentional_duplicate`.
   Both labels get the same key. Give each declaration a distinct stable ID
   and run with the same flags again. The collision should disappear.

6. In `06_secondary_windows`, open and close a child window, then compare its
   counter and lifecycle with the main window. The tool window is opened with
   `ui.open_window`, which takes the same `ui.Program` as `ui.run`.
7. In `07_simple_appearance`, change panel fill, border, or swatch colors.
8. In `08_control_gallery`, tour six sections of the public API: foundations,
   controls, collections, layout and surfaces, overlays and commands, and motion
   and themes. Validate the form, scroll the virtual list, close and dirty a
   document tab, drag a row to reorder it, resize the split, open the modal and
   context menu, switch to the light theme, and activate the named icon buttons.
   To dogfood live color theme editing, edit
   `examples/08_control_gallery/theme.json` while the app is open, then choose
   **Reload Theme**. A color-only edit updates the accent without relayout;
   invalid JSON or changed theme structure keeps the last good palette active.
   Pass `--smoke` to describe every section plus the modal once and exit. See the
   [gallery notes](08_control_gallery/README.md) and
   [component recipes](../docs/recipes.md) for copyable snippets.
9. In `09_retained_motion`, select **Editor** and **Settings** repeatedly.
   The marker should retarget smoothly while ordinary app builds remain idle
   between selections. Leave the window alone after it settles; no motion timer
   or presentation should continue. Minimize and restore during movement to
   verify that restore samples the current position once without replaying
   missed frames. Run `--motion-validation --diagnostics` for an initial
   selection retarget, a bounded smoke exit, and an automatic diagnostics
   capture after the marker has settled. Select **Rotate documents** repeatedly,
   including mid-movement: buttons slide to their new slots and are clickable
   there at once. `main.odin` is the lesson; `validation.odin` holds the scripted
   native checks.
11. In `11_third_party_component`, select options quickly, focus **Balanced**,
    then resize below the wide-layout threshold and back. The third instance
    keeps the same recipe while using its own purple token, pill geometry, larger
    labels, and a disabled choice. Inspect the accessibility tree: each named
    rail is a group and each enabled choice is a Button with selected state and
    Press action. The component package imports only `alicorn:ui` and
    `alicorn:runtime`; its theme JSON is embedded by the demo and checked once
    through a typed required/optional role contract. See its [authoring notes](11_third_party_component/README.md).
12. In `12_custom_segmented_control`, use Tab and Space, click the custom
    segments, and resize the window through the horizontal-to-vertical layout
    transition. The two controls use independent application state and one
    component recipe; the second changes its token, corner geometry, spacing,
    sizing, and disabled treatment. The package draws its own track, segment,
    label, hover cue, focus frame, and animated selection marker while retaining
    Alicorn Button semantics and hit testing. See its [authoring notes](12_custom_segmented_control/README.md).
13. In `13_surface_gradients`, compare the inactive and active tab surfaces,
    then inspect the vertical Pulse meter gradient. The stops are ordinary
    extension-color roles bound to theme tokens; resize the window to see the
    rounded surface and gradient field remain clipped as one unit. See the
    [example notes](13_surface_gradients/README.md).
14. In `14_shape_primitives`, click the Gain knob, use Tab and Space, inspect
    the output arc, and follow the curved signal cable. The Button keeps its
    ordinary keyboard/accessibility contract while pointer hits use the
    inscribed circle. See the [example notes](14_shape_primitives/README.md).
18. In `18_composable_select_parts`, compare the compact and rich Select
    appearances, open both, navigate with Up/Down/Home/End, type a prefix,
    press Enter or Escape, and click outside the popup. Focus the compact
    trigger and press **Ctrl+1** to pin the current value into the
    application-owned Recent group. The package uses public Button,
    visual-part, semantic-collection, virtual-list, modal-overlay,
    interaction-scope, after-frame, and theme facilities without changing the
    stock Select. See its [authoring notes](18_composable_select_parts/README.md).
19. In [Timeline Lab](19_timeline_lab/README.md), compare SDL_GPU and WebGPU.
    Try slow fractional movement, a fast flick and reversal, diagonal panning,
    pointer movement during momentum, nested handoff, and pointer-centered
    zoom. Leave the app untouched after motion settles. The optional trace is
    buffered and exported only when requested; it records pre-presentation
    frame readiness, not GPU or display completion.
22. In `22_state_and_reuse`, mute a few tracks and watch the summary above them.
    Then run it with `--broken-cache` and the stale description check to see a
    wrong count reported with its source line. See the
    [example notes](22_state_and_reuse/README.md).
23. In `23_equalizer`, move a band and resize the window. The curve follows both
    without any redraw code.

## Native WebGPU default and the SDL_GPU override

Native `ui.run` examples now use the WebGPU renderer by default:
`15_webgpu_feasibility`, `16_native_webgpu_ui`, `17_browser_webgpu_ui`,
`19_browser_alikit_showcase`, `19_timeline_lab` and every ordinary numbered
lesson. (`15_host_owned_sdl_gpu` is the SDL_GPU host-owned presentation lesson;
`09_retained_motion --motion-validation` uses the reference host directly.)
Native builds need the pinned wgpu-native `v29.0.1.1` runtime described in
[`webgpu-toolchain.md`](../dependencies/webgpu-toolchain.md); on Windows the
Odin SDK already includes it, and macOS/Linux require the setup script once.
Build every example with `tools/build_examples.ps1` or
`tools/build_examples.sh`, which link the shared wgpu-native runtime; on
Windows the script also stages `SDL3.dll` and `wgpu_native.dll` beside the
executables:

```powershell
.\tools\build_examples.ps1
.\out\examples\16_native_webgpu_ui.exe
```

```sh
./tools/build_examples.sh
./out/examples/16_native_webgpu_ui
```

The explicit SDL_GPU development override remains available with
`-Renderer SDL_GPU` on the Windows scripts,
`--renderer=sdl-gpu` / `--sdl-gpu` on the shell helpers, or
`-define:ALICORN_RENDERER=sdl_gpu`. Timeline Lab accepts `--renderer=sdl_gpu`
at launch, example 16 accepts `--backend=sdl-gpu`, and a program can call
`ui.run_sdl_gpu` explicitly.

On macOS, the standard release packager bundles the SDK-matched shared
wgpu-native library into the app bundle and smoke-checks a first presented
frame:

```sh
bash tools/build_native_release.sh \
  --metadata examples/16_native_webgpu_ui/package.json \
  --sdl-linkage static \
  --output out/native-package/macos-webgpu
```

The command needs the Odin `dev-2026-12` SDK with the hash-verified macOS
arm64 wgpu-native v29.0.1.1 library installed as described in
[`webgpu-toolchain.md`](../dependencies/webgpu-toolchain.md). Pass `--sdl-gpu`
for the explicit SDL_GPU package. Hosted CI builds and launches a WebGPU package
on macOS; that is not physical-GPU acceptance evidence.

Examples 17 and 19 have browser build scripts and must be served over localhost
because WebGPU requires a secure context. Example 19 also builds as a native
WebGPU lesson through `tools/build_examples`; its native entry uses `ui.run`
(`ui/webgpu.run` remains a compatibility alias), and its browser entry compiles
the same Odin/AliKit composition for `js_wasm32`. See the
[`17_browser_webgpu_ui/README.md`](17_browser_webgpu_ui/README.md) and
[`19_browser_alikit_showcase/README.md`](19_browser_alikit_showcase/README.md).

## Build and validation

`tools/build_examples.ps1` (Windows) and `tools/build_examples.sh` (macOS and
other Unix-like shells) compile the numbered application lessons. Both
foundation CI jobs run this check. `tools/check.ps1` and `tools/check.sh` also
compile internal validation fixtures, which live under `tests/fixtures` rather
than in the beginner-facing example list.

The starter and Control Gallery also have older dedicated runners:

```powershell
.\tools\native_hello.ps1
.\tools\widget_gallery.ps1
```

```sh
./tools/native_hello.sh
./tools/widget_gallery.sh
```

The `widget_gallery` runner name is retained for compatibility; it launches
the Control Gallery. For individual lessons, use the
[launch table](#launch-a-specific-example). The older numbered runner accepts
only a subset of these directories.

For application-owned session files, see the headless
[durable restoration fixture](../tests/fixtures/durable_restoration/main.odin)
and its [restart checks](../docs/durable-ui-restoration.md). For the Runa text
integration probe, see [`tools/runa_text/main.odin`](../tools/runa_text/main.odin).
