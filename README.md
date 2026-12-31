# Alicorn

**Direct to write. Retained to run.**

Describe interfaces with ordinary [Odin](https://odin-lang.org/) code. Change your application state in
response to input. Alicorn updates the interface, reuses unchanged work, and
helps you find mistakes when the screen no longer matches your data.

This guide follows development on `master`. Using [v0.2.7](https://github.com/Carnival-Science/Alicorn/releases/tag/v0.2.7)?
Follow the [v0.2.7 guide](https://github.com/Carnival-Science/Alicorn/blob/v0.2.7/docs/getting-started.md).
State and Reuse and the stale description check came after that release.

## Getting started

[Run the counter](docs/getting-started.md) and click **Count: 0**.
Here is the entire native application.

```odin
package main

import "core:fmt"
import ui "alicorn:ui"

App :: struct {
	count: int,
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=12) {
		ui.text(ctx, "Hello, Alicorn", size=24)
		if ui.button(ctx, fmt.tprintf("Count: %d", app.count)) {
			app.count += 1
		}
	}
}

main :: proc() {
	app := App{}
	ui.run(&app, render, title="Alicorn starter", width=720, height=480)
}
```

`App` owns the count. Alicorn remembers the button as its label changes.
[See the click test](examples/01_hello/main_test.odin) or
[learn how to structure a larger application](docs/idiomatic-alicorn.md).

<p align="center">
  <a href="examples/08_control_gallery/media/control-gallery-showcase.mp4"><img src="examples/08_control_gallery/media/control-gallery-preview.gif" alt="The Alicorn Control Gallery recorded from its native window: a signal workbench with a scrubbable waveform, rotary knobs, and level meters; a settings page; a confirmation dialog; three live treatment cards that follow one shared knob value; the whole application switching between its Ember, Paper, and Hardware treatments; and the same build in a narrow window." width="100%" /></a>
</p>

[Watch the 30-second showcase](examples/08_control_gallery/media/control-gallery-showcase.mp4) ·
[Explore the Control Gallery](examples/08_control_gallery/README.md) ·
[Documentation](https://alicorn.carnival.science/) · [Changelog](CHANGELOG.md)

## How it works

Every snippet and number in this section comes from one small program,
[State and Reuse](examples/22_state_and_reuse/README.md), and
[its tests](examples/22_state_and_reuse/main_test.odin).

**Change your state. The screen follows.** This row mutes a track. The summary
above it is described first and still shows the new count, with no update call
anywhere in the program.

```odin
if ui.button(ctx, label, width=100, height=26) {
	muted^ = !muted^
}
```

**Unchanged work is reused.** In the [reproducible TestUI run](examples/22_state_and_reuse/README.md#unchanged-work-is-reused),
opening the window took 50 text shaping requests and 153 layout visits.
Muting one of 24 tracks took two shaping requests and zero layout visits.
Once settled, the next idle turn skipped description, layout and paint.

**Mistakes name their line.** You can cache an expensive subtree yourself with a
region and a revision. Forget to advance the revision and the screen keeps old
data. The example does this on purpose with `--broken-cache`, and the stale
description check reports it after the click:

```text
Alicorn: stale application description (1)
  after: pointer input

  alicorn.ui.root/column/summary/muted-count
    described at .../examples/22_state_and_reuse/main.odin:40
    retained Text: "0 of 24 tracks muted"
    fresh Text:    "1 of 24 tracks muted"
    region "summary" was reused at revision 0 although its content changed
```

It is on in every `testui` handle; use
`-define:ALICORN_CHECK_STALE=true` in a running native application. See
[when the interface updates](docs/guide.md#when-the-interface-updates) for the
few places that ask for an update themselves.

Working on Alicorn itself? See the [development guide](docs/development.md).

## What it provides

| Capability | What you get |
|---|---|
| **Ordinary Odin authoring** | Procedural UI over application-owned state, with no parallel widget model. |
| **Retained execution** | Stable identity, and incremental layout, text, paint, and interaction between updates. Settled interfaces skip description, layout, and paint work when nothing requires an update. |
| **Stale output diagnosis** | A development check that finds text and state on screen that no longer match your data, and names the source line. |
| **Composable layout** | Rows, Columns, grids, splits, intrinsic (fit-content) sizing, and virtualized collections. |
| **Custom controls** | Scoped pointer capture, keyboard behavior, semantic actions, and named visual parts. |
| **Styling** | Typed themes with live replacement, materials with analytic relief, static two-stop gradients, and retained button state transitions. |
| **Native integration** | SDL3 hosting, multiple windows, menus and accelerators, file dialogs, clipboard, and an experimental AccessKit accessibility bridge on Windows/macOS with an experimental Linux AT-SPI adapter. |

**AliKit** is Alicorn's collection of reusable, source-level Odin components.
Its packages live in [`kit/`](kit/) and use the same `alicorn` collection as
the UI and runtime. Import only the components you use, for example
`alicorn:kit/tree_view`; your application keeps its data, domain rules, and
command policy. Browse the [component catalog](kit/docs/components.md) and
[component registry](kit/components.json).

Also available, each documented separately:

- A **WebGPU renderer** that is the default for native SDL3 hosts on the
  experimental default branch and for Chromium-family browsers. SDL_GPU remains
  available as an explicit development override for comparison and rollback;
  v0.3.0 is planned to use only WebGPU. See
  [WebGPU status and testing](docs/webgpu-migration.md#try-webgpu).
- Optional **color emoji** through `alicorn:emoji`; applications that don't
  import it don't include the font
  ([guide](docs/unicode-font-fallback.md#optional-deterministic-color-emoji)).
- The **hosted API** (`Hosted_Runtime`; `alicorn:ui/webgpu.run` is now a
  compatibility alias for the default `ui.run`) for applications that own their
  window and event loop.
- A Windows **embeddable editor** proof of concept (`alicorn:host/plugin`) for
  plugin-style hosts ([guide](docs/plugin-host.md)).
- Experimental **renderer effects**: multi-stop and radial gradients and
  shader-backed shadows exist as private capabilities, pending a public API
  ([#248 record](docs/research/issue-248-effects.md)).

## Control Gallery

The [Control Gallery](examples/08_control_gallery/README.md) is one ordinary
Alicorn application: a Signal Workbench with a scrubbable waveform, rotary knobs,
and meters, plus pages for settings, collections, drawing, overlays, and motion.
Its Ember, Paper, and Hardware treatments restyle the whole application over one
shared application state. They change typography, density, corners, control
anatomy, materials, and state transitions, not only colors. Its README walks
through the recording, maps each capability to its source and API status, and
lists its limits.

Run it yourself:

```powershell
.\tools\run.ps1 examples\08_control_gallery
```

```sh
./tools/run.sh examples/08_control_gallery
```

## Applications

[Scratchpad](https://github.com/samanshaiza004/scratchpad) is a native,
file-first editor for notes, prose, tasks, and code, built on Alicorn. Its
workload shapes inform Alicorn's performance work; see the
[performance evidence](docs/performance.md).

## Documentation

[Try Hello](docs/getting-started.md), follow the [learning path](examples/README.md#learning-path),
or use the [consumer source archive](docs/consumer.md) in your own application. Contributors should
use the [Development guide](docs/development.md) and
[documentation index](docs/README.md). The published site is
<https://alicorn.carnival.science/>.

- **Guides:** [application guide](docs/guide.md), [recipes](docs/recipes.md),
  [API reference](docs/reference.md), [typed themes](docs/themes.md),
  [examples](examples/README.md), [AliKit component catalog](kit/docs/components.md).
- **Design:** [Choosing Alicorn](docs/choosing-alicorn.md),
  [architecture](docs/architecture.md),
  [performance evidence](docs/performance.md).
- **Hosting:** [hosted UI loop](docs/hosted-runtime.md),
  [embeddable editor](docs/plugin-host.md),
  [packaging](docs/packaging.md),
  [WebGPU status and testing](docs/webgpu-migration.md).
- **Project:** [contributor guide](docs/development.md), which also covers the
  opt-in native [visual inspector](docs/development.md#native-diagnostics), and
  the [changelog](CHANGELOG.md).

## Platform and project status

Alicorn is experimental. The API is still evolving, and it is not
production-ready.

- **Windows:** the native SDL3 host is validated on D3D12 and Vulkan, including
  UI Automation, hosted chrome, and the opt-in WebGPU path.
- **macOS:** the native SDL3/Metal host is validated. WebGPU has hosted CI and one
  physical session on an Apple M1 covering occlusion, live resize and input; its
  integrated title bar is only compile-checked. Development
  packages are ad-hoc signed; distribution signing and notarization remain
  application responsibilities.
- **Linux (Wayland):** conditional native evidence from one NixOS/Mango machine,
  not broad support. An experimental AccessKit AT-SPI adapter has automated
  client contract coverage; physical Orca speech and traversal remain
  unverified. WebGPU has lavapipe CI smoke only. See the
  [NixOS/Mango validation report](docs/validation/linux-nixos-mangowc-2026-10-23.md)
  and the [Linux accessibility research](docs/research/issue-167-linux-accesskit.md).
- **Browser:** the same `alicorn:ui` sources run on `js_wasm32` with WebGPU in
  Chromium-family browsers over HTTPS or localhost, with keyboard input and the
  user's appearance settings. Firefox/Safari, native menus, dialogs, close policy,
  and synchronous clipboard are not covered.
- **Accessibility:** an experimental AccessKit bridge serves Windows UI
  Automation and macOS accessibility, and an experimental AT-SPI adapter serves
  Linux through AccessKit's Unix adapter. The maintainer physically checked
  Narrator/NVDA and VoiceOver interaction, editable controls, modal boundaries,
  and bounded virtualized content. Linux has automated AT-SPI contract evidence
  but no physical Orca session yet; AccessKit's Unix adapter also has
  documented text-edit, paging, and announcement limits. This is not
  comprehensive accessibility conformance. See the
  [final acceptance matrix](docs/validation/issue-103-final.md),
  the [Linux #167 research](docs/research/issue-167-linux-accesskit.md), and the
  guide's [accessibility status](docs/guide.md#accessibility-status).
  The reusable binding is [odin-accesskit](https://github.com/samanshaiza004/odin-accesskit),
  pinned in [`dependencies/odin-accesskit.json`](dependencies/odin-accesskit.json).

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
uses [SDL3](https://www.libsdl.org/) with WebGPU by default (SDL_GPU as an
explicit development override) or the shared WebGPU host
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
