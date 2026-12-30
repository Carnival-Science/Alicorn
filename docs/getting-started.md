# Getting Started

Build a window with a button that counts clicks. Then run the same interface
without a window and check that three clicks produce **Count: 3**.

Need Odin, SDL3, or the pinned wgpu-native library? See
[prerequisites](#install-the-prerequisites).
Already have a consumer archive? [Start an independent project](#start-an-independent-project)
using the guide in that archive. For [v0.2.7](https://github.com/Carnival-Science/Alicorn/blob/v0.2.7/docs/getting-started.md),
use the release instructions. The walkthrough below follows `master`.

## Run the counter

The first build needs network access for AccessKit. In a terminal, clone
Alicorn and enter the checkout. Skip these two commands if you are already there.

```sh
git clone https://github.com/Carnival-Science/Alicorn.git
cd Alicorn
```

Run the first command for your platform. Click three times, check **Count: 3**,
then close the window and run the second command.

**macOS or Linux**

```sh
./tools/run.sh examples/01_hello
./tools/test.sh examples/01_hello
```

**Windows PowerShell**

```powershell
./tools/run.ps1 examples/01_hello
./tools/test.ps1 examples/01_hello
```

## Understand the program

Open [main.odin](../examples/01_hello/main.odin).

- `App` owns the count.
- `render` describes the column. When the button returns true, the handler
  increments the count. The call site identifies this button even as its label changes.
- `ui.run` manages the window, input and rendering. It describes the interface
  again after activation. See [when the interface updates](guide.md#when-the-interface-updates).

[The click test](../examples/01_hello/main_test.odin) checks the count and
button identity. [The small-window test](../examples/01_hello/visible_text_test.odin)
checks that **Count: 1** is readable at 430 × 540. An accessible name can
still be correct when the text is clipped. Use `testui.expect_visible_text`
at your smallest window and with enlarged text.

## Change something

In the same column, immediately after the count button, add a second button.

```odin
if ui.button(ctx, "Reset") {
    app.count = 0
}
```

Run Hello again. Increment twice, choose **Reset** and check that the earlier
button reads **Count: 0**. Try Tab and Space as well.

Try changing `app.count += 1` to `app.count += 2` and rerun the test.
It should fail on the first click. Change it back and check that it passes.

Read [Idiomatic Alicorn](idiomatic-alicorn.md) for the next few decisions.

## Start an independent project

Leave the checkout and create a new project directory. The copy step below starts from the original Hello files. To keep Reset,
copy your edited files instead.

Start in an empty application directory. Both options put Alicorn in
`vendor/alicorn`. Run the commands from the application directory.

**Clone** to use current development sources. Record the revision for future builds.

```sh
git clone https://github.com/Carnival-Science/Alicorn.git vendor/alicorn
git -C vendor/alicorn rev-parse HEAD
```

**Reduced archive.** It contains the public packages, examples, docs and build
scripts without the maintainer tree. From v0.2.5, each
[release](https://github.com/Carnival-Science/Alicorn/releases) lists the two
files below. For an unreleased revision, sign in to GitHub and download the
artifact from the latest successful
[Consumer source distribution run](https://github.com/Carnival-Science/Alicorn/actions/workflows/consumer-distribution.yml?query=branch%3Amaster).
GitHub wraps it in a ZIP and keeps it for 30 days; unzip it to get the two files
below.

Use the guide inside your archive for the matching revision. The v0.2.5
archive predates bundled Hello tests. For that release, save both Odin
blocks from [its guide](https://github.com/Carnival-Science/Alicorn/blob/v0.2.5/docs/getting-started.md)
before running the test command. Skip the copy step below for that release.

Replace every `<revision>` (including the angle brackets) with the revision in the filename. Verify the checksum
before extracting. On macOS:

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

Copy [the app](../examples/01_hello/main.odin) and its tests into your application directory.
Click the button three times. When it reads **Count: 3**, close the window
to run the tests.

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

For release builds, compiler options and packaging, see the
[consumer guide](consumer.md#build-an-external-application).

## Grow the application

Choose a task below or follow the [eight-example learning path](../examples/README.md#learning-path)
in the full checkout.

| When you need | Do this | Complete example |
| --- | --- | --- |
| A form that works in short windows | Put the fields in `ui.column(overflow=.Scroll_Y)` and keep actions below it. | [Form](../examples/02_form/main.odin) |
| A helper used more than once, or rows that reorder | Wrap each instance in [`ui.key_scope(ctx, item.id)`](guide.md#give-repeated-data-stable-identity); a single control needs no key | [Async List](../examples/03_async_list/main.odin) |
| A procedure that owns its container | Use [`ui.panel_begin` and `ui.panel_end`](guide.md#procedures-that-own-a-container), not a wrapped `ui.panel` | [Recording Review](../examples/20_responsive_overlays/README.md) |
| A small window or large text | Keep actions and status outside the scroll area and let the rest scroll | [Recording Review](../examples/20_responsive_overlays/README.md) |
| A menu or a confirmation | Describe it in `ui.run(render_overlays=...)`, after the ordinary root closes | [Recording Review](../examples/20_responsive_overlays/README.md) |
| A result from a worker or a browser Promise | Store it, call `ui.wake`, and adopt it in `on_wake` | [Portable Lifetime](../examples/21_portable_lifetime/README.md) |
| A browser build | Keep `App` in package storage, acquire in `on_start`, release in `on_stop` | [Portable Lifetime](../examples/21_portable_lifetime/README.md) |
| Light and dark, or enlarged text | [Choose a theme from `ui.system_color_scheme`](guide.md#follow-the-users-appearance-settings); the host applies text size | [Portable Lifetime](../examples/21_portable_lifetime/README.md) |
| To know that the screen matches your data | Test with `testui`, which checks this after every turn; a failure names the source line that shows old data | [State and Reuse](../examples/22_state_and_reuse/README.md) |
| Keys for a whole custom control | [Check the focused node and its ancestors](guide.md#handle-keys-for-a-whole-compound-control) with `focused_node` and `node_info` | [Segmented Control](../examples/12_custom_segmented_control/README.md) |
| Your own look on existing behavior | Compose parts around a built-in owner | [Composable Select](../examples/18_composable_select_parts/README.md) |

To build your own application for the browser, copy `build.sh` and
`web/index.html` from Portable Lifetime and point the script's `REPO_ROOT` at
`vendor/alicorn`. It needs `wasm-ld` and Node.js on `PATH`.

Alicorn already reuses unchanged layout, text and paint. Region caching and
revisions are an optimization for a measured cost. Leave them until a profile
asks for them.

Then continue with [component recipes](recipes.md), the
[layout guide](layout.md), and the [public API reference](reference.md).

## Install the prerequisites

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

- **Windows:** MSVC and a Windows SDK, plus the Odin SDL3 vendor runtime. The
  supported Odin distribution already contains the pinned wgpu-native library
  and DLL under `vendor/wgpu/lib`.
- **macOS:** Xcode Command Line Tools and SDL3 3.4.20, for example
  `brew install sdl3`. Install the pinned wgpu-native runtime into your Odin
  SDK from the checkout root once with
  `sh tools/setup_macos_wgpu_native.sh "$(odin root)"`.
- **Linux:** SDL3 development files, Fontconfig, Vulkan and Wayland development
  files for your session, `pkg-config`, and a C compiler. Install the pinned
  wgpu-native runtime into your Odin SDK from the checkout root once with
  `sh tools/setup_linux_wgpu_native.sh "$(odin root)"`. Native Linux acceptance
  is narrower than Windows and macOS.

Native `ui.run` and headless `testui/capture` use the WebGPU renderer by
default, as do browser builds; SDL3 remains the window, input, and platform
layer. On macOS and Linux the pinned wgpu-native library is therefore a standard
build dependency, as above (and is included in the consumer archive tools).
SDL_GPU remains available as an explicit development override with
`-define:ALICORN_RENDERER=sdl_gpu`, `--renderer=sdl-gpu` / `--sdl-gpu` on the
shell build helpers, or `-Renderer SDL_GPU` in PowerShell. Emoji and AliKit
remain optional.

AliKit's source components ship under `kit/`; import a package such as
`alicorn:kit/tree_view` when you need it. Kit packages use the same Alicorn
collection and do not require a second checkout or collection. Browse the
[component catalog](../kit/docs/components.md). The first native build
downloads the pinned AccessKit artifact and binding; subsequent builds use the
verified local cache and can run offline. A native WebGPU build or `--webgpu`
build likewise resolves wgpu-native from `dependencies/wgpu-native-dist.json`
(official release when its capability gate is satisfied, otherwise the pinned
Alicorn overlay verified by archive and binary SHA-256) into `.deps/wgpu-native`
or `ALICORN_CACHE_DIR`; it needs no Rust, Cargo or LLVM and subsequent builds
work offline.

## Contributor setup

Contributing to Alicorn itself requires the full Git checkout, maintainer
dependencies, and repository checks. Start with the
[Contributor guide](development.md).
