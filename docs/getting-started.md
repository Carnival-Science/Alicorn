# Getting Started

This is the application path: install Odin, obtain the small consumer source
archive, write an ordinary Odin package, and build it against Alicorn. You do
not need the full Alicorn development checkout.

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

## 2. Obtain the consumer source

Open the [Alicorn Releases](https://github.com/Carnival-Science/Alicorn/releases)
page and download the `alicorn-consumer-source-<revision>.tar.gz` asset and its
`.sha256` sidecar. Verify the checksum before extracting. On macOS:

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
consumer archive. Run these commands from your application directory after
extracting the archive into `vendor` (which creates `vendor/alicorn`):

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

## 4. Explore complete examples

- [Hello](../examples/01_hello/main.odin) — `ui.run`, a keyless single button,
  and app-owned state. See the [stable identity guide](guide.md#give-repeated-data-stable-identity)
  for when repeated or reorderable data needs explicit keys.
- [Form](../examples/02_form/main.odin) — text entry, checkbox, slider, and
  layout.
- [Segmented control](../examples/12_custom_segmented_control/README.md) — a
  complete component with replaceable visual parts.
- [Composable Select](../examples/18_composable_select_parts/README.md) —
  custom presentation around reusable selection behavior.

See [Application recipes](consumer-recipes.md), the
[layout guide](layout.md), and [public API reference](reference.md) as you
continue.

## Contributor setup

Contributing to Alicorn itself requires the full Git checkout, maintainer
dependencies, and repository checks. Start with the
[Contributor guide](development.md); application developers can stay on the
consumer archive path above.
