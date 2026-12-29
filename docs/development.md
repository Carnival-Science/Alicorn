# Development

This page is for working on Alicorn itself. For a fresh installation and the
native starter app, use [Getting Started](getting-started.md).

## Repository map

```text
runtime/          retained runtime and lower-level public API
ui/               convenience API for ordinary native application UI (default WebGPU host)
ui/webgpu/        compatibility alias for the former opt-in `webgpu.run` entry
renderer/cpu/     shared backend-neutral mesh, text, image, and material prep
renderer/webgpu/  shared WebGPU renderer; the host owns device and submission
native/sdl_gpu/   SDL3 / SDL_GPU host and compositor (explicit development override)
host/sdl3/        SDL3 WebGPU host plus shared window/event/chrome/accessibility code
host/sdl3/input/  WebGPU-agnostic SDL3 key, pointer, wheel, and text mapping
host/sdl3/clipboard/  shared synchronous SDL3 clipboard service
host/sdl3/dialogs/    shared native file-dialog bridge
host/sdl3/file_drag/  shared native drag-out source (Windows OLE)
host/sdl3/live_resize/  shared modal resize/move dispatch and window-frame geometry
host/sdl3/window_frame/ shared integrated-frame window predicates
host/sdl3/appearance/  shared native accessibility-appearance detection and monitor
host/web/         browser (`js_wasm32`) host: input, composition, scheduling, DOM/ARIA
host/presentation shared hosted-surface presenter (WebGPU)
host/plugin/      embeddable child-HWND editor adapter for external plugin hosts
host/plugin/accessibility optional per-editor AccessKit bridge (Windows)
host/diagnostics/ shared, renderer-neutral developer diagnostics
host/fonts/       shared desktop font seeding
host/stale_check/ sampled stale description check for the native hosts
host/menus/       shared native menu model and platform adapters
examples/         numbered native application lessons
tests/fixtures/   focused runtime and lifecycle validation applications
                  (composition_consumer/ is built outside the repo by
                  tools/test_composition_consumer.* against public packages)
tests/            deterministic foundation tests
benchmarks/       retained-work benchmark workloads
third_party/      vendored dependencies and their notices
```

## Build and test

The standard checks build examples and run the headless suite:

```powershell
.\tools\check.ps1
```

```sh
./tools/check.sh
```

`test.ps1` / `test.sh` also compile the native SDL/GPU entry point before
running tests. The native compile and smoke runner requires the platform setup
from [Getting Started](getting-started.md).

For focused work:

```powershell
.\tools\test.ps1
.\tools\bench.ps1
.\tools\bench_text_layout.ps1
.\tools\native_sdl_gpu.ps1 -SurfaceStress
```

```sh
./tools/test.sh
./tools/bench.sh
./tools/bench_text_layout.sh
./tools/native_sdl_gpu.sh
```

### Release checklist

- Set the release date in the changelog heading, then update the anchors that use
  it in `docs/README.md` and the commit ledger. Point the latest-release links in
  `README.md` and `docs/README.md` at the new tag.
- Extend the commit ledger in `docs/releases/` to the candidate. Every commit since
  the previous tag belongs in it, merges included.
- Update the checked revision in the
  [authoring skill](../.agents/skills/alicorn-odin-ui/SKILL.md).
- Attach the consumer archive and its `.sha256` to the release, and then update the
  source instructions in [Getting Started](getting-started.md) and
  [the consumer guide](consumer.md). Arguments passed to Odin and files an application
  ships are also the [build contract](build-contract.md): change both together.
- Record the exact candidate Alicorn SHA, supported Odin release, and
  platform prerequisites. Run the checks above and the hosted jobs on that SHA.
- Verify that the [consumer archive workflow](../.github/workflows/consumer-distribution.yml)
  builds the external Hello app and runs the migrated GPU surface producer
  tests from an extracted archive. Record build, tests, and smoke separately.
- Refresh the upstream revisions in the [consumer upgrade matrix](research/issue-307-consumer-upgrade-matrix.md).
  Check the consumer's original pin with its matching compiler and the
  candidate with its supported compiler in separate clean copies. Record
  unreachable repositories, missing SDKs, and unrun native smokes explicitly.
  The full consumer matrix is a release review step outside routine CI.
- Apply the [API support policy](api-compatibility.md). Include old and new
  calls, compiler requirements, deprecation status, and deliberate breaks in
  the release's migration notes. Link the notes from the changelog.

### WebGPU and hosted checks

Native `ui.run` and `testui/capture` use WebGPU by default, so the standard
Windows scripts link the shared wgpu-native runtime
(`-define:WGPU_SHARED=true`) and stage `SDL3.dll` plus `wgpu_native.dll` in the
output directory. On macOS and Linux install the pinned wgpu-native library into
the Odin SDK with `tools/setup_macos_wgpu_native.sh` or
`tools/setup_linux_wgpu_native.sh`; `tools/common.sh` adds the shared define and
runtime rpath. The explicit SDL_GPU development override is
`-define:ALICORN_RENDERER=sdl_gpu` (or `-Renderer SDL_GPU` in PowerShell,
`--renderer=sdl-gpu` / `--sdl-gpu` on the shell helpers), and `ui.run_sdl_gpu`
selects it for one program. The WebGPU and hosted checks are:

```powershell
# Builds every example; default WebGPU builds stage SDL3.dll plus wgpu_native.dll
# in out\examples\. Use -Renderer SDL_GPU for the reference override.
.\tools\build_examples.ps1
# Proves the explicit SDL_GPU override builds and smokes without the shared
# wgpu-native runtime while default WebGPU consumers still require it.
.\tools\test_sdl_gpu_without_wgpu_native.ps1
# Real-GPU appearance preference parity: toggles Windows high contrast and
# compares example 16 on the hosted WebGPU and SDL_GPU reference paths.
.\tools\validate_appearance_parity.ps1 -Preference contrast
# Scripted real-window runners for example 16.
.\tools\validate_native_webgpu_ui.ps1 -Executable out\examples\16_native_webgpu_ui.exe -Backend d3d12
.\tools\validate_native_webgpu_resize.ps1 -Executable out\examples\16_native_webgpu_ui.exe -Backend d3d12
.\tools\validate_native_webgpu_dpi.ps1 -Executable out\examples\16_native_webgpu_ui.exe -Backend d3d12
.\tools\validate_native_webgpu_tab_drag.ps1 -Executable out\examples\16_native_webgpu_ui.exe -Backend d3d12
# Build and run the retained multiwindow workload; verifies independent primary/auxiliary Hosted_Runtime steps.
.\tools\validate_webgpu_multiwindow.ps1 -Odin C:\odin\odin.exe -Backend d3d12
# Minimal external Win32 parent hosting embedded editors (issue #121).
.\tools\validate_plugin_host.ps1 -Backend d3d12 -HoldMs 3500 -Screenshot out\plugin-host.png
# Test-only wgpu-native export: induce D3D12 backend removal, then recover.
.\tools\validate_wgpu_native_backend_removal.ps1
```

On a physical Linux machine, run the bounded native WebGPU acceptance checks
once from Wayland and once from a native X11 login. Each invocation writes its
own adapter/environment record, build and smoke logs, and summary:

```sh
sh tools/validate_native_webgpu_linux.sh --session wayland --odin /path/to/odin
sh tools/validate_native_webgpu_linux.sh --session x11 --odin /path/to/odin
```

The script refuses to count XWayland as the X11 session and rejects a software
Vulkan adapter. It does not automate fractional-scale monitor movement,
consumer dogfooding, or physical accessibility review; use the
[Linux hardware runbook](validation/hardware-validation-linux.md) for those
steps.

Browser host code is exercised with `odin check ... -target:js_wasm32` and the
Node tests `tools/test_web_scheduler.js` and `tools/test_webgpu_ui_host.js`.
Examples 17 and 19 have `build.ps1`/`build.sh` scripts that stage localhost
pages; WebGPU requires a secure context. Example 19 builds against the AliKit
revision in its shared dependencies lock and exercises the same AliKit
composition through `ui.run` (WebGPU default; `ui/webgpu.run` remains an alias)
on the native SDL3 WebGPU host and browser WebGPU host. Example 16 is the
native renderer probe; pass `--backend=sdl-gpu` (or `--renderer=sdl-gpu`) to
compare against the explicit SDL_GPU host.

`tests/fixtures/web_lifetime` is the browser `ui.run` ownership fixture (#305):
`tests/fixtures/web_lifetime/build.ps1|build.sh <variant>` builds it and
`node tools/test_web_lifetime.js` runs every variant in headless Chromium
(`CHROME_BIN` selects the browser; CI runs it in `webgpu-browser.yml`). The
variants compile on every suite run through `tools/check_web_ui_package.*`, and
natively through `tools/test.*`. The contract is in the guide's
[lifetime section](guide.md#own-your-state-and-its-lifetime-on-every-target).

The wake-policy acceptance fixtures (#304) are manual and not part of CI.
`tests/fixtures/web_wake_policy/build.ps1 -Variant default|explicit` builds the
browser fixture into `out/web_wake_policy`; serve that directory and call
`window.__wake.publish(value, count)` from the page, which reports requests,
host events, callbacks and descriptions through `window.__wake.counts()`.
`tools/secondary_wake_policy.ps1 [-Explicit | -Manual]` runs a primary and a
secondary native window and prints the same per-window counts. The
[#304 record](research/issue-304-wake-invalidation.md#8-follow-up-acceptance-real-browser-and-real-secondary-window)
has the results.

`tests/fixtures/shared_windows` opens two windows that show one counter and changes
it from each while the other sleeps (#317). It exits nonzero if either is left
behind. It is manual, because it opens windows. Build it with
`-collection:alicorn="$PWD"` and the AccessKit linker flags from `tools/common.sh`;
`-define:SHARED_WINDOWS_WEBGPU=true` selects the default SDL3/WebGPU host, while
the default build without the define explicitly selects `ui.run_sdl_gpu` for the
SDL_GPU comparison.
`tests/fixtures/window_updates_benchmark` measures one to eight windows without
opening any, in about a minute.

The JS/WASM target excludes runtime test files that import `core:testing` with
`#+build !js`. `core:testing` currently reaches native-only `core:os` code when
included in a `js_wasm32` package. The Web UI package script also needs
`wasm-ld` available on `PATH` to produce its final binary; on macOS, install it
with `brew install lld` and add `$(brew --prefix lld)/bin` to `PATH`.

On Windows, the AccessKit binding check's `verify-uia.ps1` window-selection
step can intermittently select the console or IME window instead of the fixture
window under Windows PowerShell 5.1; run the stages individually or use
PowerShell 7 when reproducing. See [odin-accesskit#1](https://github.com/samanshaiza004/odin-accesskit/issues/1).

### Headless application interaction tests
Import `alicorn:testui` to drive an application's normal render procedure and
callbacks against Alicorn's retained runtime without opening SDL or creating a
GPU device. The harness supports typed key/text/pointer/scroll input, semantic
actions, owned semantic/layout snapshots, and explicit virtual time. Physical
clicks still go through hit testing; semantic actions test the separately
advertised accessibility contract. See [`testui/README.md`](../testui/README.md)
for ownership rules and the native/GPU guarantees it does not claim.

`tools/validate_capture.sh` draws synthetic screens, a minimal app and the
Control Gallery through
[`testui/capture`](../testui/capture/README.md) and leaves the images in
`out/captures`. It needs a graphics driver and no display, so it is separate from
`tools/test.sh`; Linux CI runs it on Mesa lavapipe and uploads the images.
`tools/validate_capture.ps1` is the Windows form, which also checks that no
window appears and runs in the Windows CI job. Capture uses the WebGPU
compositor by default; both scripts run the parity test that selects the
SDL_GPU reference through `alicorn:testui/capture/sdl_gpu` and compare the two
drawings. `capture_webgpu.use()` is a compatibility no-op.

The public regression includes a virtualized History-style commit list. Page
Down must update selection and bring the selected row inside the actual scroll
viewport. A negative control updates selection while reveal is disabled and
confirms the selected logical row remains unrealized, proving the assertion
would catch a missing reveal request.

The scripts accept `-Odin PATH` on PowerShell and `--odin PATH` on Unix-like
shells. They otherwise use `ALICORN_ODIN`, then `odin` on `PATH`.

### Application-oriented entry points

The same thin scripts work for repository examples and vendored applications:

    ./tools/run.sh examples/01_hello
    ./tools/build.sh examples/01_hello --release -define:DEBUG_UI=true
    ./tools/check.sh examples/01_hello
    ./tools/test.sh examples/12_custom_segmented_control

    .\tools\run.ps1 examples\01_hello
    .\tools\build.ps1 examples\01_hello -Release -OdinArgs @('-define:DEBUG_UI=true')
    .\tools\check.ps1 examples\01_hello
    .\tools\test.ps1 examples\12_custom_segmented_control

Targets may be package directories or .odin files. A file selects its containing
package by default; --file / -File selects Odin single-file mode. Build and run
write repository targets under out/apps/<package-path>; external applications
write under their package's build directory. run starts the process with the
package directory as its working directory. Odin flags are forwarded without a
tool-specific translation layer; PowerShell accepts them in -OdinArgs, and
run.ps1 accepts process arguments in -AppArgs. Explicit relative output paths
are resolved from the directory where the command was invoked.

The no-target tools/test.sh and tools/test.ps1 commands retain the full
foundation suite for compatibility with contributor scripts and CI. Supplying
a target runs only that package's Odin tests. The no-target check scripts keep
the full repository compile checks; supplying a target checks just that package.
The reduced consumer archive includes the targeted entry points, not the
maintainer-only foundation test tree.

Native packaging has platform wrappers where Alicorn already has a verified
packager: tools/package.sh on macOS and tools/package.ps1 on Windows. Linux
applications use build.sh and a distribution-specific packaging format; Alicorn
does not yet define a Linux bundle contract.

The Control Gallery imports the optional AliKit packages listed in
[`examples/08_control_gallery/dependencies.lock.json`](../examples/08_control_gallery/dependencies.lock.json).
That lock is the one record of the AliKit revision. Check it out once after
cloning, and again whenever the lock changes:

```powershell
.\tools\bootstrap_alikit.ps1
```

```sh
sh tools/bootstrap_alikit.sh
```

The bootstrap places the locked revision at `.deps/alicorn-kit`. The build and
test scripts use that checkout by default and refuse to run if it is at a
different revision or has uncommitted changes (modified or untracked files).
The bootstrap never discards local changes; it stops and names them. CI runs
the same bootstrap.

To develop AliKit and Alicorn together, point the scripts at your own checkout
with `-AliKitRoot PATH` (PowerShell `run_example.ps1`, `build_examples.ps1`,
`test.ps1`, `check.ps1`), `--alikit-root PATH` (Unix-like scripts), or
`ALIKIT_ROOT`. An override is used as given; the scripts only warn when its
revision differs from the lock or it has uncommitted changes.

This dependency is used only by the Control Gallery; Alicorn itself remains
independent of AliKit.

### Physical window validation

Two Windows runners drive real `SendInput` input against
`examples/16_native_webgpu_ui` and assert host behavior that a headless test
cannot reach:

```powershell
.\tools\validate_native_webgpu_chrome.ps1 -Executable out\example16\16_native_webgpu_ui.exe -Backend d3d12
.\tools\validate_native_webgpu_resize.ps1 -Executable out\example16\16_native_webgpu_ui.exe -Backend d3d12
.\tools\validate_native_webgpu_topmost.ps1 -Executable out\example16\16_native_webgpu_ui.exe -Backend d3d12
```

The chrome runner covers hit testing, caption drag/maximize/minimize, edge
resize, and theme-message survival. The resize runner adds
`--live-resize-smoke` and `--test-live-resize-trace` and proves that frames are
presented *during* a modal move/resize drag: it counts per-frame trace lines from
a dedicated reader thread, compares the drawable size and aspect with the live
client rectangle, and cross-checks the fixture's own width accounting. Run it
with `-Mode application -ExtraArguments '--renderer=webgpu'` against a consumer
build (Scratchpad) for the same drags without fixture chrome. The mechanism it
exercises is shared with `native/sdl_gpu`; see
[`hosted-runtime.md`](hosted-runtime.md#live-resize-and-window-movement).
The topmost runner adds `--topmost-child-smoke`, hovers the real cursor in and out of
an `ALWAYS_ON_TOP` integrated-chrome child, and asserts the window rectangle
never moves; without the shared `WM_WINDOWPOSCHANGING` guard
(`host/sdl3/window_frame`) it reports the historical `(-8,-31)` drift.

### Matched renderer/backend capture comparison

`tools/compare_backends.ps1` is the standard evidence harness for renderer
parity. One command runs the same application scene on every renderer/backend,
presses F12 through the host capture shortcut, proves the frame settled (two
consecutive captures byte-identical), and diffs each hosted frame against the
reference frame:

```powershell
.\tools\compare_backends.ps1 `
    -Executable C:\work\scratchpad\out\c4\scratchpad-alicorn.exe `
    -Scene go-editor -Theme cool-light -Reference sdl-gpu `
    -Backends @(
        @{ Name = 'sdl-gpu'; Env = @{ SCRATCHPAD_RENDERER = 'sdl-gpu' } },
        @{ Name = 'webgpu-d3d12'; Env = @{ SCRATCHPAD_RENDERER = 'webgpu' }; Args = @('--backend=d3d12') },
        @{ Name = 'webgpu-vulkan'; Env = @{ SCRATCHPAD_RENDERER = 'webgpu' }; Args = @('--backend=vulkan') }
    ) `
    -StateFiles @(
        @{ Path = "$env:APPDATA\Scratchpad\session.json"; Source = 'fixtures\session-go.json' },
        @{ Path = "$env:LOCALAPPDATA\Scratchpad\preferences.json"; Source = 'fixtures\prefs-cool-light.json' }
    ) `
    -RegionsFile .\tools\compare_regions.scratchpad-1216x799.json `
    -OutputDir out\backend-compare\go-cool-light
```

Each leg launches with `--diagnostics --capture-dir=... --capture-after=600`;
the large `--capture-after` suppresses the host's automatic 2 s capture so the
evidence is the settled frame requested by the harness. `-StateFiles` installs
restored application state for the run (an empty `Source` removes the file),
backs up what was there, and restores it byte-for-byte with SHA-256 verification
in a `finally` block. `-Backends` supplies the per-leg environment and extra
arguments, so the harness is not Scratchpad-specific.

The report contains, per candidate backend, the full-frame channel diff and the
named-region statistics from the regions file: differing channels, percent, max
and mean delta, differing pixels, and the bounding box. Captures, `report.md`,
`report.json`, and the per-pair diff JSON stay under `-OutputDir`, which defaults
to `out\backend-compare\<scene>-<theme>-<stamp>` and is git-ignored.

The capture driving (window activation, F12, bundle discovery) is Windows-only,
matching the other F12 runners; `ppm_diff.py` and `theme_contrast.py` are
portable and can compare any two captured PPMs.

Standalone pieces:

- `python tools/ppm_diff.py --a reference.ppm --b candidate.ppm [--regions ...]`
  prints and optionally writes the diff JSON/markdown; `--fail-on-diff` exits 3.
- `python tools/theme_contrast.py --theme name=style_generated.odin ...` reports
  syntax-token contrast in generated style themes, against the editor background
  and against plain text.
- `python tools/test_compare_tools.py` covers the PPM parser, region statistics,
  and the contrast math.

### Linux NixOS/Mango validation

The Linux-specific runner separates deterministic contracts from evidence that
requires a real Wayland session:

```sh
sh tools/linux_native_acceptance.sh --odin /path/to/odin
```

It forces the Wayland/Vulkan SDL path, records selected host/toolchain probes,
runs the existing headless and native contracts, and writes logs plus a
diagnostic bundle under `out/linux-native-acceptance/`. Use `--headless` only
for compile and contract checks; it cannot validate a compositor, GPU session,
physical input, IME, portals, accessibility clients, monitors, or Mango
behavior. Complete the [Linux native acceptance matrix](validation/linux-native-acceptance.md)
for those boundaries.

### Odin `dev-2026-12` toolchain

Alicorn's supported baseline is the official
[Odin `dev-2026-12` release](https://github.com/odin-lang/Odin/releases/tag/dev-2026-12).
Windows CI pins that release through `laytan/setup-odin`; macOS CI uses
`tools/setup_macos_odin.sh`, which verifies the official Apple Silicon archive
against its pinned SHA-256 before checking the SDK directories and compiler
version. The official release has no Intel macOS binary, so the bootstrap
explicitly builds the signed source tag on `x86_64` using the documented
Xcode/LLVM prerequisites. CI puts the selected SDK first on `PATH` and sets
`ODIN_ROOT` and `ALICORN_ODIN` to the same installation, so an unrelated SDK
cannot supply its libraries.

To reproduce with a fresh installation (no Homebrew Odin changes):

```sh
odin_root="$(mktemp -d)/odin"
sh tools/setup_macos_odin.sh "$odin_root"
export PATH="$odin_root:$PATH" ODIN_ROOT="$odin_root" ALICORN_ODIN="$odin_root/odin"
odin version
./tools/check.sh
./tools/test.sh
./tools/bench.sh
bash tools/build_native_release.sh --odin "$(command -v odin)" --sdl-linkage static
python3 tools/test_package_macos.py
```

The destination must not already exist; the bootstrap never reuses an installed
SDK. Other native prerequisites, including SDL3 `3.4.20`, still apply.

The December migration preserves the November updates for new Darwin framework
bindings, escape analysis, and `core:image.Image.pixels` representation. Odin
now errors when `odin test` targets a package with no active `@(test)`
procedures, so Unix runs package checks for the Windows-only SDL window-frame
and file-drag suites instead of invoking an empty test runner. Keep default
atomic-order analysis enabled. Run `-vet-atomic-access` separately as an
additional audit; it is stricter and is not part of the normal build flags.
The native SDL version guard enforces SDL 3.4.20 on macOS. The pinned shared
runtime is built from the verified upstream source archive during native CI.

## Native diagnostics

The reusable native `Run` host provides a visual inspector when started with
`--inspector`. Press `F9` to open or close it; `--inspector-open` enables it and
opens it at startup. `Escape` or the inspector's Close button also closes it.
The inspector is disabled by default.

The Tree tab shows a collapsible retained hierarchy. Select a row for node
identity, source location, component/key scope, bounds, and interaction state.
Use Pick (or `P`) and click an application node to inspect it without activating it.
The Focus tab shows keyboard focus, semantic identity, its durable owner, and
its currently realized node. Work shows retained stage counters, presentation
and submission revisions, and host timings. Causes shows bounded recent
transactions with actions, invalidations, stage work, and submissions.
Motion shows the selected owner's captured declaration site and cause,
response intent, target and last presented values with per-property sample
timestamps, residual velocity, per-property tolerances, settlement bound, and
the current runtime clock/source, plus retained
input/accessibility geometry policy. Its fixed 128-event ring records state
transitions, not every sample; the tab displays the latest 64 and reports
evictions. Sampling and owner visits are aggregated. Presentation requests,
coalesced requests, acknowledged app submissions, native timer wakes, restore
samples, and measured sampling time are shown separately from inspector-only
work. Reading or freezing this view never samples, wakes, or mutates the
application runtime.

The inspector is an Alicorn UI in its own retained runtime, composited above
the application. Pointer and wheel input over its panel belongs to the
inspector; input outside the panel continues to the application. A gesture
stays with the runtime that received its press. The application retains
keyboard and IME ownership until the inspector panel is clicked. Clicking the
application returns that ownership, and Pick intercepts an application click
to select a node without activating it. App focus and semantic focus are
otherwise preserved. Async application work and window lifecycle events
continue. It refreshes when inspected state changes or the developer interacts,
and adds no periodic tick or idle polling. An application identity error
remains visible in the inspector. With inspector opt-in, the host suspends
further descriptions of the failed application for the remainder of that run,
allowing the independent inspector to stay usable and return to idle.

Run the inspector fixture for a bounded native check and screenshot:

```powershell
.\tools\native_sdl_gpu.ps1 -InspectorOpen -Smoke -Diagnostics -CaptureAfter 0
```

```sh
./tools/native_sdl_gpu.sh --inspector-open --smoke --diagnostics --capture-after=0
```

The fixture has nested components, semantic focus, a virtual list, and actions.
Its `--inspector-input-smoke` mode injects SDL input through the production host
to check that application composition and committed text still reach the
focused editor while the inspector is visible and after it closes. Picking
isolation and panel ownership are covered by deterministic native-host tests.
Add `--inspector-identity-error` to inspect an intentional duplicate-key error.
These two switches belong to the fixture;
`--inspector` and `--inspector-open` work with any app using the reusable host,
without application diagnostics code.

### Motion inspector and virtual-clock replay

The Motion tab is passive: it shows the selected retained owner's declaration,
cause, intent, target, last presented pose and velocity, tolerances, settlement
bound, and the native scheduler's next presentation deadline. Its bounded trace
records transitions rather than every sample. The runtime replay regression
drives the same A→B→C interruptions with sparse and irregular sample schedules,
then checks no-op retargeting, reduced-motion rewriting, suspension, and a
single current-time sample after a hidden gap.

For a readable native capture of interrupted motion in Example 09, use:

```powershell
.\tools\run_example.ps1 -Example 09_retained_motion -Speed `
  -AppArgs @('--motion-validation', '--motion-inspector-review', '--inspector-motion',
    '--diagnostics', '--capture-after=1', '--capture-dir=out/issue-144/motion-inspector')
```

For the settled state and a bounded idle checkpoint, use:

```powershell
.\tools\run_example.ps1 -Example 09_retained_motion -Speed `
  -AppArgs @('--motion-validation-long', '--motion-inspector-review', '--inspector-motion',
    '--diagnostics', '--capture-after=8', '--idle-validation-seconds=10',
    '--capture-dir=out/issue-144/motion-settled')
```

`--inspector-motion` opts into the native inspector and opens its Motion tab.
The review flag gives the example a larger client area for captures. The
validation report in `docs/validation/issue-144-motion-diagnostics.md` records
the tested commands, screenshots, paired closed-inspector idle run, and its
limits. Native hidden-window suspension remains a separate host lifecycle check;
the virtual-clock replay verifies that inspection during suspension does not
advance the last presented sample.

For a real native accessibility working-set experiment with one million logical
rows, run:

```powershell
.\tools\native_sdl_gpu.ps1 -MillionRowAccessibility
```

The fixture exports visible rows plus an eight-row horizon on either side. Its
status line shows the current range and counts ScrollIntoView, focus, and
collection scroll requests. Use Narrator or NVDA to navigate beyond the
exported horizon and verify that the range advances, old platform items retire,
and the exported item count stays bounded. This fixture is intended to test
actual AT traversal; the runtime test alone does not establish that behavior.

```powershell
.\out\alicorn_sdl_gpu.exe --inspector-fixture --inspector-input-smoke
.\out\alicorn_sdl_gpu.exe --inspector-fixture --inspector-input-smoke --inspector-identity-error
```

Use `--capture-after=0` for a static startup capture, or press `F12` during an
interactive run. With diagnostics enabled the host writes one automatic capture
`--capture-after` seconds after launch (2 by default). An idle window wakes once
for that deadline and then sleeps again; no frame is drawn for it. If nothing has
been presented by then, the first frame presented is captured. Closing the window
earlier writes no automatic capture. No other wake, such as
`--idle-validation-seconds`, is needed.

`tools/validate_capture_after.ps1` checks this on real windows on both native
hosts, for idle, drawing and early-closed runs, and runs in the Windows CI job.

The native window supports `F10` to toggle the host-owned runtime HUD, `F11` to
toggle retained bounds, and `F12` for a diagnostic capture (including repeated
captures during one run). The implementation lives in `host/diagnostics` and is
shared with the hosted SDL3/WebGPU runtime; `native/sdl_gpu` keeps thin
compatibility shims and its own SDL_GPU overlay sink. See
[Host-owned UI loops](hosted-runtime.md#diagnostics) for the hosted contract,
backend identity, and capture-on-failure behavior.
The HUD reports recent application builds,
presentation updates, app-driven GPU submissions, host wakes, surface updates,
runtime allocations, retained-region reuse, last-interaction stage visits, and
input-to-submit latency. Its status classifies the latest work as `IDLE`,
`HOST` (input/wake only), `PRESENT` (retained presentation), `APP` (application
description/build), or `SURFACE` (custom-surface-only). Recent pointer-event
and hover-target-transition counts help distinguish ordinary mouse motion from
retained hover changes. It starts hidden and
does not add retained nodes or change application `Frame_Stats`. When visible,
the host redraws the current scene to composite the overlay; those HUD-only
submissions and encode costs are reported separately in the capture.

The fixed 256-sample flight recorder stores host wake/work counter deltas in a
rolling buffer. Event-driven idle time produces no synthetic frame samples;
zero application work while asleep is expected behavior, not a zero-FPS error.
The HUD uses one-shot idle/counter-expiry waits and returns to sleeping until
the next app or OS event. Timeline samples include an activity class and raw
pointer-event/hover-target-transition counts alongside application builds,
retained stage visits, surface updates, and app-driven GPU submissions.

F12 captures separate application build/tick, event handling, GPU encoding,
submission, and fence-wait timings, alongside retained-tree identity, layout
information, and the recent flight-recorder history.

```powershell
.\tools\native_sdl_gpu.ps1 -Diagnostics -CaptureAfter 2 -CaptureDir out\diagnostics
```

Each capture is written as a bundle under `out/diagnostics/`, for example
`20260928T165642.317Z-0001/diagnostics.json`, `inspector.txt`, `timeline.json`,
and `screenshot.ppm`. The timeline uses a versioned JSON schema and contains at
most the 256 most recent samples in oldest-to-newest order. The UTC timestamp
and sequence make repeated captures
distinct, and the JSON records the capture ID and frame. Treat these as
investigation artifacts, not golden-image compatibility promises.

The native host also supports a lightweight opt-in JSONL breadcrumb recorder.
It writes only fixed event names and correlation metadata (UTC and monotonic
timestamps, thread ID, source, and request ID); it does not record file paths or
event payloads. `--diagnostic-events` enables this recorder without enabling
the inspector HUD or automatic F12 capture. `--diagnostics` and
`--capture-dir=...` enable it alongside the existing diagnostics.

```powershell
.\tools\native_sdl_gpu.ps1 -DialogFixture -DialogInitialLocation none -DiagnosticEvents
```

The isolated folder-dialog fixture has no Caliber or application filesystem
code. Repeat with `-DialogInitialLocation ordinary` and `extended`; use Cancel,
choose a folder, reopen the dialog, and close the app while the dialog is open.
The host prints the `events.jsonl` path. Dialog events mark request receipt,
native invocation/return, callback entry/status/completion, UI-thread result
dispatch, and shutdown. The recorder flushes each rare event so a process
termination preserves the preceding boundary. This is lifecycle evidence, not
a substitute for a platform crash dump or symbols matching the crashed binary.

`tools/validate_images.ps1` on Windows or `sh tools/validate_images.sh` on
macOS builds a small SDL_GPU readback probe. It samples a decoded QOI image,
checks source-over RGB and alpha blending against a transparent-aware target,
and repeats at 100%, 125%, 150%, and 200% scale. This checks the platform's
selected GPU backend; it does not launch a window or validate app-specific
resource paths.

`tools/validate_text_specimen.ps1` reads one text scene back through SDL_GPU and
WebGPU at the same four scales and compares both with a CPU composite. Run it for
any change to text layout, hinting or glyph drawing; `-CaptureDirectory` also
writes the pictures. It also checks quality: the height of small text, and that
moved text rests on whole pixels. The color reference scene runs with it.
`tools/validate_text_specimen.sh` does the same on macOS and Linux, and hosted CI
runs it on all three systems. The
[text rendering record](research/text-rendering-quality.md) names a test for each
known quality issue.

## Change boundaries

- Keep app state in the app; do not make retained nodes own arbitrary pointers.
- Preserve stable logical keys and both update layers. Hosted entry points request
  descriptions for the application; `host.Application`, `Hosted_Runtime_Config`
  and a bare Runtime default to `.Explicit`. Do not move a default between them.
- Examples and docs do not invalidate where the host already does. The guide's
  [table](guide.md#when-the-interface-updates) is the source of truth; update it
  with any change to the policies.
- Keep SDL and GPU handles inside the native host.
- Input dispatch parity is a standing regression objective: a passing testui test
  must not hide behavior the hosts do differently. The routing order lives in
  `runtime/input_routing.odin` and is called by the SDL3 host, the web host and
  testui. Change it there, never in one caller, and add the case to
  `testui/dispatch_parity_test.odin`.
- `testui.open` drives `Hosted_Runtime` as the SDL3 and browser hosts do, through
  the program adapter in `runtime/program_host.odin`. `testui/headless.odin`
  replaces the platform only: clock, clipboard, file panel, windows and event
  queue. Put behavior in the hosted runtime, not in that file.
- Run the headless checks for runtime/API changes; run a native smoke on the
  target platform for host, input, text, or rendering changes.
- Work that should be linear needs a scaling test. `runtime/scaling_test.odin`
  times text, layout, reconciliation and semantics at one size and at four times
  that size, and fails above 8 times the time: linear work takes about 4,
  quadratic about 16. Add a case with any new per-item pass. Build with
  `-define:ALICORN_SCALING_REPORT=true` to print the ratios.
- Use benchmarks to compare a named workload, not as cross-machine promises.
- The [performance evidence index](performance.md) links the published
  cross-platform text-layout runs, Mac retained-work suite, and native-hello
  sample. These are workload-specific observations, not cross-machine
  promises; the native report includes raw evidence and qualified startup
  markers.
