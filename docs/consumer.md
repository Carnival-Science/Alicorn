# Using Alicorn in an application

This guide is for application developers. It describes the reduced consumer
source archive: a deterministic snapshot of Alicorn's public packages, their
compile-time assets, the pinned native accessibility dependency, and the small
build/packaging helpers needed by an external Odin application. The full Git
repository remains the contributor and maintainer environment.

For a released version, download the `alicorn-consumer-source-<revision>.tar.gz`
asset and its `.sha256` file from the Alicorn GitHub release, verify the
checksum, and extract the `alicorn/` directory. The `master` workflow publishes
the same archive as a short-lived Actions artifact. `CONSUMER-DISTRIBUTION.json`
records the exact source revision and SHA-256 of every packaged source file.

On macOS, verify a downloaded release asset with
`shasum -a 256 -c alicorn-consumer-source-<revision>.tar.gz.sha256`; on Linux
use `sha256sum -c` with the same sidecar. On Windows, use
`Get-FileHash -Algorithm SHA256` and compare it with the single digest in the
sidecar file.

## Install host prerequisites

- Install the complete Odin `dev-2026-12` distribution from the
  [official installation guide](https://odin-lang.org/docs/install/).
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
the optional WebGPU libraries. The downloaded AccessKit archive is 66,960,659
bytes; its current upstream bootstrap expands the complete multi-platform
release before selecting the host library. Keep the archive and `.deps`
directory for warm offline rebuilds.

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

From the Alicorn source directory, build the app without modifying its source
or creating a checkout beside it:

```sh
sh tools/build_consumer.sh --app /path/to/my-app --odin "$(command -v odin)"
```

PowerShell:

```powershell
.\tools\build_consumer.ps1 -App C:\src\my-app -Odin C:\Odin\odin.exe
```

The shell helper writes `APP/build/APP-NAME`. The PowerShell helper writes
`APP\build\APP-NAME.exe` and stages the matching `SDL3.dll` beside it. Both
helpers resolve Alicorn from their own source-distribution location, obtain the
pinned AccessKit collections and linker arguments, and leave Odin and the
application's working directory unchanged. Applications that need custom
compiler flags can use the same `tools/common.sh` or `tools/common.ps1`
functions directly.

## Test and optional packages

The consumer archive retains `alicorn:testui`, the public TestUI package. An
application test can import it normally and provide its own fixtures. It also
includes the version-matched `.agents/skills/alicorn-odin-ui/SKILL.md`,
`docs/component-authoring.md`, and two complete public-API component examples:
`examples/12_custom_segmented_control` and
`examples/18_composable_select_parts`. Their five focused `testui` source files
are included so an external developer can copy the package and inspect its
verification beside the implementation. The Control Gallery still belongs to
the full repository because it imports optional AliKit; AliKit remains a
separate dependency and is not pulled into the Alicorn archive.

Most internal `*_test.odin` files are omitted, except for the five authoring
example tests above and two files needed to type-check Alicorn's shared native
SDL_GPU package: the text-input contract helpers and their small paint-reference
dependency. `CONSUMER-DISTRIBUTION.json` records these exceptions; maintainer
test trees remain excluded.

Run the included component example tests from the extracted Alicorn directory
with the `dev-2026-12` compiler and the included build helpers:

```sh
REPO_ROOT="$(pwd -P)"
. tools/common.sh
ODIN="$(command -v odin)"
ACCESSKIT_LINK_FLAGS="$(alicorn_accesskit_linker_flags)"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" test \
  examples/12_custom_segmented_control -collection:alicorn="$REPO_ROOT"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" test \
  examples/18_composable_select_parts -collection:alicorn="$REPO_ROOT"
```

The reduced archive does not include the Control Gallery or maintainer
`docs/validation` records. Some full-repository documentation links point into
those trees; for complete source and tests available in this archive, use the
two copyable examples listed above and the included skill's consumer source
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

The packaging helpers accept an already-built external binary and product
metadata. On macOS, use `tools/package_macos.py`; it audits Mach-O dependencies,
bundles a shared SDL runtime when selected, ad-hoc signs the local `.app`, and
can launch-smoke-test it from an empty working directory. Supply the SDL
license and all five AccessKit notice inputs from the verified `.deps` cache
and pinned binding checkout so the package records dependency provenance.

On Windows, `tools/package_app.ps1` audits PE imports and packages either
shared or static SDL builds. The consumer build helper produces the shared-SDL
development build. Copy `examples/01_hello/package.json` into the application
and edit its product name, version, bundle identifier, and executable name.
Supply the license inputs from the verified dependency directories used by the
build. On macOS, for example:

```sh
ALICORN=/path/to/extracted/alicorn
ACCESSKIT="$ALICORN/.deps/accesskit/accesskit-c-0.23.1"
BINDING="$ALICORN/.deps/odin-accesskit"
SDL_PREFIX="$(brew --prefix sdl3)"

python3 "$ALICORN/tools/package_macos.py" \
  --executable /path/to/my-app/build/my-app \
  --metadata /path/to/my-app/package.json \
  --linkage shared --sdl-version 3.4.20 \
  --sdl-runtime "$SDL_PREFIX/lib/libSDL3.dylib" \
  --sdl-runtime-provider homebrew \
  --sdl-license "$SDL_PREFIX/share/licenses/SDL3/LICENSE.txt" \
  --accesskit-license-apache "$ACCESSKIT/LICENSE-APACHE" \
  --accesskit-license-mit "$ACCESSKIT/LICENSE-MIT" \
  --accesskit-license-chromium "$ACCESSKIT/LICENSE.chromium" \
  --accesskit-authors "$ACCESSKIT/AUTHORS" \
  --accesskit-binding-license "$BINDING/LICENSE" \
  --output /path/to/my-app/build/package
```

On Windows, pass the matching SDL runtime and license together with all five
AccessKit notices to `tools/package_app.ps1`:

```powershell
$Alicorn = 'C:\path\to\extracted\alicorn'
$AccessKit = Join-Path $Alicorn '.deps\accesskit\accesskit-c-0.23.1'
$Binding = Join-Path $Alicorn '.deps\odin-accesskit'

& (Join-Path $Alicorn 'tools\package_app.ps1') `
  -Executable 'C:\path\to\my-app\build\my-app.exe' `
  -Metadata 'C:\path\to\my-app\package.json' `
  -SDLLinkage Shared `
  -SDLRuntime 'C:\path\to\SDL3.dll' `
  -SDLLicense 'C:\path\to\SDL-LICENSE.txt' `
  -AccessKitLicenseApache (Join-Path $AccessKit 'LICENSE-APACHE') `
  -AccessKitLicenseMIT (Join-Path $AccessKit 'LICENSE-MIT') `
  -AccessKitLicenseChromium (Join-Path $AccessKit 'LICENSE.chromium') `
  -AccessKitAuthors (Join-Path $AccessKit 'AUTHORS') `
  -AccessKitBindingLicense (Join-Path $Binding 'LICENSE') `
  -OutputDirectory 'C:\path\to\my-app\build\package'
```

The packagers produce unsigned development packages; application signing,
notarization, installers, and release publication remain application
responsibilities.

The packagers include an `alicorn-package.json` manifest with executable and
bundled-library hashes, OS dependency imports, SDL provenance, Alicorn source
revision, and required license/notice hashes. macOS packages also check
Mach-O load paths; Windows packages audit PE imports. For an external macOS
app, pass the verified SDL license, runtime, and AccessKit notices to
`tools/package_macos.py`; the full command options are listed by
`python3 tools/package_macos.py --help`.
