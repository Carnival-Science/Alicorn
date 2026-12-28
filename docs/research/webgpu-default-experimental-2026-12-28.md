# Experimental WebGPU-default branch: discovered migration backlog

Status: experimental, not for merge. Branch `experimental/webgpu-default`, based
on `origin/master` at `4cc0fcd`. Date: 2026-12-28.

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
  `alicorn:testui/capture/sdl_gpu` package (`use()`).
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
| `tools/test.ps1` full foundation/native/WASM compile suite | PASS (runtime 802, native/sdl_gpu 195, ui 118, testui 229, gallery 24, host suites and WASM checks) |
| `tools/validate_capture.ps1` | PASS; default WebGPU capture, SDL_GPU opt-out parity: 0 of 243,000 pixels differ |
| `tools/test_sdl_gpu_without_wgpu_native.ps1 -BuildOnly` | PASS for explicit SDL_GPU override; negative control default WebGPU fails without shared wgpu-native |
| `tools/build_examples.ps1` | PASS, all examples 01–22 compile through the default |
| Example smoke/run through `ui.run` | 01, 02, 03 (`--smoke`), 04, 05, 06, 07, 08 (`--smoke`), 09, 11–14, 16 (`--smoke`), 18, 19 both, 20–22 PASS; 10/15/17/21 are GUI-only as before |
| `tools/package.ps1 examples/01_hello -SmokeTest` | PASS; package contains `SDL3.dll`, `wgpu_native.dll`, licenses, `VCRUNTIME140.dll` prerequisite |
| `tools/build_native_release.ps1 -SDLLinkage Shared` | PASS, standard WebGPU package smoke passes |
| `tools/build_native_release.ps1 -SDLLinkage Shared -Renderer SDL_GPU` | PASS; no `wgpu_native.dll` and no wgpu manifest |
| Browser/WASM package and lifetime fixture builds inside `tools/test.ps1` | PASS |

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
4. **Windows headless capture cannot simulate a missing GPU adapter through
   environment (open).** `validate_capture.ps1` previously set
   `SDL_GPU_DRIVER=none`. WebGPU ignores that hint; the Windows no-driver check
   was removed from that script (Linux still uses a disabled Vulkan ICD). A
   supported capture backend/no-adapter seam or explicit SDL_GPU comparison
   binary is needed to restore that failure-path assertion on Windows.
5. **Visual inspector parity gap (open).** Example 05 documents the SDL_GPU
   visual inspector (`F9`, `--inspector`). The WebGPU host installs the shared
   diagnostics overlays (`F10` HUD, `F11` bounds, `F12` capture), not the full
   retained visual inspector. The example runs through the default, but its
   inspector teaching path is SDL_GPU-only until the inspector is hosted or the
   docs/example are scoped to diagnostics.

### Build and renderer selection

6. **`alicorn:ui` imports the WebGPU host, so Odin's `vendor:wgpu` package
   files remain a build dependency even for the SDL_GPU override (open).**
   `-define:ALICORN_RENDERER=sdl_gpu` links no wgpu-native runtime
   (`test_sdl_gpu_without_wgpu_native.ps1` hides the shared runtime/import
   library and passes), but Odin evaluates `vendor:wgpu`'s library-existence
   check because imports cannot be conditional in Odin. Restoring a totally
   vendor:wgpu-free SDL_GPU SDK build needs the renderer collection/file-path
   selection noted in `docs/research/breaking-defaults.md`.
7. **Direct SDL_GPU helper builds receive an unused `WGPU_SHARED` define
   (cosmetic).** `tools/build_examples.ps1` now passes the default WebGPU shared
   define to every example; `15_host_owned_sdl_gpu` emits an unused-define
   warning. No build failure, but example-specific renderer selection or
   warning suppression is desirable.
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
    Linux (fixed on branch, CI to verify).** A clean extracted archive's
    default `build.sh` needs the pinned library in the Odin SDK. The workflow now
    runs the setup scripts on both runners and labels the Linux launch profile
    as WebGPU. Local Windows PowerShell 5.1 `test_package_windows.ps1` also hit
    an unrelated `Get-FileHash` provider failure under its synthetic
    `SystemRoot`; re-run on CI verifies that environment.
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

## Consumer checks

- **Scratchpad** (pinned to current branch through a candidate root/lock as
  required for testing): `FILLED_AFTER_CONSUMER_RUN`.
- **AliKit** (pinned to current branch): `FILLED_AFTER_CONSUMER_RUN`.

## Hosted CI matrix

`FILLED_AFTER_CI_RUN`

## Recommendation

The experimental default is viable for continued dogfooding: all examples,
headless capture, the native/browser compile suites, and both package paths work
locally. Before merging to `master`, resolve items 4–6 and 10, add WebGPU
equivalents for the remaining SDL_GPU validation scripts, and complete the
existing physical desktop/clean-machine gates on
[the WebGPU status page](../webgpu-migration.md).
