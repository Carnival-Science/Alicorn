# Getting Started

Build a window with a button that counts clicks. Then run the same interface
without a window and check that three clicks produce **Count: 3**.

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

Install Git and the tools for your platform. The shell scripts use curl and unzip.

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

Start in an empty application directory. Download the consumer source archive
and its SHA-256 file from [Releases](https://github.com/Carnival-Science/Alicorn/releases).
If the release has no archive, use the artifact from a successful
[consumer distribution run](https://github.com/Carnival-Science/Alicorn/actions/workflows/consumer-distribution.yml?query=branch%3Amaster)
and unzip the artifact first. Use the guide and examples from the same revision.

Replace `<revision>` with the revision in the filename. On macOS:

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

## 3. Run the counter

Copy [the app](../examples/01_hello/main.odin) and
[its test](../examples/01_hello/main_test.odin) into your application directory.
Click **Count: 0** three times, then close the window to run the test.

macOS or Linux:

```sh
cp vendor/alicorn/examples/01_hello/*.odin .
./vendor/alicorn/tools/run.sh .
./vendor/alicorn/tools/test.sh .
```

Windows PowerShell:

```powershell
Copy-Item ./vendor/alicorn/examples/01_hello/*.odin .
./vendor/alicorn/tools/run.ps1 .
./vendor/alicorn/tools/test.ps1 .
```

Open `main.odin`. The count lives in `App`. When the button returns true,
`render` increments the count. The button stays at the same call site even
as its label changes. [Repeated items need stable keys](guide.md#give-repeated-data-stable-identity).

Try changing `app.count += 1` to `app.count += 2` and rerun the test.
It should fail on the first click. Change it back and check that it passes.

For release builds, compiler options and packaging, see the
[consumer guide](consumer.md#build-an-external-application).

## 4. Explore complete examples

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
