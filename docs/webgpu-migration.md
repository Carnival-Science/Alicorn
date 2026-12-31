# WebGPU: status, testing and migration

Alicorn is moving to one renderer. WebGPU draws every browser application and,
on `master`, is the default native renderer for `ui.run` and headless
`testui/capture`. SDL_GPU remains available for comparison and rollback through
an explicit development override. SDL3 is not going away: it stays the native
window, input and platform layer.

The experimental default flip merged into `master` on 2026-12-30 through
[PR #337](https://github.com/Carnival-Science/Alicorn/pull/337) after the full
CI matrix passed. The founder's remaining sequence is physical platform
acceptance, real device loss, a stabilization period, and then SDL_GPU removal.

| Release | Native default | What happens |
| --- | --- | --- |
| v0.2.5 | SDL_GPU | Last planned SDL_GPU-default release. Test WebGPU in real applications. |
| v0.3.0 development and release candidates | WebGPU | SDL_GPU stays available for comparison and rollback. |
| v0.3.0 | WebGPU only | SDL_GPU, its shaders and its selection switches are removed. |

The [experimental default flip](research/webgpu-default-experimental-2026-12-28.md)
keeps SDL_GPU behind explicit switches so the two hosts can still be compared;
its discovered migration backlog is recorded there. The
[final integration record](validation/issue-337-webgpu-default-integration-2026-12-30.md)
records the macOS dylib relocatability fix and manifest-driven package notice
audits, together with the overlay v2 publication and the merge results. The
[#337 device-loss record](research/issue-337-device-loss.md) records the repeated
D3D12 device-loss investigation: the host now releases every GPU handle after a
loss and matches late loss callbacks to device generations, surviving ten real
D3D12 removals with wgpu-native #650. The distributed overlay now contains #650
(and optional #619 memory hints); upstream v29.0.1.1 itself still aborts until
an official release contains #650.

## Try WebGPU

**Browser.** Nothing to change. `ui.run` uses WebGPU on `js_wasm32`. Start from
[Portable Lifetime](../examples/21_portable_lifetime/README.md).

**Native.** Nothing to change in application code. Native `ui.run` now calls the
shared SDL3/WebGPU host; `ui/webgpu.run` remains as a compatibility alias for
existing imports:

```odin
import "alicorn:ui"

ui.run(&app, render, title="My application", width=720, height=480)
```

Build helpers use the WebGPU host by default and link the shared wgpu-native
library. Native WebGPU builds resolve it automatically from
`dependencies/wgpu-native-dist.json`: an official release when the manifest
capability gate says it contains the required fixes, otherwise the pinned
Alicorn overlay verified by archive and binary SHA-256 and staged into Odin's
`vendor/wgpu/lib` path. The verified package is cached under `.deps/wgpu-native`
(or `ALICORN_CACHE_DIR/wgpu-native`) so offline rebuilds work; no Rust, Cargo or
LLVM is needed. On Apple Silicon or Linux x64 you can also install/verify the
same pin explicitly with `tools/setup_macos_wgpu_native.sh` or
`tools/setup_linux_wgpu_native.sh` and the absolute Odin root. Versions, hashes,
provenance and the complete notice files are in `--print-config`, packaging
manifests and the [toolchain record](../dependencies/webgpu-toolchain.md).
`--webgpu` / `-WebGPU` remain accepted compatibility spellings.

**SDL_GPU override.** Select the reference host explicitly with
`-define:ALICORN_RENDERER=sdl_gpu`, `--renderer=sdl-gpu` / `--sdl-gpu` on the
shell build helpers, or `-Renderer SDL_GPU` in PowerShell. A program can also
call `ui.run_sdl_gpu` explicitly. Headless capture draws with WebGPU by default;
import `alicorn:testui/capture/sdl_gpu` and call `use()` to compare against
SDL_GPU. `capture_webgpu.use()` is a deprecated no-op. An explicit SDL_GPU
override build selects the SDL_GPU offscreen capture path by default and needs
no WebGPU compositor or wgpu-native runtime.

[Timeline Lab](../examples/19_timeline_lab/README.md) runs the same application on
either renderer; WebGPU is the default and `--renderer=sdl_gpu` selects
SDL_GPU.

Native WebGPU instances use bounded defaults automatically: only the platform
primary backend is initialized (Windows D3D12 with a lazy Vulkan fallback,
macOS Metal, Linux Vulkan with a lazy GL fallback), and device creation
requests `maxNonSamplerBindings = 16_384` instead of wgpu-native's 1,000,000
D3D12 descriptor heap. Embedders can pass `Hosted_Runtime_Config.webgpu_memory`
or `ui.run(..., webgpu_memory=...)` / `webgpu.run(..., webgpu_memory=...)` with `alicorn.WebGPU_Memory_Config`
fields (`backend_policy`, `max_bindings`, `memory_preference`); diagnostics can
override the policy with
`--backend=d3d12|vulkan|metal|gl`, `--wgpu-backend-policy=default|all|...`,
`--wgpu-max-bindings=N`, or `--wgpu-power-pref=low|high|none`. See the
[#292 P1 validation record](validation/issue-292-wgpu-limits-2026-12-08.md)
for measurements, stress results, and why D3D12 still enumerates the unused
integrated GPU. The [Windows reliability matrix](validation/webgpu-reliability-windows-2026-12-27.md)
adds the disk-pressure startup measurements, the adapter-filtering limits of
the stock C API and mitigation options.

**Report what you find** on [#211](https://github.com/Carnival-Science/Alicorn/issues/211)
for native applications or [#210](https://github.com/Carnival-Science/Alicorn/issues/210)
for browsers. Include the Alicorn revision, operating system, GPU, display scale,
and whether the same build behaves differently with SDL_GPU. `F12` writes a
diagnostic capture that names the adapter.

## Reliability

The [Windows reliability matrix](validation/webgpu-reliability-windows-2026-12-27.md)
on the RTX 2080 SUPER and AMD iGPU pair covers fresh launch/shutdown, live
resize, minimize/restore, secondary windows, DPI transitions, device recreation
and disk-pressure startup on both D3D12 and Vulkan. The two previously
unexplained results are fixed: the DPI fixture's retirement timeout counted poll
iterations instead of wall time (the host path was healthy), and D3D12 live
resize queued duplicate same-geometry frames before swapchain reconfiguration
(DWM/DXGI then held the reconfigure). The
[Vulkan live-resize memory follow-up](validation/issue-292-vulkan-resize-2026-12-29.md)
shows the Vulkan process GPU-dedicated counter growth is a Windows counter
overcount after swapchain replacement (NVML driver total flat); the two Vulkan
frames over 16.7 ms are configure synchronization, and private growth during
the drag is a backend-neutral fixture temporary-arena cost that stops at settle.
Startup still probes every DXGI adapter through `D3D12CreateDevice`; that stall
is disk-bound and needs a wgpu-native filter (mitigations and measurements are
in the record).

## What native WebGPU still lacks

- **Accepted hardware coverage.** See the gates below.

## Accessibility preferences are at parity

Both renderers consume the same native detection in `host/sdl3/appearance`.
The SDL_GPU host keeps its established `native_appearance_*` names as thin
aliases over that package; the hosted SDL3/WebGPU host initializes the same
monitor, merges its initial snapshot into `Hosted_Runtime_Config.appearance`,
drains pending notifications on its wake/event safe points, and reports changes
through `hosted_runtime_set_appearance`. Light/dark still comes from SDL's
system theme.

- **Windows:** increased contrast, reduced motion, reduced transparency and the
  `UISettings` text scale, with the same WinRT and message notifications.
- **macOS:** increased contrast, reduced motion, reduced transparency and
  non-color cues from `NSWorkspace`; no general text scale (recorded honestly).
- **Linux:** light/dark only when SDL's desktop theme reports it; no native
  contrast/motion/transparency/non-color/text-size monitor yet.

The [#310 record](research/issue-310-host-appearance.md) has the preference
table and its follow-up parity note. `tools/validate_appearance_parity.ps1`
toggled Windows high contrast while example 16 ran on both real-GPU paths: both
reported the same preference states, changed their analytic material bevel from
0.75 to 1.5, and recomputed the increased-contrast theme text colour.

## Gates

**WebGPU default acceptance** ([#211](https://github.com/Carnival-Science/Alicorn/issues/211)):
the default flip is merged to `master`. These are the remaining physical and
release gates on the accepted default:

- ~~Report the same appearance and accessibility preferences as SDL_GPU, from
  shared host code.~~ Done: both hosts consume `host/sdl3/appearance`.
- Keep [headless capture](../testui/capture/README.md) working: losing the ability
  to inspect an application without a window would be a regression. Its
  WebGPU drawing must match the SDL_GPU one on Windows, macOS and Linux.
- ~~Make capture follow the default renderer: the change that switches the default
  also removes the need for `capture_webgpu.use()`. Applications should not have
  to select a renderer to capture what their window shows.~~ Done on the
  experimental default branch: WebGPU is the capture default and
  `capture_webgpu.use()` is a no-op; `testui/capture/sdl_gpu` is the explicit
  comparison opt-out.
- **Remaining — physical platform acceptance.** Run the physical sessions for
  [macOS](validation/hardware-validation-macos.md),
  [Linux](validation/hardware-validation-linux.md) and
  [Windows mixed DPI](validation/hardware-validation-windows-highdpi.md), and
  install and launch a packaged application on a clean physical machine.
- **Remaining — real device loss.** Recover from a device loss caused by the
  operating system or driver on physical hardware, not only simulated or forced
  removals.
- **Remaining — stabilization period.** Use Scratchpad, Punks, and representative
  Kit components on the default WebGPU host for a sustained period.
- Freeze a final SDL_GPU and WebGPU baseline: pixels, CPU and GPU time, startup,
  memory, binary size and idle work. It is much harder to reproduce once SDL_GPU
  is gone. Use the [#168 measurements](research/issue-168-native-presentation.md#metal-follow-up)
  as a reference. [#211](https://github.com/Carnival-Science/Alicorn/issues/211) and
  [#292](https://github.com/Carnival-Science/Alicorn/issues/292) own the
  performance and footprint parts.

**Before SDL_GPU is removed** ([#212](https://github.com/Carnival-Science/Alicorn/issues/212)):
removal follows the founder's sequence after the default merge — physical
platform acceptance, real device loss, and the stabilization period first:

- Wave 2 host parity is recorded in the
  [2026-12-28 Windows validation record](validation/wave2-host-parity-2026-12-28.md):
  native menus, Windows integrated titlebar, secondary-window lifecycle,
  tab detach/reattach/cancel, accessibility tree isolation, diagnostics and
  simulated device-loss recovery pass on D3D12 and Vulkan. Physical macOS
  `Content_Title_Bar`/tab-detach and physical Linux host validation remain open;
  that record tracks them as residual rather than claiming them.
- WebGPU has been the default through a stabilization period with no unresolved
  renderer regression.
- Examples and consumers have moved, and useful SDL_GPU tests have WebGPU
  equivalents.
- Shared host code no longer lives under `native/sdl_gpu`.
- `testui/capture` no longer imports the SDL_GPU renderer. The cross-renderer
  pixel comparison runs until then; its last reference images are kept as
  regression fixtures that the WebGPU drawing is checked against.

## Phases

| Phase | State | Tracked in |
| --- | --- | --- |
| 0. Feasibility | Done on Windows and Chromium, with hosted macOS and Linux runs | [Feasibility matrix](validation/webgpu-feasibility-ci-crossplatform-2026-11-19.md) |
| 1. Separate renderer from host | Done | [Presenter contract](hosted-runtime.md) |
| 2. Core paint parity | Done for the supported paint subset | [Workload matrix](validation/webgpu-vs-sdlgpu-workload-matrix-windows-2026-11-19.md) |
| 3. GPU lifetime and recovery | Done, except a real driver or OS device loss | [Induced removal](validation/webgpu-native-backend-removal-windows-2026-11-19.md) |
| 4. Desktop acceptance | WebGPU is the merged native default on `master`; physical platform acceptance, real device loss and stabilization remain | [#211](https://github.com/Carnival-Science/Alicorn/issues/211) |
| 5. Remove SDL_GPU | Not started; follows physical acceptance, real device loss and stabilization | [#212](https://github.com/Carnival-Science/Alicorn/issues/212) |
| 6. Browser maturity | In progress: other engines, physical input methods, clipboard prompts, screen readers | [#210](https://github.com/Carnival-Science/Alicorn/issues/210) |
| 7. Release readiness | In progress | v0.3.0, together with [correctness by default](research/correctness-by-default.md#acceptance-for-v030) |

## Rules the renderer must keep

- **Retained work stays retained.** Unchanged content rebuilds no geometry,
  uploads no glyphs and allocates no GPU resources. Moving text does not rebuild
  its mesh. An atlas page counts as uploaded only after the queue submission.
- **Paint order is a contract.** Batching never reorders primitives that overlap.
- **The host owns the surface.** The renderer uses a device, queue, pass and
  target view it is given. It never takes over the loop or the submission. One
  renderer instance belongs to one Runtime and is destroyed before it.
- **One implementation.** Native and browser share `renderer/cpu`,
  `renderer/webgpu` and the WGSL. Platform code covers surface setup, callbacks,
  scheduling, input and accessibility only.
- **No public GPU canvas.** Retained geometry is cached inside the renderer and
  rebuilt from CPU data after a device loss.
- **Call evidence what it is.** Destroying a device on purpose, or forcing its
  removal in a test, is not a driver failure. Hosted and software adapters are not
  physical hardware.

The [decision log](webgpu-architecture-decisions.md) explains why.

## Evidence

- [WebGPU-default final integration and merge](validation/issue-337-webgpu-default-integration-2026-12-30.md)
  — macOS dylib relocatability, overlay v2, manifest-driven license audits, CI
  matrix, and the `master` merge.
- [Experimental WebGPU-default branch: discovered backlog](research/webgpu-default-experimental-2026-12-28.md)
  – the default flip, per-example and consumer results, and every migration gap
  found while validating it.
- [Windows reliability matrix](validation/webgpu-reliability-windows-2026-12-27.md)
  — reliability runner, stress matrix, root causes and residual risks.
- [PR #282 integration, Windows](validation/webgpu-integration-pr282-2026-12-08.md)
  — the current opt-in candidate, its smokes and open gaps.
- [Physical macOS retest](validation/webgpu-macos-occlusion-retest-2026-12-09.md)
  — occlusion, live resize and input on an Apple M1.
- [Windows live interaction and packages](validation/webgpu-windows-phase4-live-and-clean-2026-12-08.md).
- [Punks full-track playback](validation/punks-webgpu-full-track-windows-2026-12-07.md).
- The [validation index](validation/README.md#webgpu) lists the rest.

The slice-by-slice [migration journal](archive/webgpu-migration-journal.md)
(2026-11-15 to 2026-12-07) is archived. Its status lines describe the day they
were written.
