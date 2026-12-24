# 08 · Control Gallery

The Control Gallery is Alicorn's flagship native example. It opens on the
**Signal Workbench**: a waveform you can scrub, three rotary knobs, output
meters, and transport. Six more pages cover settings, collections, drawing,
overlays, motion and themes, and the AliKit component packages. Everything is
ordinary application code over the public `alicorn:ui` and `alicorn:runtime`
APIs, plus the pinned AliKit packages, on the SDL_GPU host.

![Signal Workbench in Ember](media/workbench-ember.png)

Three treatments, **Ember**, **Paper**, and **Hardware**, restyle the whole
app over one shared `App` value. They change typography, density, corners,
control metrics, indicator and knob anatomy, surface materials, and
state-transition responses, not only colors.

| Ember | Paper | Hardware |
|---|---|---|
| ![Ember](media/treatments-ember.png) | ![Paper](media/treatments-paper.png) | ![Hardware](media/treatments-hardware.png) |

## What the recording shows

The [showcase recording](media/control-gallery-showcase.mp4) is one session in
this application. The Workbench and the other pages use the stable public APIs
named in the [feature map](#feature-map). The appearance editor behind the
Inspector toggle and `theme.json` live reload are experimental, and the
Components page renders the pinned AliKit packages.

| In the video | What Alicorn is doing | Source |
|---|---|---|
| **Signal Workbench.** The knobs are dragged and the playhead is scrubbed across the waveform. | Rotary knobs are custom controls. Each one uses a circular hit target and takes **scoped pointer capture**, so a drag keeps working after the pointer leaves the knob and Cancel restores the starting value. The waveform is **retained GPU geometry** republished only when its inputs change, and the playhead and meters move by **retained motion** without an application tick. | [`rotary.odin`](rotary.odin), [`workbench.odin`](workbench.odin) |
| **Controls and Overlays.** A setting is chosen and a confirmation dialog opens, then closes with Escape. | The dialog is **content-sized** on both axes. Escape dismisses it through the dialog's interaction scope, and focus returns to the button that opened it. | [`controls.odin`](controls.odin), [`overlays.odin`](overlays.odin) |
| **One value, three treatments.** A single drag on the Paper card's knob, and the Ember and Hardware cards follow in the same frames. | Each card is one shared application state rendered under a different **registered theme**, using its own typography, density, corners, control anatomy, materials, and state transitions. Using a control describes the page once more, so every view of the value agrees with no update call in the gallery. The cards then settle to zero work. | [`motion_themes.odin`](motion_themes.odin), [`treatments.odin`](treatments.odin) |
| **Use.** The whole application switches to Paper, then to Hardware. | **Typed themes** replace the treatment live. Retained nodes keep their identity and focus, and buttons animate their state with eased, immediate, or spring transitions. | [`shell.odin`](shell.odin), [`treatments.odin`](treatments.odin) |
| **Narrow window.** The same build at 520 units wide. | The sidebar becomes a top bar and the panels stack. Knob columns are as wide as their captions, and side-by-side panels share the tallest one's height. The gallery uses public layout APIs for these sizes: intrinsic (fit-content) sizing, wrapping, and panel composition. | [`shell.odin`](shell.odin), [`parts.odin`](parts.odin) |

The knobs expose `Slider` semantics, keyboard adjustment, and
assistive-technology value actions, so a screen reader can increment, decrement,
or set their value through the same interaction scope. A live screen-reader
session has not been run against the gallery; the checks are `testui` and
interaction tests.

## Run it

The gallery is the only part of Alicorn that uses AliKit. From the repository
root, check out the AliKit revision pinned in
[`dependencies.lock.json`](dependencies.lock.json) once (and again whenever the
lock changes), then run the gallery:

```powershell
.\tools\bootstrap_alikit.ps1
.\tools\run_example.ps1 -Example 08_control_gallery
```

```sh
sh tools/bootstrap_alikit.sh
./tools/run_example.sh 08_control_gallery
```

The runners refuse a `.deps/alicorn-kit` checkout at a different revision or
with uncommitted changes. To build against your own AliKit checkout while
changing both libraries, pass `-AliKitRoot PATH` / `--alikit-root PATH` or set
`ALIKIT_ROOT`; the runners then only warn if its revision differs from the lock
or it has uncommitted changes.

The legacy `tools/widget_gallery.ps1` / `tools/widget_gallery.sh` runners still
launch this example. To build without launching:

```powershell
odin build examples\08_control_gallery -collection:alicorn=. -collection:alikit=.deps\alicorn-kit <AccessKit arguments> -out:out\alicorn_widget_gallery.exe
```

`tools\common.ps1`'s `Get-AlicornAccessKit` supplies the AccessKit compiler
arguments; the runners pass them for you.

## Try it

1. **Workbench.** Drag a knob vertically (Shift for fine control), or focus it
   and use the arrow keys, Page Up/Down, Home and End. Drag across the
   waveform to scrub the playhead; the drag stays with the plot outside its
   bounds. Stop and Play drop and restore the meters.
2. **Controls.** Clear the display name and choose **Save** to see app-owned
   validation add the `.Invalid` semantic state.
3. **Collections.** Scroll the 500 recordings, sort presets by any column,
   close and reopen a document tab, and drag a signal-chain stage.
4. **Surfaces.** Drag the filter pad; the spectrum and readouts follow it.
   Switch between Ember, Paper, and Hardware to compare the split divider's
   theme-resolved resting color.
5. **Overlays.** Open the dialog and press Escape; focus returns to its opener.
   Post a notice, then tick **Use the treatment's notice card**.
6. **Motion & themes.** Turn a knob in any of the three preview cards and
   watch the others follow, then choose **Use**. On the Motion & themes page,
   switch between Ember's inherited sans-serif, Paper's Newsreader display and
   italic caption, and Hardware's Atkinson Mono treatment. The text identity,
   focus, semantics, and application values remain stable. Tick **Reduce
   motion** to see indicators snap.
7. **Components.** The AliKit Segmented Control, Radio Group, Progress, Notices
   card and Dialog, restyled by the active treatment.

The sidebar's **Appearance** picker switches treatments, the runtime default
palette, or the `theme.json` palette from any page. Primary+1…7 select pages
and Primary+R reloads `theme.json` from the native View menu.

## Feature map

| Capability | Where | API status |
|---|---|---|
| Theme-bound Display family and authentic italic specimen (Paper: Newsreader; Hardware: Atkinson Mono) | [`treatments.odin`](treatments.odin), [`motion_themes.odin`](motion_themes.odin), [`assets/fonts/newsreader/`](assets/fonts/newsreader/) | Stable: `Font_Family`, `Style_Theme.font_families`, `Text_Style.slant` |
| Treatment themes: palette, Button recipes, control metrics, motion policy | [`treatments.odin`](treatments.odin) `gallery_treatment_theme` | Stable: `Style_Theme`, `style_theme_register` |
| Typed treatment specs: type roles, density, corners, anatomy | [`treatments.odin`](treatments.odin) `Treatment_Spec` | Application code (plain Odin struct) |
| State transitions: eased (Ember), immediate (Paper), spring press (Hardware) | [`treatments.odin`](treatments.odin) | Stable: `Button_State_Transitions`, `Button_State_Visuals` |
| Analytic relief on panels, wells, and Hardware buttons | [`treatments.odin`](treatments.odin), [`parts.odin`](parts.odin) `gallery_panel` | Stable: `style_material_register`, `Button_Surface_Treatment` |
| Static two-stop gradients (panels, meters, swatches) | [`parts.odin`](parts.odin), [`workbench.odin`](workbench.odin), [`layout_surfaces.odin`](layout_surfaces.odin) | Stable: `surface_gradient_to` |
| Named visual parts (hover, selection, focus ring, indicators) | [`shell.odin`](shell.odin), [`parts.odin`](parts.odin) `gallery_row_paint`, [`rotary.odin`](rotary.odin) | Stable: `visual_part_attach` |
| Rotary knob: circular hit, capture drag, keys, Slider semantics, assistive Increment/Decrement/Set_Value | [`rotary.odin`](rotary.odin) `gallery_knob` | Stable: `button_begin(presentation=.Custom, pointer_hit_shape=.Circle)`, `ui.pointer_capture_begin`, `ui.interaction_scope` with `semantic_actions`, `ui.interaction_semantic_action_next` |
| Natural sizing: knob columns as wide as their captions, a content-width dialog, panels and cards sharing the tallest height | [`rotary.odin`](rotary.odin), [`overlays.odin`](overlays.odin), [`workbench.odin`](workbench.odin), [`motion_themes.odin`](motion_themes.odin) | Stable: `LAYOUT_SIZE_FIT_CONTENT` width, fit-content Row stretch |
| Scrubbable playhead and XY pad with capture and cancellation | [`workbench.odin`](workbench.odin), [`rotary.odin`](rotary.odin) `gallery_xy_pad` | Stable: scoped pointer capture (#220) |
| Retained motion: nav indicator, playhead, meters, motion demo | [`shell.odin`](shell.odin), [`workbench.odin`](workbench.odin), [`motion_themes.odin`](motion_themes.odin) | Stable: `ui.motion`; Reduce Motion through `Style_Environment.accessibility` |
| Retained geometry: waveform and spectrum, republished after layout; waveform sampling accounts for the shared mesh budget | [`workbench.odin`](workbench.odin) `gallery_update_signal`, [`main.odin`](main.odin) `gallery_generate_geometry` | Stable: `gpu_geometry_surface` |
| Positioned content: axis labels, knob parts, meter scale | [`workbench.odin`](workbench.odin), [`rotary.odin`](rotary.odin) | Stable: `ui.positioned_text`, `position_child` |
| Circle, arc, and cubic Bezier shapes | [`rotary.odin`](rotary.odin), [`layout_surfaces.odin`](layout_surfaces.odin) | Stable: `surface_shape_*` |
| Split divider: themed resting, hover, and drag colors | [`layout_surfaces.odin`](layout_surfaces.odin) `gallery_split_demo` | Stable: `split_divider` roles and explicit color |
| Fit-content confirmation dialog with focus restoration | [`overlays.odin`](overlays.odin) `gallery_dialog_overlay` | Stable: `modal_overlay_begin`, fit-content layout (#240) |
| Custom notice card | [`overlays.odin`](overlays.odin) `gallery_notice_card` | Stable: `notice_set_presentation` (#239) |
| Context menu, tooltip, native View/Help menus | [`overlays.odin`](overlays.odin), [`main.odin`](main.odin) | Stable |
| Virtual list (file browser), sortable preset grid, document tabs, drag reorder, scroll region | [`collections.odin`](collections.odin) | Stable: `ui.virtual_list`, `grid_begin`, `tab_bar`, `drag_source`/`drop_target` |
| Split pane with a details grid | [`layout_surfaces.odin`](layout_surfaces.odin) | Stable: `split_begin`, `grid_begin` |
| Live theme replacement keeping retained identity | [`main.odin`](main.odin) `gallery_theme_output_adopt` | Stable: `style_theme_replace_prepare`/`commit` |
| `theme.json` live color reload | [`main.odin`](main.odin), [`motion_themes.odin`](motion_themes.odin) | **Experimental**: live color editing contract |
| Appearance editor and its inspector | [`appearance_editor.odin`](appearance_editor.odin) | **Experimental**: #252 typed-style candidate prototype; diagnostics are behind the **Inspector** toggle |
| AliKit components | [`alikit_showcase.odin`](alikit_showcase.odin) | External packages pinned in `dependencies.lock.json` |

The Gallery embeds Newsreader regular and italic only as optional demonstration
assets (947,348 font bytes, plus the upstream OFL license and provenance). The
family is registered with each Runtime and remains resident until that Runtime
is destroyed; switching away from Paper changes the theme binding but does not
unload the registered faces. Ordinary Alicorn applications do not include these
Gallery assets, and the reduced consumer-source archive omits the Gallery.

`main.odin` owns application state, the theme compilation worker, native menus,
smoke mode, and the after-frame hook. That hook and `gallery_drag` are the only
two places in the gallery that request an update. `shell.odin` owns the sidebar, compact
top bar, and per-section scroll regions.

## Smoke, tests, and review flags

```powershell
.\tools\run_example.ps1 -Example 08_control_gallery -AppArgs @('--smoke')
```

`--smoke` describes every section plus the modal once, prints
`gallery_smoke sections 7 modal true ok true`, and exits with status zero.

```powershell
odin test examples\08_control_gallery -collection:alicorn=. -collection:alikit=.deps\alicorn-kit <AccessKit arguments>
```

The tests cover narrow stacking, nested scrolling, the dialog's Escape and
focus restoration, record deletion, the typed-style candidate, theme path
resolution, the compact and sidebar shells, knob keyboard/capture/cancel,
playhead scrubbing, XY pad capture and cancellation, identity and focus kept
across treatment switches, live Display-family changes with stable static-text
semantics, and zero work once the Workbench settles. Two tests check that one
shared value reads the same everywhere: after keyboard or drag
input on any treatment card, every card's knob indicator, caption, and published
`Slider` value agree once the frame settles, with no idle work afterwards; and
dragging a knob through narrower and wider values never wraps a caption.

Review flags:

- `--section=N`, `N` from `0` (Workbench) to `6` (Components).
- `--theme=ember|paper|hardware|default|custom` (`light` is an alias for `paper`).
- `--text-scale=1.5` overrides the host text scale (0.5–3).
- `--reduce-motion` starts with the Reduce Motion override on.
- `--dialog` opens the confirmation dialog on the first frame.

## Recording

[`media/record_showcase.ps1`](media/record_showcase.ps1) records the showcase
from the real native window with ffmpeg's Desktop Duplication source. Its
centre section is one drag on the Paper card's Gain knob, followed in the same
frames by the Ember and Hardware cards. The recorded configuration is in
[`media/showcase-manifest.md`](media/showcase-manifest.md).

### Earlier rendered validation

The [#181 validation record](../../docs/validation/issue-181-control-gallery-2026-12-01.md)
and its [screenshot manifest](../../docs/validation/screenshots/issue-181/manifest.json)
preserve the first-frame Windows/D3D12 readbacks from the earlier six-section
Gallery. Use the revisions and capture settings in that manifest to reproduce
those historical images; they are not captures of this redesigned seven-section
showcase. For current visuals and commands, use the recording manifest above.

## Limitations

These are current API limits the gallery works within, not workarounds hidden
in a framework:

- **Curved shapes use flat paint (#273).** Circles, arcs, and Beziers cannot
  take relief or gradients, so knob depth comes from layered flat circles.
- **Activation click (#275).** On Windows, the click that activates an inactive
  gallery window is not delivered to the control under the pointer.
- **Static preset grid semantics.** The preset grid is a layout `Grid` with
  sortable header Buttons. It does not implement the roving data-grid pattern.
- The gallery does not invent missing widgets: there is no password field,
  multi-line selector, submenu, or arbitrary-path hit region. Native dialogs,
  OS file drop, clipboard, and secondary windows are separate host services.

## Responsive layout

The default content area is 1180×756 logical units. Below 720 units the
sidebar becomes a top bar with Section and Appearance pickers. Page columns
stack when the content area is narrower than 760 units, and the treatment
preview cards stack below 860. Every page scrolls vertically, with nested
fit-content content measured to its scroll extent.

## Theme reload

`theme.json` is compiled by a worker thread and adopted on the application
thread. It starts from `alicorn.base` and overrides the accent token. Token
names, bindings, lengths, recipes, and materials must stay fixed; the last good
palette stays active on parse or structure errors. See
[Typed themes](../../docs/themes.md#experimental-live-color-editing). The
gallery finds this file from the current directory or by walking up from the
executable's build directory; a standalone copy without the source tree does
not include it.
