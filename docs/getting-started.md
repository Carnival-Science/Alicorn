# Getting Started

This is the application path: install Odin, put Alicorn in `vendor/`, write an
ordinary Odin package, and build it.

## 1. Install the prerequisites

Install the complete Odin distribution from the
[official Odin installation guide](https://odin-lang.org/docs/install/). Keep
`odin` with its `base`, `core`, and `vendor` directories. Alicorn currently
targets Odin `dev-2026-12`. Check the selected compiler with `odin version`
and its SDK root with `odin root`; the root must contain `base/`, `core/`, and
`vendor/`. If multiple Odin copies are installed, set `ALICORN_ODIN` to the
intended executable and `ODIN_ROOT` to that installation's root before using
the helper scripts. They report an actionable install/PATH message if no Odin
executable is found.

Install host tools:

- **Windows:** MSVC and a Windows SDK, plus the Odin SDL3 vendor runtime.
- **macOS:** Xcode Command Line Tools and SDL3 3.4.20, for example
  `brew install sdl3`.
- **Linux:** SDL3 development files, Fontconfig, Vulkan and Wayland development
  files for your session, `pkg-config`, and a C compiler. Native Linux
  acceptance is narrower than Windows and macOS.

The default native renderer is SDL_GPU. WebGPU, emoji, and AliKit are optional.
The first native build downloads the pinned AccessKit artifact and binding;
subsequent builds use the verified local cache and can run offline.

## 2. Obtain the source

Every path below ends with Alicorn at `vendor/alicorn` in your application
directory. Run the commands from that directory.

**Clone.** This works today on every platform and gives you an exact revision to
pin:

```sh
git clone https://github.com/Carnival-Science/Alicorn.git vendor/alicorn
git -C vendor/alicorn rev-parse HEAD
```

**Reduced archive.** It contains the public packages, examples, docs and build
scripts without the maintainer tree. No release carries it yet: v0.2.4 predates
it. Until the next release, sign in to GitHub and download the artifact from the
latest successful
[Consumer source distribution run](https://github.com/Carnival-Science/Alicorn/actions/workflows/consumer-distribution.yml?query=branch%3Amaster).
GitHub wraps it in a ZIP and keeps it for 30 days; unzip it to get the two files
below. Later releases will list both on the
[Releases](https://github.com/Carnival-Science/Alicorn/releases) page.

Verify the checksum before extracting. On macOS:

```sh
shasum -a 256 -c alicorn-consumer-source-<revision>.tar.gz.sha256
mkdir -p vendor
tar -xzf alicorn-consumer-source-<revision>.tar.gz -C vendor
```

The archive has one top-level `alicorn/` directory containing `README.md`,
`tools/`, `ui/`, and the other consumer files. Extract it into `vendor/` so the
scripts and `-collection:alicorn=vendor/alicorn` resolve to the expected path.
On Linux, use
`sha256sum -c alicorn-consumer-source-<revision>.tar.gz.sha256` instead. On
Windows, compare the sidecar's digest with the value returned by
`(Get-FileHash .\alicorn-consumer-source-<revision>.tar.gz -Algorithm SHA256).Hash`
before extracting:

```powershell
New-Item -ItemType Directory -Force .\vendor | Out-Null
tar -xzf .\alicorn-consumer-source-<revision>.tar.gz -C .\vendor
```

## 3. Create and build an application

Make a separate application directory with `main.odin`. Application state is
ordinary Odin data; the render procedure describes the interface and handles
control results:

```odin
package main

import "core:fmt"
import ui "alicorn:ui"

App :: struct { count: int }

render :: proc(app: ^App, ctx: ^ui.UI) {
    if ui.column(ctx, padding=24, gap=12) {
        ui.text(ctx, "Hello, Alicorn", size=24)
        // One control at a stable call site needs no explicit key.
        if ui.button(ctx, fmt.tprintf("Count: %d", app.count)) {
            app.count += 1
        }
    }
}

main :: proc() {
    app := App{}
    ui.run(&app, render, title="Hello", width=720, height=480)
}
```

The public scripts work the same way from the full repository and the reduced
consumer archive. Run these commands from your application directory:

```sh
./vendor/alicorn/tools/run.sh main.odin
./vendor/alicorn/tools/build.sh main.odin --release
./vendor/alicorn/tools/test.sh .
./vendor/alicorn/tools/check.sh .
```

```powershell
./vendor/alicorn/tools/run.ps1 ./main.odin
./vendor/alicorn/tools/build.ps1 ./main.odin -Release
./vendor/alicorn/tools/test.ps1 .
./vendor/alicorn/tools/check.ps1 .
```

The scripts resolve Alicorn from their own location, not the current working
directory. A source file selects its containing package; add `--file` (or
`-File`) to ask Odin to compile just that source file. `--odin PATH` selects a
compiler, `--output FILE` selects the executable path, and ordinary Odin
compiler arguments pass through unchanged. `run.sh` forwards application
arguments after `--`; PowerShell uses `-AppArgs @('--debug')`. Windows also
stages `SDL3.dll` beside the executable. For dependency, TestUI, optional
package, and native packaging details, continue to
[Using Alicorn in an application](consumer.md).

## 4. Test what the user can read

`alicorn:testui` runs the same render procedure without a window. Save this as
`main_test.odin` beside `main.odin` and run `./vendor/alicorn/tools/test.sh .`:

```odin
package main

import "core:testing"
import testui "alicorn:testui"

@(test)
test_count_is_readable_in_a_small_window :: proc(t: ^testing.T) {
    app := App{}
    h, status := testui.open(&app, render, width=430, height=540)
    defer testui.close(&h)
    if !testing.expect_value(t, status, testui.Status.Ok) { return }

    button := testui.find(&h, {role=.Button, match_role=true})
    defer testui.destroy_find_result(&button)
    testing.expect_value(t, testui.click(&h, &button.element), testui.Status.Ok)

    // Query again after input, then check the glyphs, not only the name.
    counted := testui.find(&h, {name="Count: 1", match_name=true})
    defer testui.destroy_find_result(&counted)
    visible := testui.expect_visible_text(&h, &counted.element, "Count: 1")
    testing.expect(t, visible.ok, testui.visible_text_diagnostic(visible))
}
```

A name or published string can exist while its text is clipped or scrolled out
of view. Use `expect_visible_text` for anything the user must be able to read,
at your smallest window and at enlarged text. Assert control positions with
`element.bounds`.

## 5. Grow the application

Take these in order. Each row links to a complete program that uses public
packages only.

| When you need | Do this | Complete example |
| --- | --- | --- |
| Fields, checkboxes, sliders | Keep values in `App` and pass pointers | [Form](../examples/02_form/main.odin) |
| A helper used more than once, or rows that reorder | Wrap each instance in [`ui.key_scope(ctx, item.id)`](guide.md#give-repeated-data-stable-identity); a single control needs no key | [Async List](../examples/03_async_list/main.odin) |
| A procedure that owns its container | Use [`ui.panel_begin` and `ui.panel_end`](guide.md#procedures-that-own-a-container), not a wrapped `ui.panel` | [Recording Review](../examples/20_responsive_overlays/README.md) |
| A small window or large text | Keep actions and status outside the scroll area and let the rest scroll | [Recording Review](../examples/20_responsive_overlays/README.md) |
| A menu or a confirmation | Describe it in `ui.run(render_overlays=...)`, after the ordinary root closes | [Recording Review](../examples/20_responsive_overlays/README.md) |
| A result from a worker or a browser Promise | Store it, call `ui.wake`, and adopt it in `on_wake` | [Portable Lifetime](../examples/21_portable_lifetime/README.md) |
| A browser build | Keep `App` in package storage, acquire in `on_start`, release in `on_stop` | [Portable Lifetime](../examples/21_portable_lifetime/README.md) |
| Light and dark, or enlarged text | [Choose a theme from `ui.system_color_scheme`](guide.md#follow-the-users-appearance-settings); the host applies text size | [Portable Lifetime](../examples/21_portable_lifetime/README.md) |
| Keys for a whole custom control | [Check the focused node and its ancestors](guide.md#handle-keys-for-a-whole-compound-control) with `focused_node` and `node_info` | [Segmented Control](../examples/12_custom_segmented_control/README.md) |
| Your own look on existing behavior | Compose parts around a built-in owner | [Composable Select](../examples/18_composable_select_parts/README.md) |

To build your own application for the browser, copy `build.sh` and
`web/index.html` from Portable Lifetime and point the script's `REPO_ROOT` at
`vendor/alicorn`. It needs `wasm-ld` and Node.js on `PATH`.

Region caching and revisions are an optimization for a measured cost. Leave them
until a profile asks for them.

Then continue with [Application recipes](consumer-recipes.md), the
[layout guide](layout.md), and the [public API reference](reference.md).

## Contributor setup

Contributing to Alicorn itself requires the full Git checkout, maintainer
dependencies, and repository checks. Start with the
[Contributor guide](development.md).
