# Using Alicorn in an application

This guide is for application developers. It describes the reduced consumer
source archive: a deterministic snapshot of Alicorn's public packages, their
compile-time assets, the pinned native accessibility dependency, and the small
build/packaging helpers needed by an external Odin application. The full Git
repository remains the contributor and maintainer environment.

For the first-window path, start with [Getting Started](getting-started.md).
For copyable controls and patterns, see [component authoring](consumer-component-authoring.md)
and [consumer recipes](consumer-recipes.md). This page records the detailed
dependency, test, and packaging contracts. For supported entry points,
historical compiler pins and upgrade guidance, see the [API compatibility
policy](api-compatibility.md) and the [v0.3 migration notes](migrations/v0.3.0.md).

For a released version, download the `alicorn-consumer-source-<revision>.tar.gz`
asset and its `.sha256` file from the Alicorn GitHub release, verify the
checksum, and extract the archive into your application's `vendor/` directory.
The archive contains a top-level `alicorn/` directory, creating the expected
`vendor/alicorn/` path. For example, on macOS or Linux:

```sh
mkdir -p vendor
tar -xzf alicorn-consumer-source-<revision>.tar.gz -C vendor
```

On Windows, create `vendor` and run `tar -xzf
alicorn-consumer-source-<revision>.tar.gz -C vendor` after verifying
the checksum with `Get-FileHash -Algorithm SHA256`. The `master` workflow publishes
the same archive as a short-lived Actions artifact. Until a release with the
asset is published, download the artifact from the
[Consumer source distribution workflow](https://github.com/Carnival-Science/Alicorn/actions/workflows/consumer-distribution.yml?query=branch%3Amaster);
artifacts are retained for 30 days. Alicorn v0.2.4 predates this workflow and
does not have the consumer archive asset. `CONSUMER-DISTRIBUTION.json` records
the exact source revision and SHA-256 of every packaged source file.

On macOS, verify a downloaded release asset with
`shasum -a 256 -c alicorn-consumer-source-<revision>.tar.gz.sha256`; on Linux
use `sha256sum -c` with the same sidecar. On Windows, use
`Get-FileHash -Algorithm SHA256` and compare it with the single digest in the
sidecar file.

## Install host prerequisites

- Install the complete Odin `dev-2026-12` distribution from the
  [official installation guide](https://odin-lang.org/docs/install/).
  Check `odin version` and `odin root`; the SDK root must contain `base/`,
  `core/`, and `vendor/`. When multiple compiler copies are installed, point
  `ALICORN_ODIN` at the chosen executable and `ODIN_ROOT` at its SDK root.
- Install the platform's native SDL3 development/runtime dependency. On macOS,
  use SDL3 3.4.20 (`brew install sdl3`) and Xcode Command Line Tools. On
  Windows, use an Odin distribution with `vendor/sdl3/SDL3.dll`, MSVC and the
  Windows SDK. On Linux, install the SDL3 development package, a C compiler,
  Fontconfig, Vulkan development files, and Wayland development files for a
  Wayland session.
- Install Git, curl, and unzip. The first native build checks out the exact
  `odin-accesskit` commit recorded in `dependencies/odin-accesskit.json` and
  downloads AccessKit C 0.23.1. Its archive is SHA-256 checked before use.

The default application path uses SDL_GPU. It does not require wgpu-native or
the optional WebGPU libraries. AccessKit C 0.23.1 downloads as a 66,960,659
byte ZIP and the bootstrap verifies the SHA-256 of the complete archive before
extracting files. It retains that ZIP for offline rebuilds and expands only the
current platform library, `include/accesskit.h` for the dependency ABI checks,
and the upstream license/author notices. Every extracted file is checked
against the binding's pinned per-file SHA-256 manifest. If a selected file is
missing or damaged, the bootstrap repairs it from the retained, verified ZIP
and verifies the replacement before publishing it. On macOS arm64 the selected
expanded files total 10,158,322 bytes, compared with 298,408,819 bytes for a
complete extraction. The archive plus selected files totaled 77,118,981
logical bytes in the measured cache. Keep `.deps` for warm offline rebuilds; a
different platform library can be extracted later from the same verified ZIP.

## Build an external application

Create an ordinary Odin package with `main.odin`:

```odin
package main

import "core:fmt"
import ui "alicorn:ui"

App :: struct { count: int }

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
	ui.run(&app, render, title="Hello", width=720, height=480)
}
```

From the application directory, use the scripts in the vendored Alicorn
folder. They follow Odin's package rules and do not require a project manifest:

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

A source file selects its containing package by default. Add `--file` (or
`-File`) to compile one source file as its own package. `--odin PATH`,
`--output FILE`, `--release`, `--webgpu`, and ordinary Odin compiler arguments
are supported. `--webgpu` selects the shared native wgpu library mode;
`-WebGPU` does the same in PowerShell. PowerShell accepts compiler arguments with
`-OdinArgs @('-o:speed', '-define:DEBUG_UI=true')`; `run.ps1` accepts app
arguments in `-AppArgs @(...)`. The executable goes under `build/` for an
external app and `out/apps/` for an Alicorn repository target. `run` starts it
with the application's package directory as the working directory. Windows
stages the SDK's `SDL3.dll` beside the executable. Selecting shared native
WebGPU with `--webgpu` (or `-WebGPU` in PowerShell) also stages Odin's pinned
`wgpu_native.dll` on Windows; the helper checks the v29.0.1.1 SHA-256 recorded in
`dependencies/webgpu-toolchain.md`. The default SDL_GPU build does not inspect
or copy wgpu-native. Relative `--output` paths are resolved from the command's
working directory. The older `build_consumer` helpers remain as compatibility
wrappers.

## Test and optional packages

The consumer archive retains `alicorn:testui`, the public TestUI package. An
application test can import it normally and provide its own fixtures. It also
includes the version-matched `.agents/skills/alicorn-odin-ui/SKILL.md`,
`docs/component-authoring.md`, and these complete public-API examples:

- `examples/04_custom_surface` — a retained GPU surface with ordered updates.
- `examples/12_custom_segmented_control` — a custom control with replaceable parts.
- `examples/18_composable_select_parts` — a Select composed by the application.
- `examples/20_responsive_overlays` — compact layout, scrolling, a menu and a
  confirmation dialog.
- `examples/21_portable_lifetime` — native and browser lifetime and asynchronous
  completion.

Their `testui` sources are included, where they have them, so an external
developer can copy the package and inspect its verification beside the
implementation. The Control Gallery still belongs to
the full repository because it imports optional AliKit; AliKit remains a
separate dependency and is not pulled into the Alicorn archive.

Most internal `*_test.odin` files are omitted, except for the authoring
example tests above and two files needed to type-check Alicorn's shared native
SDL_GPU package: the text-input contract helpers and their small paint-reference
dependency. `CONSUMER-DISTRIBUTION.json` records these exceptions; maintainer
test trees remain excluded.

Run the included component example tests from the extracted Alicorn directory
with the `dev-2026-12` compiler and the same targeted test entry point used by
applications:

```sh
./tools/test.sh examples/12_custom_segmented_control
./tools/test.sh examples/18_composable_select_parts
./tools/test.sh examples/20_responsive_overlays
```

The reduced archive does not include the Control Gallery or maintainer
`docs/validation` records. Some full-repository documentation links point into
those trees; for complete source and tests available in this archive, use the
copyable examples listed above and the included skill's consumer source
map.

Emoji is opt-in: import `alicorn:emoji` and call
`emoji.load_twemoji_fallback` during initialization. Its 2.7 MB font and
attribution files are included in the source archive, but are not embedded in
an application unless that package is imported. AliKit remains a separate,
optional dependency and is not needed by Alicorn applications.

Native and browser WebGPU remain optional. Their source, pins, build patches,
and supported wgpu-native setup scripts are present in the source archive.
The archive also retains the native WebGPU entry example and the browser
`ui.run` example at `examples/16_native_webgpu_ui` and
`examples/17_browser_webgpu_ui`; the browser example includes its standalone
build script and the Odin/WGPU JavaScript compatibility patch. Only native
WebGPU applications need the matching wgpu-native library; the default SDL_GPU
consumer build does not. On macOS, pass
`--webgpu` to the shell build helper after installing the pinned library so it
adds the shared-library define and runtime search path. The `ui.run` helper and
ordinary native consumers remain SDL_GPU by default.

The reduced archive keeps Runa's zlib license and its pinned upstream
provenance, along with only the Unicode property tables referenced by its
production `#load` directives. Their Unicode licensing notice is recorded in
`third_party/Runa/README.md`, and the included data files retain their own
version and copyright headers. The archive manifest hashes every retained
file.

## Package an application

Use the platform entry point for a normal app package. The macOS wrapper builds with the pinned SDL package path; Windows builds the app, stages SDL3.dll, and delegates to the existing PE and dependency auditor. Both require the package.json metadata described below.

macOS (from the application directory):

    ../alicorn/tools/package.sh . --metadata package.json --smoke-test

Windows PowerShell:

    ../alicorn/tools/package.ps1 . -Metadata package.json -SmokeTest

There is no Linux bundle contract yet; Linux applications can use build.sh and distribute with their chosen system-package format.

The packaging helpers accept an already-built external binary and product
metadata. Copy `examples/01_hello/package.json` into the application and edit
its product name, version, bundle identifier, and executable name. The
packagers derive SDL runtime/license and AccessKit notices from the ordinary
build environment and verified `.deps` cache. Explicit input flags remain
available for custom SDL installs or release pipelines.

On macOS, Homebrew SDL3 is discovered automatically. The helper audits Mach-O
dependencies, bundles the shared SDL runtime, ad-hoc signs the local `.app`, and
can launch-smoke-test it from an empty working directory:

```sh
ALICORN=/path/to/extracted/alicorn

"$ALICORN/tools/package.sh" /path/to/my-app \
  --metadata /path/to/my-app/package.json \
  --sdl-linkage shared --smoke-test
```

The helper can also use `SDL_RUNTIME` and `SDL_LICENSE` from a pinned SDL
build. Pass `--sdl-runtime`, `--sdl-license`, and `--sdl-runtime-provider`
when those inputs are not available through the environment or Homebrew.

On Windows, the default SDL_GPU package path stages `SDL3.dll` beside the
executable. The package wrapper keeps the existing SDL_GPU packaging contract;
WebGPU package linkage and notices are handled by the native release helpers
coordinated with the WebGPU migration. The packager derives the SDL runtime,
its license from the selected Odin distribution, and AccessKit notices from
`.deps`:

```powershell
$Alicorn = 'C:\path\to\extracted\alicorn'

& (Join-Path $Alicorn 'tools\package.ps1') 'C:\path\to\my-app' `
  -Metadata 'C:\path\to\my-app\package.json' `
  -OutputDirectory 'C:\path\to\my-app\dist\my-app' `
  -SmokeTest
```

The packagers produce unsigned development packages; application signing,
notarization, installers, and release publication remain application
responsibilities.

The packagers include an `alicorn-package.json` manifest with executable and
bundled-library hashes, OS dependency imports, SDL provenance, Alicorn source
revision, and required license/notice hashes. macOS packages also check
Mach-O load paths; Windows packages audit PE imports. When built from this
source distribution, the manifest also records the AccessKit archive digest
and binding commit. The full override options are listed by
`python3 tools/package_macos.py --help`.
