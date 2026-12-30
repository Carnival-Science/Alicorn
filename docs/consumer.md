# Using Alicorn in an application

Start with [Getting Started](getting-started.md) to install Odin, verify
the archive and run the [counter](../examples/01_hello/main.odin) and
[its test](../examples/01_hello/main_test.odin). The commands below assume
Alicorn is in `vendor/alicorn` under your application directory.

Read [Idiomatic Alicorn](idiomatic-alicorn.md) for everyday authoring patterns.

For supported entry points and upgrades, see the [API compatibility policy](api-compatibility.md)
and [v0.2.7 migration notes](migrations/v0.2.7.md). `CONSUMER-DISTRIBUTION.json`
records the source revision and SHA-256 of each packaged file.

## Install host prerequisites

See [platform requirements](getting-started.md#install-the-prerequisites).
The first native build checks out the `odin-accesskit` revision in
`dependencies/odin-accesskit.json`.

The default application path uses SDL_GPU. It does not require wgpu-native or
the optional WebGPU libraries; a native WebGPU build or `--webgpu` build
resolves wgpu-native from `dependencies/wgpu-native-dist.json` as described
below. AccessKit C 0.23.1 downloads as a 66,960,659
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

Set `ALICORN_CACHE_DIR` to keep one copy for
[several checkouts](build-contract.md#share-downloads-between-checkouts).

## Build an external application

From your application directory, check the package and build a release binary.

```sh
./vendor/alicorn/tools/check.sh .
./vendor/alicorn/tools/build.sh . --release
```

```powershell
./vendor/alicorn/tools/check.ps1 .
./vendor/alicorn/tools/build.ps1 . -Release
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
WebGPU with `--webgpu` (or `-WebGPU` in PowerShell) resolves wgpu-native
deterministically from `dependencies/wgpu-native-dist.json` (official release
when its capability gate is satisfied, otherwise the pinned Alicorn overlay
verified by archive and binary SHA-256), stages it into Odin's `vendor/wgpu/lib`
path and copies the verified `wgpu_native.dll` beside the executable on Windows.
The verified package stays cached under `.deps/wgpu-native` (or
`ALICORN_CACHE_DIR/wgpu-native`) so rebuilds work offline; `ALICORN_OFFLINE=1`
forbids network access explicitly. No Rust, Cargo or LLVM is required. The
default SDL_GPU build does not inspect or copy wgpu-native. Relative `--output`
paths are resolved from the command's working directory. The older
`build_consumer` helpers remain as compatibility wrappers.

To build with Cargo, Make, `ob` or a script of your own, ask Alicorn for the
[build contract](build-contract.md): compiler arguments, libraries and notices as
JSON. Do not source the other files in `tools/`; they change without notice.

## Test and component packages

The consumer archive retains `alicorn:testui`, the public TestUI package. An
application test can import it normally and provide its own fixtures. It also
includes the version-matched `.agents/skills/alicorn-odin-ui/SKILL.md`,
`docs/component-authoring.md`, and these complete public-API examples:

- `examples/02_form` — fields, checkboxes and sliders.
- `examples/04_custom_surface` — a retained GPU surface with ordered updates.
- `examples/12_custom_segmented_control` — a custom control with replaceable parts.
- `examples/18_composable_select_parts` — a Select composed by the application.
- `examples/20_responsive_overlays` — compact layout, scrolling, a menu and a
  confirmation dialog.
- `examples/21_portable_lifetime` — native and browser lifetime and asynchronous
  completion.
- `examples/22_state_and_reuse` — how the screen follows state, what is reused,
  and a stale value reported with its source line.

Each selected example ships with its tests. The manifest lists the files. The
source archive includes the Kit packages, package guides, examples, registry,
and tests. The Control Gallery, catalog website, and maintainer research stay
in the full checkout.

Run the component tests from the extracted Alicorn directory:

```sh
./tools/test.sh examples/12_custom_segmented_control
./tools/test.sh examples/18_composable_select_parts
./tools/test.sh examples/20_responsive_overlays
```

From the extracted archive, run the Kit package tests and the external
single-collection import check with:

```sh
python3 tools/test_kit_archive.py --odin /path/to/odin
```

Emoji is opt-in: import `alicorn:emoji` and call
`emoji.load_twemoji_fallback` during initialization. Its 2.7 MB font and
attribution files are included in the source archive, but are not embedded in
an application unless that package is imported. AliKit packages are included
under `kit/` and remain opt-in at the source level. For example:

```odin
import tree "alicorn:kit/tree_view"
```

The normal build helper already points Odin at the Alicorn root. A direct Odin
command needs only `-collection:alicorn=vendor/alicorn`; there is no separate
Kit collection. See the [component catalog](../kit/docs/components.md),
[registry](../kit/components.json), and
[migration notes](migrations/kit-consolidation.md) for package availability,
copy recipes, and upgrading an existing AliKit consumer.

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

    ./vendor/alicorn/tools/package.sh . --metadata package.json --smoke-test

Windows PowerShell:

    ./vendor/alicorn/tools/package.ps1 . -Metadata package.json -SmokeTest

There is no Linux bundle contract yet; Linux applications can use build.sh and distribute with their chosen system-package format.

The packaging helpers accept an already-built external binary and product
metadata. Copy `vendor/alicorn/examples/01_hello/package.json` into the application and edit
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
