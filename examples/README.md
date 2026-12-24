# Alicorn examples

Follow the numbered native applications in order. Ordinary application UI
uses only `alicorn:ui`, including the controlled form fields in step 2 and
worker lifecycle/virtualization in step 3. Later
lessons use lower-level runtime APIs only when demonstrating a specialized
runtime capability; both paths share the same UI context and retained Runtime.

Install Odin and the native prerequisites from
[Getting Started](../docs/getting-started.md) first.

| Step | Example | What it teaches |
|---|---|---|
| 1 | [Hello](01_hello/main.odin) | Typed `ui.run`, app-owned state, text, and a button |
| 2 | [Form](02_form/main.odin) | One-package controls, managed text buffers, accessible labels, and app-owned values |
| 3 | [Async List](03_async_list/main.odin) | Typed `ui.run` lifecycle, app-owned worker/page storage, incremental wake adoption, `ui.key_scope`, scoped virtualization, and true idle |
| 4 | [Custom Surface](04_custom_surface/main.odin) | Retained GPU geometry inside a clipped UI panel; resize and DPI-aware updates |
| 5 | [Inspector](05_inspector/main.odin) | Retained tree, focus, semantic actions, and invalidation causes |
| 6 | [Secondary Windows](06_secondary_windows/main.odin) | Opening and closing a tool window with independent application state |
| 7 | [Appearance](07_simple_appearance/main.odin) | Direct colors, panels, borders, rounded surfaces, and fixed-size boxes |
| 8 | [Control Gallery](08_control_gallery/README.md) | The complete public surface: controls and validation, virtualized collections, tabs, drag reorder, split/Grid layout, positioned text, surfaces, overlays, menus, notices, motion, and themes |
| 9 | [Retained Motion](09_retained_motion/main.odin) | Native per-window demand scheduling, paint-only analytic translation, and opt-in layout continuity |
| 10 | [Live Theme](10_live_theme/main.odin) | Compiled theme loading, validation, and live replacement |
| 11 | [Third-Party Component](11_third_party_component/main.odin) | A reusable public-API compound control with a typed theme contract, unusual per-instance styling, adaptive focus identity, accessible Button behavior, and interruptible motion |
| 12 | [Custom Segmented Control](12_custom_segmented_control/main.odin) | A third-party control that owns its complete visual presentation while public Button owners provide hit testing, focus, semantics, and activation |
| 13 | [Surface Gradients](13_surface_gradients/main.odin) | Theme-resolved horizontal and vertical two-stop semantic surface fills with rounded geometry and clipping |
| 14 | [Shape Primitives](14_shape_primitives/main.odin) | Bounded circle, arc, and cubic Bezier surfaces plus opt-in circular Button hit geometry |
| 15 | [Host-Owned SDL_GPU](15_host_owned_sdl_gpu/main.odin) | A host owning the SDL window, device, command buffer, target, and event loop while Alicorn supplies retained UI and the SDL_GPU presenter |
| 15* | [WebGPU Feasibility](15_webgpu_feasibility/main.odin) | The opt-in shared WebGPU fixture: offscreen readback, compositor slices, effects, and device-loss probes |
| 16 | [Native WebGPU UI](16_native_webgpu_ui/main.odin) | Opt-in `webgpu.run` (`alicorn:ui/webgpu`) using SDL3 input and the shared Hosted_Runtime/WebGPU surface presenter, with an app-owned wake callback probe |
| 17 | [Browser WebGPU UI](17_browser_webgpu_ui/main.odin) | `ui.run` on `js_wasm32` with async WebGPU bootstrap, browser input, and demand-driven frames |
| 18 | [Composable Select Parts](18_composable_select_parts/main.odin) | A copyable userland Select: custom trigger/row parts, semantic List_Box groups, virtual reveal, modal keyboard/type-ahead input, focus restoration, and an application-owned pinned Recent group |
| 19 | [Timeline Lab](19_timeline_lab/main.odin) | Native scroll feel across a 100,000-row virtual list, horizontal waveform, nested controls, and pannable 2D session map; optional buffered trace; SDL_GPU and WebGPU |
| 19 | [Browser AliKit Showcase](19_browser_alikit_showcase/README.md) | Real AliKit selection, progress, notice, and dialog packages on the shared native/browser WebGPU renderer |
| 20 | [Recording Review](20_responsive_overlays/README.md) | Responsive fit-content panels, clipped scrolling, accessible application menus and confirmation dialogs |
| 21 | [Portable Lifetime](21_portable_lifetime/README.md) | Application-owned resources and asynchronous completion across native and browser hosts |
| 22 | [State and Reuse](22_state_and_reuse/README.md) | How the screen follows state, what a click costs, and a deliberate stale value that is reported with its source line |

Run a lesson from the repository root. The runner resolves Odin and native
linker dependencies, builds the selected program, and launches it:

```sh
./tools/run_example.sh 01_hello
./tools/run_example.sh 05_inspector --inspector
./tools/run_example.sh 08_control_gallery
./tools/run_example.sh 11_third_party_component
./tools/run_example.sh 12_custom_segmented_control
./tools/run_example.sh 13_surface_gradients
./tools/run_example.sh 14_shape_primitives
./tools/run_example.sh 18_composable_select_parts
./tools/run_example.sh 19_timeline_lab --renderer=sdl_gpu
./tools/run_example.sh 19_timeline_lab --renderer=webgpu
./tools/run_example.sh 19_browser_alikit_showcase
./tools/run_example.sh 20_responsive_overlays --large-text
./tools/run_example.sh 21_portable_lifetime
./tools/run_example.sh 22_state_and_reuse
```

```powershell
.\tools\run_example.ps1 -Example 01_hello
.\tools\run_example.ps1 -Example 05_inspector -AppArgs @('--inspector')
.\tools\run_example.ps1 -Example 08_control_gallery
.\tools\run_example.ps1 -Example 11_third_party_component
.\tools\run_example.ps1 -Example 12_custom_segmented_control
.\tools\run_example.ps1 -Example 13_surface_gradients
.\tools\run_example.ps1 -Example 14_shape_primitives
.\tools\run_example.ps1 -Example 18_composable_select_parts
.\tools\run_example.ps1 -Example 19_timeline_lab -AppArgs @('--renderer=webgpu')
.\tools\run_example.ps1 -Example 19_browser_alikit_showcase
.\tools\run_example.ps1 -Example 20_responsive_overlays -AppArgs @('--large-text')
.\tools\run_example.ps1 -Example 21_portable_lifetime
.\tools\run_example.ps1 -Example 22_state_and_reuse
```

Use `--odin PATH` on the shell runner or `-Odin PATH` on PowerShell to select
an Odin executable explicitly. Add `--speed` or `-Speed` for an optimized
build. Program arguments follow the example name on the shell runner and use
`-AppArgs` on PowerShell.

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
   (`./tools/run_example.sh 03_async_list --smoke`).
4. In `04_custom_surface`, change the waveform function or segment count. The
   application description stays idle while scheduled callbacks update the
   retained surface geometry.
5. In `05_inspector`, press **F9**, choose Tree, Focus, Work, and Causes, then
   press **P** and click an app control to pick it without activating it.
   **Escape** closes the inspector. To keep it open while triggering the
   intentional duplicate-key diagnostic, run:

   ```sh
   ./tools/run_example.sh 05_inspector --inspector-open --identity-error
   ```

6. In `06_secondary_windows`, open and close a child window, then compare its
   counter and lifecycle with the main window. The tool window is opened with
   `ui.window_open`, which takes the same callbacks as `ui.run`.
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

## Opt-in WebGPU examples

`15_webgpu_feasibility`, `16_native_webgpu_ui`, `17_browser_webgpu_ui`, and
`19_browser_alikit_showcase` use the WebGPU renderer. (`15_host_owned_sdl_gpu`
is the SDL_GPU host-owned presentation lesson.) These examples are opt-in and
need the pinned wgpu-native `v29.0.1.1` runtime described
in [`webgpu-toolchain.md`](../dependencies/webgpu-toolchain.md).
Build them with `tools/build_examples.ps1` or `tools/build_examples.sh`, which
pass `-define:WGPU_SHARED=true` for example 16; on Windows the script also
stages `SDL3.dll` and `wgpu_native.dll` beside the executable:

```powershell
.\tools\build_examples.ps1
.\out\examples\16_native_webgpu_ui.exe
```

```sh
./tools/build_examples.sh
./out/examples/16_native_webgpu_ui
```

On macOS, the release packager can bundle the SDK-matched shared wgpu-native
library into an app bundle and smoke-check a first presented frame:

```sh
bash tools/build_native_release.sh \
  --metadata examples/16_native_webgpu_ui/package.json \
  --sdl-linkage static \
  --webgpu \
  --output out/native-package/macos-webgpu
```

The command needs the Odin `dev-2026-12` SDK with the hash-verified macOS
arm64 wgpu-native v29.0.1.1 library installed as described in
[`webgpu-toolchain.md`](../dependencies/webgpu-toolchain.md). Hosted CI builds and
launches a WebGPU package on macOS; that is not physical-GPU acceptance evidence.

Examples 17 and 19 have browser build scripts and must be served over localhost
because WebGPU requires a secure context. Example 19 also builds as a native
WebGPU lesson through `tools/build_examples`; its native entry uses
`ui/webgpu.run`, and its browser entry compiles the same Odin/AliKit composition
for `js_wasm32`. See the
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
the Control Gallery. `tools/run_example` is the recommended path for any
numbered lesson because it supplies the `alicorn:ui` collection and platform
linker settings automatically.

For application-owned session files, see the headless
[durable restoration fixture](../tests/fixtures/durable_restoration/main.odin)
and its [restart checks](../docs/durable-ui-restoration.md). For the Runa text
integration probe, see [`tools/runa_text/main.odin`](../tools/runa_text/main.odin).
