# Alicorn

**An experimental native GUI runtime for [Odin](https://odin-lang.org/).**
Describe your interface with ordinary Odin code. Alicorn retains identity,
interaction, layout, text, and rendering products between updates, so a frame
that changes nothing does no work.

<p align="center">
  <a href="examples/08_control_gallery/media/control-gallery-showcase.mp4"><img src="examples/08_control_gallery/media/control-gallery-preview.gif" alt="The Alicorn Control Gallery recorded from its native window: a signal workbench with a scrubbable waveform, rotary knobs, and level meters; a settings page; a confirmation dialog; three live treatment cards that follow one shared knob value; the whole application switching between its Ember, Paper, and Hardware treatments; and the same build in a narrow window." width="100%" /></a>
</p>

<p align="center">
  <b><a href="examples/08_control_gallery/media/control-gallery-showcase.mp4">▶ Watch the full recording (MP4, 30 s, 60 fps)</a></b><br />
  <sub>Recorded from the real native SDL_GPU/Direct3D 12 window, with ordinary mouse and keyboard input. Nothing is mocked or composited;
  the <a href="examples/08_control_gallery/media/showcase-manifest.md">capture manifest</a> records the revision and commands to reproduce it.</sub>
</p>

## What you're watching

The recording is the [Control Gallery](examples/08_control_gallery/README.md),
one ordinary Alicorn application. Everything in it is built from the same
public APIs available to your application: no private runtime hooks, and no
hand-computed layout.

| In the video | What Alicorn is doing | Source |
|---|---|---|
| **Signal Workbench.** The knobs are dragged and the playhead is scrubbed across the waveform. | Rotary knobs are custom controls. Each one uses a circular hit target and takes **scoped pointer capture**, so a drag keeps working after the pointer leaves the knob and Cancel restores the starting value. The waveform is **retained GPU geometry** republished only when its inputs change, and the playhead and meters move by **retained motion** without an application tick. | [`rotary.odin`](examples/08_control_gallery/rotary.odin), [`workbench.odin`](examples/08_control_gallery/workbench.odin) |
| **Controls and Overlays.** A setting is chosen and a confirmation dialog opens, then closes with Escape. | The dialog is **content-sized** on both axes. Escape dismisses it through the dialog's interaction scope, and focus returns to the button that opened it. | [`controls.odin`](examples/08_control_gallery/controls.odin), [`overlays.odin`](examples/08_control_gallery/overlays.odin) |
| **One value, three treatments.** A single drag on the Paper card's knob, and the Ember and Hardware cards follow in the same frames. | Each card is one shared application state rendered under a different **registered theme**, using its own typography, density, corners, control anatomy, materials, and state transitions. A corrective description keeps every view of the value in agreement, then the cards settle to zero work. | [`motion_themes.odin`](examples/08_control_gallery/motion_themes.odin), [`treatments.odin`](examples/08_control_gallery/treatments.odin) |
| **Use.** The whole application switches to Paper, then to Hardware. | **Typed themes** replace the treatment live. Retained nodes keep their identity and focus, and buttons animate their state with eased, immediate, or spring transitions. | [`shell.odin`](examples/08_control_gallery/shell.odin), [`treatments.odin`](examples/08_control_gallery/treatments.odin) |
| **Narrow window.** The same build at 520 units wide. | The sidebar becomes a top bar and the panels stack. Knob columns are as wide as their captions, and side-by-side panels share the tallest one's height through **fit-content layout**. Nothing in the gallery computes these sizes by hand. | [`shell.odin`](examples/08_control_gallery/shell.odin), [`parts.odin`](examples/08_control_gallery/parts.odin) |

The knobs are also fully accessible. They publish `Slider` semantics and accept
arrow keys, and a screen reader can increment, decrement, or set their value
through the same interaction scope.

Run it yourself:

```powershell
.\tools\bootstrap_alikit.ps1
.\tools\run_example.ps1 -Example 08_control_gallery
```

```sh
sh tools/bootstrap_alikit.sh
./tools/run_example.sh 08_control_gallery
```

## The beginner path

The smallest Alicorn application is deliberately direct:

```odin
import ui "alicorn:ui"

App :: struct { saved: bool }

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=12) {
		ui.text(ctx, "Hello, Alicorn")
		if ui.button(ctx, "Save") { app.saved = true }
	}
}

main :: proc() {
	app := App{}
	ui.run(&app, render, title="Alicorn", width=720, height=480)
}
```

Application state stays in your code. `ui` lowers into the same retained
Runtime as the lower-level API; it adds no application state store and no
second widget tree. The API is still evolving, and Alicorn is not
production-ready.

<p align="center">
  <img src="assets/screenshots/scratchpad-on-alicorn.png" alt="Scratchpad running on Alicorn, with the workspace file tree and JSON editor visible" width="800" />
</p>

<p align="center"><sub>A real application: Scratchpad editing <code>caliber.config.json</code> with its workspace file tree open.</sub></p>

## What it provides

- **Direct to write, retained to run.** Procedural `alicorn:ui` authoring over a
  dirty-driven retained Runtime. Identity, layout, shaping, paint, interaction,
  and semantics survive descriptions instead of being rebuilt.
- **Layout that composes.**
  - Rows, Columns, grids, splits, and virtualized collections.
  - Fit-content sizing on both axes: content-sized width, natural height, and
    side-by-side panels that stretch to the tallest.
  - Surface-local positioned content.
- **Custom controls on public primitives.**
  - Interaction scopes for keys and pointers.
  - Scoped pointer capture.
  - Assistive-technology value actions.
  - Named visual parts.
  - Retained GPU geometry surfaces with antialiased strokes.
- **Styling.**
  - Typed themes and live replacement.
  - Animated button state transitions.
  - Materials with analytic relief.
  - Linear and radial gradients.
  - Bounded shadows.
  - Computed-style inspection.
- **Two renderer paths.** SDL_GPU is the default, complete production renderer
  and the visual reference. An opt-in WebGPU renderer serves native SDL3 hosts
  and Chromium-family browsers through the same retained paint stream; it is
  experimental and does not replace SDL_GPU yet.
- **Native host services.**
  - Menus and accelerators, with runtime shortcut rebinding.
  - Integrated titlebar chrome.
  - File dialogs and deferred close.
  - A per-surface scheduler and synchronous clipboard.
  - Native file drag-out and drop-in.
  - Secondary windows.
  - Renderer-neutral diagnostics (F10 HUD, F11 bounds, F12 capture).
- **Accessibility.**
  - Semantic roles, including radio, progress, table, grid, and menu.
  - An AccessKit bridge for Windows UI Automation and macOS accessibility.
  - Reusable `testui` pattern checks for composed controls.
- **Optional color emoji.** Import `alicorn:emoji` to add the pinned Twemoji
  17.0.3 COLRv0 fallback to a Runtime's UI and monospace text roles.
  Applications that don't import the package don't include the font; see the
  [font fallback guide](docs/unicode-font-fallback.md#optional-deterministic-color-emoji).
- **Shared hosted API.** `alicorn:runtime`'s `Hosted_Runtime` and
  `alicorn:ui/webgpu` expose the same application callbacks as the reference
  host, for applications that own their window and event loop.
- **Embeddable editor surfaces (Windows PoC).** `alicorn:host/plugin` hosts
  independent Alicorn scopes in external `WS_CHILD` HWNDs for plugin-style
  hosts.
  - **Included:** scoped input, a shared device, optional per-editor
    accessibility, and device-loss recovery.
  - **Other platforms:** macOS/Linux and Wayland report typed unsupported
    results, with a floating-editor fallback.

## Learn more

**New to Alicorn?** Follow [Getting Started](docs/getting-started.md) to install
the prerequisites, build the project, and run an editable native example. Then
run the [Control Gallery](examples/08_control_gallery/README.md), the single
native tour, whose patterns are collected as copyable
[component recipes](docs/recipes.md).

- **Release notes:** the [changelog](CHANGELOG.md) consolidates the v0.1.0,
  v0.2.0, v0.2.1, v0.2.2, and v0.2.3 release notes, plus the in-progress v0.2.4
  notes with a complete commit ledger.
- **Documentation:** the [documentation index](docs/README.md) maps every guide,
  and the published site is <https://carnival-science.github.io/alicorn-website/>.
- **Guides and reference:**
  - [progressive application guide](docs/guide.md)
  - [API reference](docs/reference.md)
  - [Choosing Alicorn](docs/choosing-alicorn.md)
  - [examples](examples/README.md)
  - [typed themes](docs/themes.md)
  - [performance evidence](docs/performance.md)
  - [architecture](docs/architecture.md)
- **Hosting and contributing:**
  - [hosted UI loop contract](docs/hosted-runtime.md)
  - [embeddable editor adapter](docs/plugin-host.md)
  - [native application packaging](docs/packaging.md)
  - [WebGPU migration plan](docs/webgpu-migration.md)
  - [contributor guide](docs/development.md)
- **Live debugging:** the native host includes an opt-in
  [visual inspector](docs/development.md#native-diagnostics). It shows the
  retained tree, focus, work counters, and recent causes, rendered using Alicorn
  itself.

**Accessibility status:** Alicorn has an experimental AccessKit bridge for
Windows UI Automation and macOS accessibility.
- **Physically checked by the maintainer:**
  - Narrator/NVDA and VoiceOver interaction;
  - editable controls;
  - modal boundaries;
  - bounded virtualized content.
- **Not covered:** Linux has no platform adapter, and this is not
  comprehensive accessibility conformance. See the
  [final acceptance matrix](docs/validation/issue-103-final.md) and the guide's
  [accessibility status](docs/guide.md#accessibility-status).
- **Binding:** the reusable Odin binding lives in
  [odin-accesskit](https://github.com/samanshaiza004/odin-accesskit). Alicorn
  pins it in [`dependencies/odin-accesskit.json`](dependencies/odin-accesskit.json),
  separately from Alicorn's semantic projection and SDL window integration.

## Platforms

- **Windows** — the native SDL3 host is validated on D3D12 and Vulkan,
  including UI Automation, hosted chrome, and the opt-in WebGPU path.
- **macOS** — the native SDL3/Metal host is validated. WebGPU has CI smoke and
  compile-checked chrome, but physical macOS runs are pending. Development
  packages are ad-hoc signed; distribution signing and notarization remain
  application responsibilities.
- **Linux (Wayland)** — conditional native evidence from one NixOS/Mango
  machine, not broad support; there is no AccessKit adapter. WebGPU has
  lavapipe CI smoke only. The current evidence is in the
  [NixOS/Mango validation report](docs/validation/linux-nixos-mangowc-2026-10-23.md).
- **Browser** — the same `alicorn:ui` sources run on `js_wasm32` with WebGPU in
  Chromium-family browsers over HTTPS or localhost. Firefox/Safari, native
  menus, dialogs, close policy, and synchronous clipboard are not covered.

## Acknowledgements

Alicorn is its own experiment, but its design has been informed by ideas and
work from other GUI projects:

- [Shirei](https://github.com/hasenj/go-shirei) for direct application-facing
  UI authoring and practical GUI applications.
- [GPUI](https://github.com/zed-industries/zed/tree/main/crates/gpui) and
  [Fenestra](https://github.com/richer-richard/fenestra) for thoughtful
  explorations of desktop UI architecture and developer tooling.
- [Dear ImGui](https://github.com/ocornut/imgui) and
  [egui](https://github.com/emilk/egui) for the lesson that UI interaction can
  live beside application logic without a parallel application-owned widget
  state graph.
- [Xilem and Masonry](https://github.com/linebender/xilem) for work on
  incremental UI systems and retaining or pruning derived work.
- [Skald](https://github.com/BuLEEto/Skald) for advancing GUI development in
  Odin and as the project where the work that became Runa began.

The runtime is built with [Odin](https://odin-lang.org/), and its native host
uses [SDL3](https://www.libsdl.org/) with SDL_GPU by default or an opt-in WebGPU
renderer. A browser target (`js_wasm32`) runs the same UI and retained Runtime
on WebGPU in Chromium-family browsers. Text shaping and rasterization are
provided by [Runa](https://github.com/BuLEEto/Runa), vendored in
[`third_party/Runa`](third_party/Runa). These acknowledgements distinguish
design influences from technical foundations; they are not a complete
dependency or licensing inventory. See the relevant component directories and
notices for third-party terms.

## License

Project Alicorn is released under the [zlib License](LICENSE). Bundled fonts
and other third-party components keep their own notices; see
[`assets/fonts/README.md`](assets/fonts/README.md) and the relevant directories.
