# Experimental WebGPU-default branch: discovered migration backlog

Status: merged to `master` through PR #337 on 2026-12-30 (default now WebGPU;
SDL_GPU remains behind the explicit override). Before merge, the experimental
branch was reconciled with master on 2026-12-29 and integrated master through
the styling/effects/described-canvas work (`97203df4`) and the panel-shadow fix
(`a041c64d`). The original flip was based on `origin/master` at `4cc0fcd` and
had integrated Wave 2 host parity, #164, #292, Kit consolidation and device-loss
changes through `50ab6bdd`. Date: 2026-12-28; final integration update:
2026-12-30.

The founder-authorized experiment flips the native default to WebGPU without
deleting SDL_GPU, then exercises ordinary developer workflows to record every
break as a migration backlog item. The default flip is not a release claim:
physical desktop acceptance, clean-machine package installation, and browser
matrix evidence are recorded separately in the validation records linked from
[the WebGPU status page](../webgpu-migration.md).

## What the flip changes

- **`ui.run`** (`ui/run_native.odin`, `ui/run_webgpu.odin`) now calls the shared
  SDL3/WebGPU host (`host/sdl3`), maps the full `ui.run` callback/window/chrome
  surface through `run_hosted_config`, loads the canonical desktop font stack
  after `on_initialize`, injects the SDL3 clipboard service, and forwards
  `webgpu_memory`. `ui/webgpu/run.odin` is now a compatibility alias for
  `ui.run`.
- **Explicit SDL_GPU override**: build with
  `-define:ALICORN_RENDERER=sdl_gpu` (aliases `sdl-gpu`, `SDL_GPU`, `sdlgpu`),
  pass `--renderer=sdl-gpu` / `--sdl-gpu` to the shell helpers,
  `-Renderer SDL_GPU` to the PowerShell helpers, or call `ui.run_sdl_gpu`.
  Example 16 accepts `--backend=sdl-gpu` (and `--renderer=sdl-gpu`), and
  Timeline Lab accepts `--renderer=sdl_gpu`.
- **Headless capture** (`testui/capture`) now draws with the shared WebGPU
  compositor by default on an offscreen target. The former
  `testui/capture/webgpu` package and `capture_webgpu.use()` remain as a
  compatibility no-op. The reference SDL_GPU comparison is the explicit
  `alicorn:testui/capture/sdl_gpu` package (`use()`). An explicit SDL_GPU
  override build (`-define:ALICORN_RENDERER=sdl_gpu`) compiles the WebGPU capture
  compositor out and uses the SDL_GPU offscreen path by default, so an SDL_GPU
  capture build links no WebGPU compositor or shared wgpu-native runtime.
- **Device-loss return and recovery**: native `ui.run` and its `ui/webgpu.run`
  alias return `.Ok` when the application closes and `.Device_Lost` after
  `on_stop` if four recovery attempts fail (a smoke run still panics). The
  renderer releases every GPU handle after a device loss and ignores late loss
  callbacks from released device generations. The evidence and remaining
  wgpu-native limitation are in the
  [#337 device-loss record](issue-337-device-loss.md).
- **SDL3/WebGPU host parity fixes found by running examples**:
  `--idle-validation-seconds=N` / `--idle-proof-seconds=N` now bounds a WebGPU
  window like the SDL_GPU host; `--smoke` keeps the SDL_GPU host's three-second
  application window before a successful exit and bounds its timeout in the
  event wait.
- **Tooling and packaging** default to WebGPU on Windows via the shared
  wgpu-native runtime (`-define:WGPU_SHARED=true` + staged `wgpu_native.dll`),
  and on macOS/Linux via the shared runtime define plus rpath helper. Standard
  packages bundle `wgpu_native.dll` / `libwgpu_native.dylib` with the pinned
  Apache-2.0 and MIT notices and provenance manifest entries. SDL_GPU override
  builds and packages skip the shared wgpu runtime.
- **Documentation** updated for the default in Getting Started, consumer guide,
  development, packaging, WebGPU migration/architecture decisions, reference,
  hosted runtime, and example/capture guides.

## Local validation (Windows x64, RTX 2080 SUPER, Odin dev-2026-11 nightly)

| Check | Result |
| --- | --- |
| `tools/test.ps1` full foundation/native/WASM compile suite (integrated branch, 2026-12-29) | PASS; includes runtime, host suites, `ui`, `testui`, gallery, `native/sdl_gpu`, Kit suite, renderer WebGPU device-loss loop tests, build-contract and WASM/package checks |
| `tools/validate_capture.ps1` | PASS; default WebGPU capture (9 tests), SDL_GPU opt-out parity (2 tests), 0 of 243,000 pixels differ |
| `tools/test_sdl_gpu_without_wgpu_native.ps1` | PASS for explicit SDL_GPU override, including the SDL_GPU capture app build and capture with shared wgpu-native hidden; negative control default WebGPU fails without shared wgpu-native |
| `tools/validate_webgpu_device_loss_loop.ps1 -Losses 10` | PASS; 10/10 simulated in-process device losses recovered, 10 release reports, 0 leaked handle counters |
| `renderer\webgpu` device-loss tests (`test_webgpu_presenter_releases_every_handle_after_device_loss`, `test_webgpu_repeated_device_loss_releases_every_handle`) | PASS (2 tests) on D3D12 |
| `host\sdl3` device-loss tests (including `test_sdl3_webgpu_run_tracks_loss_across_repeated_generations`) | PASS (27 tests) |
| `kit/tools/test.ps1` and `kit/tools/validate_external_consumer.ps1` | PASS on the default WebGPU host; external package and source-copy consumer builds and smokes pass |
| `tools/build_examples.ps1` | PASS, all examples 01-23 compile through the default; `15_host_owned_sdl_gpu` gets no unused renderer define |
| Example smoke/run through `ui.run` | 01-09, 11-14, 16, 18, 19 both, 20-23 PASS with `--idle-validation-seconds=2`; 10/15/17 remain GUI-only (example 10 requires `--live-theme`, 15 owns its SDL_GPU loop, 17 is browser-only) |
| `tools/package.ps1 examples/01_hello -SmokeTest` | PASS; package contains `SDL3.dll`, `wgpu_native.dll`, licenses, `VCRUNTIME140.dll` prerequisite |
| `tools/build_native_release.ps1 -SDLLinkage Shared` | PASS, standard WebGPU package smoke passes |
| `tools/build_native_release.ps1 -SDLLinkage Shared -Renderer SDL_GPU` | PASS; no `wgpu_native.dll` and no wgpu manifest |
| Browser/WASM package and lifetime fixture builds inside `tools/test.ps1` | PASS |
| Clean consumer source archive `examples/01_hello` build + package smoke (`dev-2026-12`) | PASS; no `.git`/`.deps`, staged SDL3 + wgpu-native, package launch smoke passed |

Local macOS/Linux execution was unavailable; the CI matrix results are recorded
in the [hosted validation section](#hosted-ci-matrix) below.

## Discovered failures and migration backlog

Each item was encountered while running ordinary developer paths on this branch,
not by an intentionally broken fixture.

### Correctness and host parity

1. **WebGPU `--smoke` exited before worker results (fixed).** Example
   `03_async_list --smoke` failed with
   `async-list smoke stopped before the worker result was presented`: the
   hosted host returned after the first presented frame while the SDL_GPU host
   keeps a three-second smoke window. `host/sdl3/run.odin` now matches the
   three-second window and clamps the waiting deadline to it.
2. **`--idle-validation-seconds` and `--idle-proof-seconds` were SDL_GPU-only
   (fixed).** Package smoke tests and CI example runners use that bounded flag.
   On the WebGPU default it was ignored, leaving a window open until the
   packaging timeout. The hosted host now parses both spellings and clamps its
   idle wait.
3. **WebGPU smoke timeout had no event-wait deadline (fixed).** If a first frame
   never presented, an idle loop could block indefinitely instead of reaching
   the 15-second `.Smoke_Timeout` check. The wait is now clamped to the smoke
   deadline.
4. **Headless capture has no portable no-adapter environment switch (open).**
   `validate_capture.ps1` previously set `SDL_GPU_DRIVER=none`. WebGPU ignores
   that hint; the Windows no-driver check was removed from that script. On
   Linux, disabling only the Vulkan ICD was not enough: capture fell through to
   the default GL fallback and rendered through `WebGPU OpenGL, llvmpipe`, so
   the no-driver assertion failed on the first hosted run. The shell check now
   disables Mesa's EGL vendors as well (`__EGL_VENDOR_LIBRARY_FILENAMES=/dev/null`)
   in addition to the Vulkan ICD. A supported capture backend/no-adapter seam is
   needed for a cross-platform failure-path assertion.
5. **Visual inspector parity gap (open).** Example 05 documents the SDL_GPU
   visual inspector (`F9`, `--inspector`). The WebGPU host installs the shared
   diagnostics overlays (`F10` HUD, `F11` bounds, `F12` capture), not the full
   retained visual inspector. The example runs through the default, but its
   inspector teaching path is SDL_GPU-only until the inspector is hosted or the
   docs/example are scoped to diagnostics.

### Build and renderer selection

6. **`alicorn:ui` imports the WebGPU host, so Odin's `vendor:wgpu` package
   files remain a build dependency even for the SDL_GPU override (narrowed,
   open).** `-define:ALICORN_RENDERER=sdl_gpu` links no wgpu-native runtime
   (`test_sdl_gpu_without_wgpu_native.ps1` hides the shared runtime/import
   library and passes), and the SDL_GPU capture path now compiles out the WebGPU
   compositor so SDL_GPU capture builds no longer hit duplicate
   `rust_eh_personality` against static AccessKit. Odin still evaluates
   `vendor:wgpu`'s library-existence check because imports cannot be conditional
   in Odin. Restoring a totally vendor:wgpu-free SDL_GPU SDK build needs the
   renderer collection/file-path selection noted in
   `docs/research/breaking-defaults.md`.
7. **Direct SDL_GPU helper builds receive an unused `WGPU_SHARED` define
   (fixed).** `tools/build_examples.ps1` no longer passes a renderer define to
   `15_host_owned_sdl_gpu`, which owns its SDL_GPU host directly; an explicit
   `-Renderer SDL_GPU` build passes only the SDL_GPU define to the others.
8. **SDL_GPU-only validation examples/blocks still exist (expected, track).**
   `09_retained_motion --motion-validation` uses `native/sdl_gpu` directly and
   `15_host_owned_sdl_gpu` is explicitly an SDL_GPU host-owned presentation
   lesson. They build and run through the override; WebGPU equivalents for the
   motion-validation script should be added before SDL_GPU removal. The
   example 09 binary also carries the default WebGPU `ui.run` path because it
   imports `alicorn:ui`.

### Packaging and consumer distribution

9. **Standard Windows package failed on `wgpu_native.dll`'s
   `VCRUNTIME140.dll` import (fixed).** `package_app.ps1` now records
   `VCRUNTIME140.dll` as a runtime prerequisite when it bundles the shared
   wgpu-native runtime, so existing package metadata without a
   `runtimePrerequisites` array still packages. Explicit metadata declarations
   remain supported.
10. **Example 16's explicit `runtimePrerequisites` would be rejected when the
    same metadata is packaged with the SDL_GPU override (open).** The packager
    rejects an unused declared prerequisite; conditional metadata or a
    renderer-aware validation rule is needed before using that metadata with
    `-Renderer SDL_GPU`.
11. **Consumer distribution workflow did not install wgpu-native on macOS or
    Linux (fixed on branch).** A clean extracted archive's default `build.sh`
    needs the pinned library in the Odin SDK. The workflow now runs the setup
    scripts on both runners and labels the Linux launch profile as WebGPU. Local
    Windows PowerShell 5.1 `test_package_windows.ps1` also hit an unrelated
    `Get-FileHash` provider failure under its synthetic `SystemRoot`; the
    hosted Windows foundation job is the verification environment.
12. **Standard package paths now need the wgpu-native licenses/provenance for
    every package, not only Example 16 (implemented).** Windows `package.ps1`
    and `build_native_release.ps1`, macOS `package.sh` /
    `build_native_release.sh`, and the macOS Python packager receive the
    wgpu-native artifact and both notices automatically. Direct callers of
    `package_app.ps1` / `package_macos.py` for an already-built WebGPU binary
    must pass the wgpu inputs explicitly (documented in `docs/packaging.md`).

### Documentation gaps discovered

13. **Getting Started and consumer docs assumed SDL_GPU was the default and
    wgpu-native optional.** Updated to make the pinned wgpu-native install a
    standard prerequisite on macOS/Linux (Windows Odin ships it), document the
    shared runtime staging, and describe the explicit SDL_GPU override.
14. **Capture docs required `capture_webgpu.use()` and described SDL_GPU as the
    default.** Updated; the old package remains a no-op shim and the SDL_GPU
    opt-out package is documented for parity comparisons.
15. **Development, packaging, migration, architecture decision, reference,
    hosted-runtime, and example READMEs contained SDL_GPU-default statements.**
    Updated; historical research/validation records remain as dated evidence.
16. **Windows/Unix helper docs and `test_consumer_distribution.py`'s pinned
    wgpu hash check** were tied to `app_tools.ps1`; runtime pinning moved to
    `common.ps1` and the check was updated accordingly.

### Reduced consumer archive and downstream consumers

17. **The reduced consumer archive broke every clean consumer build (fixed).**
    `tools/package_consumer_source.py` excludes `*_test.odin` sources, but
    production `host/sdl3/run.odin` calls helper procedures and no-op stubs
    living in `host/sdl3/run_device_removal_test.odin`. That was harmless while
    `alicorn:ui` linked only the SDL_GPU host; once the default `ui.run` imported
    `host/sdl3`, the clean archive failed to compile on Windows, macOS and Linux
    with undeclared `sdl3_webgpu_run_test_trace*` /
    `sdl3_webgpu_run_d3d12_removal_requested` names. The file is now production
    source at `host/sdl3/run_device_removal.odin` (default no-op stubs plus the
    opt-in validation define), and a locally generated clean archive builds
    `examples/01_hello` with staged SDL3 and wgpu-native runtimes. Backlog: add
    an archive/compile check that catches mixed production support files under
    test-like names (still open); update the historical validation docs that
    cite the old filename if they are ever refreshed. Master's device-loss
    changes added `host/sdl3/run_device_removal_windows.odin` and
    `run_device_removal_other.odin` under production names, which the consumer
    archive includes automatically.
18. **The reduced consumer archive omitted the wgpu-native license notices
    (fixed).** After the clean Windows consumer compiled and packaged far enough,
    `tools/package.ps1` failed resolving
    `dependencies/licenses/wgpu-native-v29.0.1.1/LICENSE-APACHE.txt` and
    `LICENSE-MIT.txt`; those files were not in `CONSUMER_FILES`. Both notices
    are now included in the archive and asserted by
    `tools/test_consumer_distribution.py`. Standard package paths on every
    platform depend on them because every standard package now bundles or
    statically links wgpu-native.
19. **AliKit's locked native test harness predates the shared WebGPU runtime
    (closed for the integrated Kit).** Master integrated AliKit into `kit/`
    with one `alicorn` collection, and this stabilization updates
    `kit/tools/test.ps1`, `kit/tools/test.sh` and
    `kit/tools/validate_external_consumer.ps1` to pass `-define:WGPU_SHARED=true`
    and stage `wgpu_native.dll` beside native test/example executables. The
    integrated `kit/tools/test.ps1` suite and the external package/source-copy
    consumer smoke both pass on the default WebGPU Host. Any separate upstream
    `alicorn-kit` checkout pin remains a downstream cleanup, now superseded by
    the in-repo `kit/` tree.
20. **Scratchpad's old WebGPU work branch and renderer note are stale (open
    consumer cleanup).** Local `scratchpad` branch
    `codex/issue-211-webgpu-frontend` still uses the removed callback-heavy
    `gui.UI_Host_Services` / `webgpu.run(... on_initialize=...)` shape and does
    not compile against current `ui`; `docs/frontends/alicorn/WEBGPU-RENDERER.md`
    still describes that obsolete split. `scratchpad` `origin/main` (`6c78d62`,
    lock `4cc0fcd`) already uses the `ui.Program` API through
    `webgpu.run(app, scratchpad_program(app), ...)`: with the candidate root
    override it builds unchanged, its Go/type/bridge suites pass, and its
    native restart smoke passes on WebGPU D3D12 with
    `publication_rendered`, `wake_observed`, `ordered_shutdown` and
    "session_restore" all true for both clean and recovery legs. The stale branch
    and renderer note should be retired or rewritten, and Scratchpad's lock/pin
    advanced to this branch. Revalidated on 2026-12-29 against `origin/main`
    `5438b83` and the integrated branch: build and all suites pass unchanged
    except the pre-existing frontend failure in item 21; the candidate-root
    override still works without edits.
21. **Scratchpad frontend suite has one pre-existing failure (open, not caused
    by the flip).** On the integrated branch 329 of 330 frontend tests pass;
    `main.test_deleting_the_focused_workspace_row_moves_focus_to_its_folder`
    fails with `notes/one.md should be listed` and fails identically when the
    same test is compiled against base `4cc0fcd`. Scratchpad also requires the
    `dev-2026-12` Odin baseline; the older local `dev-2026-11` compiler fails
    its `core:os` test calls before this failure is reached.
22. **macOS WebGPU package smoke overrode the bounded idle arguments and hung
    for 30 seconds (fixed).** `build_native_release.sh` forced
    `--smoke --timings` onto every WebGPU package smoke, but the WebGPU host
    does not parse `--smoke` from the command line: applications opt into it by
    passing `smoke=true` to `ui.run`. Apps such as `01_hello` and external
    consumers therefore opened a normal window with no exit deadline and the
    macOS packager timed out after 30 seconds (the Windows packager used its
    bounded default, so this appeared only on macOS). The packager now keeps
    metadata smoke arguments or its bounded `--idle-validation-seconds=2`
    default and appends `--timings` only when `webgpu-first-present` workload
    evidence is required. `tools/webgpu-macos.yml` also passes `--sdl-gpu` for
    its explicitly named SDL_GPU Hello reference package step instead of
    silently exercising the new default under that directory name.
23. **Example 16's portable package metadata hard-coded a Windows-only backend
    (fixed).** Once the macOS packager honored metadata `smokeArguments`, the
    static-wgpu example 16 bundle ran `--smoke --backend=d3d12` on macOS and
    aborted selecting an unavailable backend. `examples/16_native_webgpu_ui/package.json`
    now passes only `--smoke`; the host's platform backend policy selects D3D12
    on Windows and Metal on macOS, while validation scripts that explicitly test
    D3D12/Vulkan still pass those CLI flags themselves.
24. **SDL_GPU override capture builds failed at link with duplicate
    `rust_eh_personality` (fixed).** `testui/capture` imported `vendor:wgpu`
    unconditionally, so `-Renderer SDL_GPU -Capture` linked static wgpu-native
    against static AccessKit without the shared wgpu runtime. The capture package
    now selects its renderer at compile time from `ALICORN_RENDERER`: the WebGPU
    compositor is compiled out of SDL_GPU builds and the SDL_GPU offscreen path
    is the default. `tools/test_sdl_gpu_without_wgpu_native.ps1` builds and runs
    the SDL_GPU capture app while the shared wgpu runtime/import library is
    hidden; default WebGPU capture is unchanged (0 of 243,000 pixels differ
    against SDL_GPU).
25. **Repeated D3D12 device-loss abort investigated; host fixed, external
    library blocker remains.** [issue-337-device-loss.md](issue-337-device-loss.md)
    records the four-library matrix and handle counts: shipped v29.0.1.1 aborts
    at the first real `ID3D12Device5::RemoveDevice`, the checked-in patches abort
    at the second, and wgpu-native#650 without the host change crashes at the
    third. With #650 and the host fix, ten real D3D12 removals recover in one
    process without memory growth. In-repo changes: the renderer releases every
    GPU handle after a loss instead of abandoning them; a loss callback carries
    its device generation so a late report cannot condemn the replacement;
    failed recovery returns `.Device_Lost` after `on_stop`; validation builds
    report surviving handles. Loop regression coverage was added in
    `renderer/webgpu/device_loss_test.odin`, `host/sdl3/device_loss_test.odin`,
    and `tools/validate_webgpu_device_loss_loop.ps1` (10/10 simulated losses
    recovered, zero leaked counters). The shipped v29.0.1.1 library was also
    rechecked locally on 2026-12-29: its first real D3D12 removal aborts in
    `wgpuQueueSubmit` (`src/lib.rs:605:5`, "Parent device is lost") after a
    `Destroyed` loss callback. Alicorn cannot prevent the shipped or patched
    library's own abort; the real repeated D3D12 loss gate waits on a
    wgpu-native release containing #650.

## Reconciliation with master (2026-12-29)

Master advanced after the original flip record and was merged into the branch
(through the Wave 2, #164, Kit and device-loss commits, to `50ab6bdd`).

- **Resolved by master's advance:** Wave 2 native host parity (menus, integrated
  titlebar, secondary windows, tab detach, diagnostics, simulated device-loss
  recovery); #313 accessibility arena and trace-format fixes plus the host
  temp-allocator audit; #164 `ui.canvas` described drawing; the reliability
  merge (wall-clock presentation-retirement diagnostics, D3D12 resize
  coalescing, startup attribution); #292 footprint/startup instrumentation and
  wgpu backend/descriptor limits; Kit consolidation into `kit/` with one
  `alicorn` collection (no separate AliKit checkout, pin or bootstrap); the
  build contract (`--print-config`); and the #337 device-loss handle-release and
  device-generation fixes.
- **Backlog status:** closed items 1–3, 7, 9, 11–16, 18, 19 (in-repo Kit), and
  22–25 (24–25 added by stabilization). Narrowed/partly open: item 6 (SDL_GPU
  capture links no WebGPU compositor; `alicorn:ui` still requires Odin's
  `vendor:wgpu` package files) and item 17 (production source is archived under
  its production name; the optional mixed-name archive check remains). Remaining
  open: item 4 (portable no-adapter capture seam), item 5 (full visual inspector
  parity; shared diagnostics overlays are at parity), item 8 (SDL_GPU-only
  motion-validation examples), item 10 (renderer-aware packaging prerequisite
  metadata), items 20–21 (Scratchpad stale branch/pin and one pre-existing
  frontend failure), and the external wgpu-native #650 requirement in item 25.

## Consumer checks

Validation was run on Windows x64 with the pinned `dev-2026-12` Odin SDK and the
branch checkout supplied as the candidate Alicorn source; consumer repositories
were tested from temporary copies/archives so their dirty worktrees were not
disturbed.

- **Scratchpad** (`origin/main` `5438b83`, lock Alicorn `4cc0fcd`): build PASS
  unchanged against the integrated branch with the candidate-root override;
  `go test` passes all Go packages and the Caliber bridge suite; the Odin type
  check and bridge tests pass (13/13); the frontend suite runs 330 tests with
  329 passing and reproduces the same pre-existing
  `main.test_deleting_the_focused_workspace_row_moves_focus_to_its_folder`
  failure (`notes/one.md should be listed`). No new integration failures.
  The older local `codex/issue-211-webgpu-frontend` branch is stale and does
  not compile against the Program API.
- **AliKit / integrated Kit** (`c73dd49` sources in `kit/`): `kit/tools/test.ps1`
  PASS with the updated shared-wgpu harness; `kit/tools/validate_external_consumer.ps1`
  PASS for the package-import and source-copy consumers on WebGPU D3D12 (smoke
  exit 0, idle true).
- **Clean consumer distribution archive** (generated locally from branch
  `a0ceeb6`): `examples/01_hello` builds from an extracted archive with no
  `.git` or `.deps` cache, staging `SDL3.dll` and `wgpu_native.dll`, and
  `tools/package.ps1 ... -SmokeTest -OdinArgs @('-o:speed')` verifies the
  package and passes its empty-directory launch smoke.

## Hosted CI matrix

The matrix was run on commit `030286e` through PR
[#337](https://github.com/Carnival-Science/Alicorn/pull/337) (the pull-request
workflows use the branch head directly) and on the immediately preceding branch
commits. Hosted macOS arm64 runners were intermittently unavailable: several
queued macOS jobs were cancelled with
`The job was not acquired by Runner of type hosted even after multiple attempts`
and were retried. That is a hosted-runner capacity limitation, not a test
failure; the rows below record the successful job evidence and the retry state.

| Workflow / job | Result | Evidence |
| --- | --- | --- |
| Alicorn foundation (Windows) | PASS | `030286e` PR #337 (run 52382592358): `headless`, `issue248-effects-d3d12`, `issue248-shader-artifacts` |
| Alicorn foundation (macOS) — headless | PASS | `030286e` PR #337 (run 52382592415): `headless` |
| Alicorn foundation (macOS) — issue248-effects-metal | PASS with runner retry | `28b935f` push run 52372366083 passed both `headless` and `issue248-effects-metal`; the PR rerun was cancelled by runner capacity after the headless job passed |
| Native packaging | PASS | `030286e` PR #337 (run 52382592435): `windows-static-sdl` and `macos-sdl` (static/shared WebGPU Hello packages and static-wgpu Example 16 audit + smoke) |
| Icon asset reproducibility | PASS | `030286e` PR #337 (run 52382592524) |
| WebGPU feasibility (browser) | PASS | `030286e` PR #337 (run 52382592400): `chromium-headless` |
| WebGPU feasibility (Linux) | PASS | `030286e` PR #337 (run 52382592472): `linux-x64-lavapipe` (including no-GPU capture check), `issue248-webgpu-native`, `issue248-effects-vulkan` |
| WebGPU feasibility (macOS arm64) | PASS | `030286e` PR #337 (run 52382592506): `macos-arm64-metal` (SDL_GPU Hello reference package, Metal readback/resize, hosted two-window, titlebar drag) |
| Consumer source distribution — archive, Linux, Windows | PASS | `030286e` PR #337 (run 52382592397): reproducible archive check, Linux external consumer build/footprint launch, Windows external consumer build/check/test/package smoke |
| Consumer source distribution — macOS external consumer | PASS with runner retry | `030286e` PR #337 (run 52382592397, attempt 3): clean archive build, check, package, and empty-directory smoke |
| Overflow M5b platform acceptance | PASS | `a0ceeb6` run 52364824767: `native (ubuntu-26.04)` and `native (macos-latest)` |

## Final integration and merge (2026-12-30)

The founder-approved integration slice fixed the three failures on
`def7d161` and merged the branch to `master`; the detailed evidence is in the
[final integration record](../validation/issue-337-webgpu-default-integration-2026-12-30.md).

- **macOS relocatable dylib (overlay v2).** The published overlay-v1
  `libwgpu_native.dylib` recorded its CI build-tree path as `LC_ID_DYLIB`, so
  macOS consumers failed outside that path. `tools/wgpu_native_macos.sh` now
  normalizes the install name to `@rpath/libwgpu_native.dylib`, removes build-root
  `LC_RPATH`s, fails fast on non-standard `LC_RPATH` or absolute dependencies,
  and re-signs ad-hoc after `install_name_tool`; the builder, macOS setup script
  and distribution workflow all audit it. New release
  `wgpu-native-overlay-v2` was published through the existing workflow while
  preserving overlay-v1; all manifest pins were updated to v2.
- **Manifest-driven package license audits.** Windows and macOS packaging no
  longer hard-code two wgpu-native notices. `tools/wgpu_native_license_audit.py`
  applies the manifest's capability gate and checks the package's declared
  notices, hashes and supplier/variant against the selected manifest entry
  (`licenses[]` references): four notices for the overlay, still exactly two
  when the gate selects an official release.
- **Master integration.** Master commits `97203df4` and `a041c64d` were merged
  preserving the WebGPU default; the new shadow/motion capture tests were
  adapted to the branch's default-WebGPU capture package
  (`capture.Render_WebGPU`), and the merged leaving-surface test uses
  `capture.draw`. No new changelog slice entry was added.
- **CI and local verification.** The fixed branch passed the complete hosted CI
  matrix (foundation Windows/macOS, native packaging Windows/macOS with the new
  notice audits, icon reproducibility, WebGPU browser/Linux/macOS, consumer
  source distribution, AliKit components) before the merge; master CI was
  verified after the merge. Locally the full `tools/test.ps1` suite,
  `tools/validate_capture.ps1` (0 of 243,000 pixels differ),
  `tools/test_sdl_gpu_without_wgpu_native.ps1` (SDL_GPU override still builds and
  smokes without wgpu-native), package smoke and an overlay-v2 Windows
  detached-path load passed.
- **Remaining founder items:** physical platform acceptance sessions (macOS,
  Linux, Windows mixed DPI) and clean-machine install, real OS/driver device loss
  on physical hardware, a stabilization period with Scratchpad/Punks/Kit, then
  SDL_GPU removal in the founder's sequence. Overlay v2 supplies wgpu-native
  #650 (and #619), so the remaining device-loss gate is physical-hardware
  acceptance rather than waiting for an upstream release.

## Recommendation

The default is merged and viable for the stabilization period: all examples,
headless capture (including SDL_GPU override capture without wgpu-native), the
native/browser compile suites, the shared-Kit suite and external consumer, the
hosted CI matrix, and both package paths pass. Do not remove SDL_GPU until the
physical platform acceptance, real device-loss, and stabilization gates on
[the WebGPU status page](../webgpu-migration.md) are satisfied. Items 20–21
remain Scratchpad consumer cleanups outside this repository.
