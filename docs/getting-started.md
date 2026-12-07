# Getting Started

This is the application path: install Odin, obtain the small consumer source
archive, write an ordinary Odin package, and build it against Alicorn. You do
not need the full Alicorn development checkout.

## 1. Install the prerequisites

Install the complete Odin distribution from the
[official Odin installation guide](https://odin-lang.org/docs/install/). Keep
`odin` with its `base`, `core`, and `vendor` directories. Alicorn currently
targets Odin `dev-2026-12`.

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
tar -xzf alicorn-consumer-source-<revision>.tar.gz
```

The archive contains the `alicorn/` source directory and a manifest with the
revision and SHA-256 of every retained file. On Windows, compare the digest
using `Get-FileHash -Algorithm SHA256`, then extract with `tar`.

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
        // A stable key keeps the button's identity when its label changes.
        if ui.button(ctx, fmt.tprintf("Count: %d", app.count), key=ui.key_string("hello.increment")) {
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
consumer archive. From your application directory, point at the vendored
Alicorn scripts:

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

- [Hello](../examples/01_hello/main.odin) — `ui.run`, a button, stable identity,
  and app-owned state.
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
