# WebGPU Windows reliability matrix — 2026-12-27

Reliability follow-up for the three unresolved P0 items in the WebGPU migration
tracker. The branch is based on `origin/master` `1db1088`; the stock Odin SDK
`wgpu_native.dll` v29.0.1.1 is used except for the explicitly harness-induced
removal probe, which uses a locally built validation DLL with the checked-in
device-loss patches.

## Environment and runner

- Windows 10 22H2 (build 19045), NVIDIA GeForce RTX 2080 SUPER (driver
  32.0.15.9597) and AMD Radeon(TM) Graphics (driver 31.0.24002.92), both at
  100 % scale; system disk WDC WD20EZBX (HDD).
- Odin `C:\odin\odin.exe` (`dev-2026-11-nightly:08539cd`), SDL 3.4.20.
- Runner: `tools/validate_webgpu_reliability.ps1`. One invocation builds the
  example 16 and DPI fixtures, runs the matrix on both backends, writes
  per-run logs, per-frame resize traces, per-scenario CSV/JSON/Markdown
  summaries, and exits nonzero if any scenario fails.

```powershell
.\tools\validate_webgpu_reliability.ps1 -Odin C:\odin\odin.exe `
  -RunName reliability-2026-12-27-final -ContinuousResizeSeconds 75
```

The contract-resize leg retries once only when the sole failure is SendInput
caption-drag acquisition while every resize/layout check passed; product
failures are not retried. The final run passed all 19 rows (both backends).
Archived summaries and
selected raw evidence are in
[`raw/webgpu-reliability-windows-2026-12-27/`](raw/webgpu-reliability-windows-2026-12-27/);
full logs and the two ~3.6 MB continuous-resize frame traces remain under the
git-ignored `out/webgpu-reliability/reliability-2026-12-27-final/`.

## Stress matrix results

| Scenario | D3D12 | Vulkan |
| --- | --- | --- |
| Launch + shutdown ×20 (fresh process, `--timings`, `--diagnostic-events`, process memory and IO sampling) | **20/20 PASS**; wall p50 619.9 / p95 892.8 ms; adapter enum p50 181.2 / p95 202.9 / max 269.6 ms; device create p50 46.2 / max 56.9 ms; first present p50 375.9 / p95 670.3 ms; peak working set p95 159.7 MB; process IO read/write p50 459.8 KB; stalls 0 | **20/20 PASS**; wall p50 605.0 / p95 780.2 ms; adapter enum p50 3.3 / max 24.4 ms; device create p50 33.4 / max 90.1 ms; first present p50 345.2 / p95 426.1 ms; peak working set p95 147.2 MB; process IO read/write p50 752.8 KB; stalls 0 |
| Continuous resize, 75 s real edge drag + 24-step contract drag | **PASS**; contract 17/17; 4,872 live frames / 4,810 geometry frames; geometry-to-present p50 3.07 / p95 3.96 / p99 8.02 / max 8.54 ms; over 16.7 ms: 0; over 33.3 ms: 0; configure p95 1.86 / max 6.72 ms; step failures 0; clean exit 0 | **PASS**; contract 17/17; 4,811 live frames / 4,805 geometry frames; geometry-to-present p50 5.75 / p95 10.33 / p99 14.22 / max 17.16 ms; over 16.7 ms: 2; over 33.3 ms: 0; configure p95 8.91 / max 15.34 ms; step failures 0; clean exit 0 |
| Minimize/restore ×20 idle and ×20 during retained motion | **PASS**; idle 20/20 iconic + restored, exit 0, 42 idle frames; motion 20/20, `motion_removal_smoke PASS`, 129 frames vs 152 baseline (no catch-up storm), 149 active ticks | **PASS**; idle 20/20, exit 0, 42 idle frames; motion 20/20, `motion_removal_smoke PASS`, 122 frames vs 153 baseline, 143 active ticks |
| Secondary window create/present/destroy ×20 + close child during primary resize | **PASS**; 20/20 present/destroy; child closed mid-resize while primary alive, primary exit 0, 39 resize frames | **PASS**; 20/20 present/destroy; child closed mid-resize while primary alive, primary exit 0, 39 resize frames |
| Synthetic `WM_DPICHANGED`/`WM_DISPLAYCHANGE` scale sweeps ×10 | **10/10 PASS**; 6 captures; retirement poll max 2 iterations / 4.09 ms, timeouts 0 | **10/10 PASS**; 6 captures; retirement poll max 2 iterations / 4.04 ms, timeouts 0 |
| Real display-scale change (system logical DPI override 96 → 120 → 96 while running) | **PASS**; observed monitor DPI `96x96 -> 120x120 -> 96x96`, window stayed alive, exit 0 | **PASS**; identical DPI transition and clean exit |
| Device recreation: simulated loss/recovery ×10 + retained motion across recovery | **10/10 PASS**; motion across recovery passed; wall p50 554 / p95 709 ms | **10/10 PASS**; motion across recovery passed; wall p50 540 / p95 619 ms |
| Induced D3D12 backend removal harness (`validate_wgpu_native_backend_removal.ps1`, patched validation DLL) | **PASS**; 8/8 cases including motion during removal and primary+child removal | not applicable (D3D12-only removal hook) |
| Chrome contract (`validate_native_webgpu_chrome.ps1 -NoScreenshots`) | **PASS**; 15 pass, 0 fail, 4 hands-on | **PASS**; 15 pass, 0 fail, 4 hands-on |
| Startup under disk saturation (5 launches while 4 concurrent unbuffered 512 MB copies saturate the system disk) | **5/5 PASS**; adapter enum p50 918.1 / max 935.2 ms vs warm 181.2 ms; first present p50 1660.8 ms vs warm 375.9 ms; wall p50 3109.6 / max 3639.8 ms vs warm 619.9 / 892.8 ms; peak working set 157–160 MB | **5/5 PASS**; adapter enum p50 3.7 ms vs warm 3.3 ms; first present p50 1149.5 ms vs warm 345.2 ms; wall p50 2697.2 / max 3179.2 ms vs warm 605.0 / 780.2 ms; peak working set 147 MB |

No launch run reported `in-flight presentation retirement timed out`, an
adapter/device request stall diagnostic, or a presentation failure. No
resize run reported a step failure or an unclean exit.

## 1. `in-flight presentation retirement timed out`

**Where the timeout lives and the retirement chain.** The message existed only
in `tests/fixtures/dpi_transition/main_windows.odin`. Production presentation
is nonblocking: `hosted_surface_presenter_step` submits the frame, calls
`QueueOnSubmittedWorkDone` (`AllowProcessEvents`), and returns the presentation
result; retirement advances later when the queue callback runs
`hosted_surface_presenter_queue_done` ->
`webgpu_renderer.WebGPU_Presenter_Complete_Submission` ->
`Compositor_Complete_Submission`, which advances `state.completed`.
`hosted_surface_presenter_has_in_flight` is
`WebGPU_Presenter_In_Flight` = `last_submitted - completed`. Callback delivery
requires both `wgpu.DevicePoll(device, false)` and
`wgpu.InstanceProcessEvents(instance)` on wgpu-native.

**Root cause.** The fixture loop treated poll iterations as milliseconds:

```odin
nodes += 1
if nodes*1_000_000 > deadline_ns { ... } // 2000 non-blocking polls, not 2 s
```

It never waited; 2,000 tight iterations of `DevicePoll(false)` +
`InstanceProcessEvents` finish in a small fraction of two seconds. On D3D12 a
cold first submission after a clean rebuild, especially with other validation
work using the GPU, can take longer than that short window before the queue
work-done callback fires, so the fixture declared retirement timed out while
the host path was still healthy. The production host loop never had this
iteration-count deadline: it polls with wall-clock bounded waits and drains with
blocking `DevicePoll(device, true)` during shutdown/device-loss recovery.

**Fix and diagnostics.**

- The fixture's `transition_poll_completions` now uses a real 2 s wall-clock
  deadline, yields 1 ms per pass, fails immediately if the presenter reports a
  failed completion/presentation/device loss, and prints the failing operation
  plus presenter diagnostics on timeout. The teardown loops report a
  `destroy` failure with the same diagnostics.
- Added read-only `WebGPU_Presenter_Diagnostics_Get` and
  `hosted_surface_presenter_diagnostics` (`generation`, `last_submitted`,
  `completed`, `in_flight`, `pending_completions`, `max_frames_in_flight`,
  `frame_pending`, `failed`, `prepared_valid`, `encode_pending`,
  `completion_failed`, `presentation_failed`, `device_lost`, visibility,
  configure count/last duration). These identify whether a timeout is waiting
  for a callback, rejected retirement, or device loss, and are covered by unit
  tests in `renderer/webgpu/presenter_test.odin` and
  `host/presentation/surface_presenter_test.odin`.
- Evidence: all 10 D3D12 and 10 Vulkan DPI sweeps passed; in every run
  retirement completed in at most 2 poll passes (max elapsed ≈ 4 ms including
  the 1 ms yield), timeouts 0. The fixture now prints the poll-retirement
  accounting (`poll_retire calls=... max_iterations=... timeouts=...`).

## 2. D3D12 resize P95 tail

**Attribution.** The #211/#229 trace now splits `adopt_ns` into
`resize_metrics_ns`, `resize_visibility_ns`, `resize_presenter_ns`,
`resize_configure_ns` and `resize_sync_chrome_ns` (and fixes a pre-existing
`configure_total=%d` struct-format bug in the trace). In pre-fix D3D12 runs the
tail was inside `wgpu.SurfaceConfigure`, not layout, description, encoding or
the chrome hook: one captured outlier had `geometry_to_present_ns=49.3 ms`,
`adopt_ns=47.54 ms`, `resize_configure_ns=47.48 ms`, while metrics/visibility
were 0.2–0.3 µs and chrome sync 0.05 ms. The earlier `0ba3c8f` record's
33.06 ms geometry-to-present p95 was the same class of D3D12 reconfigure stall.

**Cause.** `wgpu-hal` D3D12 `Surface::configure` calls
`device.wait_for_present_queue_idle()` (fence signal + infinite wait) and then
`IDXGISwapChain3::ResizeBuffers`, which waits for outstanding presents and DWM
to release swapchain buffers. The live-resize path produced several frames for
the same geometry per drag step: the SDL geometry event presented at the new
size, the resulting `WINDOW_EXPOSED` presented again ~1–11 ms later, and the
17 ms move timer presented the same geometry again (~110 fps into the default
3-buffer FIFO swapchain). The next reconfigure then blocked behind that
backlog for one to several vsync/DWM intervals. This is an external DWM/DXGI
synchronization cost, amplified by the host's duplicate-frame rate.

**Fix.** `host/sdl3/live_resize_host.odin` now coalesces same-geometry live
frames inside a 12 ms window while a modal move/resize is active. A geometry
change always presents immediately; the timer/expose still drives retained
motion at display cadence. The contract drag dropped from ~72 frames to 50
frames for 24 widths; over the 75 s continuous drag only 62 of 4,872 D3D12 live
frames were same-geometry follow-ups.

**Result.** Post-fix D3D12 continuous resize: 4,810 geometry frames, p50
3.07 ms, p95 3.96 ms, p99 8.02 ms, max 8.54 ms, zero frames over 16.7 ms and
zero over 33.3 ms; worst configure 6.72 ms. Baseline pre-fix D3D12 runs saw
7.9–49.3 ms geometry tails and configure spikes up to 47.5 ms. Vulkan improved
too: p95 10.33 ms, p99 14.22 ms, max 17.16 ms, 2 frames over 16.7 ms, none over
33.3 ms; its worst frame is a 15.34 ms configure (Vulkan's configure is slower
on this stack). Residual risk: `SurfaceConfigure` still synchronizes with
DWM/GPU; an external multi-vsync DWM stall can still delay one frame. Removing
that wait entirely would require a different present-mode/frame-latency policy
or a wgpu swapchain change, not a host-only change.

## 3. Intermittent startup stalls

**What runs at startup.** With `InstanceExtras.backends={DX12}`, wgpu-hal's
D3D12 `enumerate_adapters` calls `IDXGIFactory1::EnumAdapters1` for every DXGI
adapter, then `Adapter::expose` for each. `expose` calls `D3D12CreateDevice`
(and feature queries) on every adapter to read capabilities before `wgpu-core`
sorts/selects by `powerPreference`. On this dual-GPU machine that includes the
unused AMD Radeon iGPU and Microsoft Basic Render Driver. The request is
therefore `D3D12CreateDevice` on the unused iGPU even though only the RTX 2080
SUPER is selected; the AMD UMD loads `amdxc64.dll`, `amdihk64.dll` and
`amdenc64.dll` during that probe. Module polling during a disk-stressed D3D12
launch saw those modules first appear during the adapter request (~150–170 ms),
while `adapter_ready` landed around 830 ms.

**Warm vs saturated disk.** With four concurrent unbuffered 512 MB file copies
saturating the system HDD, the final reliability run measured:

| Phase (p50) | D3D12 warm | D3D12 disk-saturated | Vulkan warm | Vulkan disk-saturated |
| --- | ---: | ---: | ---: | ---: |
| Adapter enumeration | 181.2 ms | **918.1 ms** (max 935.2) | 3.3 ms | 3.7 ms (max 3.8) |
| Device creation | 46.2 ms | 54.9 ms | 33.4 ms | 35–41 ms |
| First present | 375.9 ms | 1660.8 ms | 345.2 ms | 1149.5 ms |
| Process wall | 619.9 ms | 3109.6 ms (max 3639.8) | 605.0 ms | 2697.2 ms (max 3179.2) |

Peak working set stayed flat (D3D12 157–160 MB, Vulkan 147 MB). The process'
own IO read stayed ~456 KB because the AMD driver pages were already in the OS
cache on this machine; the stall is disk/page-in and driver-initialization
bound, not GPU-reset bound (no device-lost/removal callback, no reset, and
`adapter_ready` advances with the D3D12CreateDevice probe). It did not reach
the founder's 12 s (which needs cold driver pages under the same saturation),
but the structural path and its 4–5× inflation reproduced. Vulkan's adapter
enumeration stays ~3–4 ms because it does not probe D3D12 DXGI adapters, though
its own instance/ICD load and first present also slow under disk pressure.

**Can Alicorn pre-filter DXGI adapters?** Not with stock wgpu-native
v29.0.1.1's C API. `InstanceExtras` exposes backend flags/compiler/presentation
options only; `RequestAdapterOptions` has `compatibleSurface`,
`powerPreference`, `forceFallbackAdapter` and `backendType`, with no LUID or
adapter allowlist. `wgpu-core` `request_adapter` always calls the HAL's
`enumerate_adapters` (and `InstanceEnumerateAdapters` does the same), and
wgpu-hal D3D12 creates a device for every adapter in `Adapter::expose`.
Enumerating DXGI in Alicorn and matching a preferred LUID cannot pass that
choice into `RequestAdapter`; hiding adapters would require an unsupported
`dxgi.dll` proxy/IAT or COM-vtable hook, which is rejected for production.
Mitigation options:

1. Upstream/patch wgpu-hal D3D12 (or wgpu-native) to filter `EnumAdapters1`
   results before `Adapter::expose` (for example an adapter LUID/vendor
   allowlist in backend options) or to probe capabilities lazily; this needs a
   dependency bootstrap/package change because stock packages ship the pinned
   DLL.
2. Use `--backend=vulkan` on this dual-GPU/disk-sensitive setup: it avoids the
   D3D12 per-adapter device probe (adapter enumeration 3–4 ms), at the cost of
   Vulkan's surface/configure and memory tradeoffs recorded in the #292
   records.
3. Keep driver caches warm and avoid saturating the system disk during launch;
   `--wgpu-power-pref` selects after enumeration and does not avoid the probe.

**In-repo mitigation/diagnostics.** The host now reports an `adapter request
still pending` diagnostic after 2 s naming the backend and the D3D12
all-adapter probing behavior (in addition to the existing 5 s device-request
diagnostic), and the `--timings` startup line includes explicit
`adapter_enumeration_ns` and `device_creation_ns` fields. This makes a long
launch identify the blocked operation instead of looking like a dead process.

## Verification

| Suite / check | Result |
| --- | --- |
| `tools/validate_webgpu_reliability.ps1` final matrix | **19/19 rows PASS** (both backends; continuous resize 75 s each) |
| `runtime` | 802 passed |
| `host/sdl3` | 24 passed |
| `host/presentation` | 8 passed |
| `native/sdl_gpu` | 195 passed |
| `renderer/webgpu` (`-define:WGPU_SHARED=true`) | 16 passed |
| `testui` | 229 passed |
| `ui` | 118 passed |
| `validate_native_webgpu_resize.ps1` contract (run inside matrix) | 17 pass, 0 fail both backends |
| `validate_native_webgpu_chrome.ps1 -NoScreenshots` | 15 pass, 0 fail both backends (4 hands-on) |

The D3D12 platform removal run used a locally built `wgpu_native.dll` from the
pinned v29.0.1.1 source with the checked-in device-loss and test-removal
patches; the default runner skips that row with a clear message when the
patched DLL is absent. No `CHANGELOG.md` edits were made.

## Residual risks and limits

- D3D12 swapchain reconfigure remains synchronous with DXGI/DWM; duplicate
  host frames are removed, but an external DWM stall can still delay a
  configure. The 75 s runs show p95 3.96 ms and max 8.54 ms on this machine,
  not a hardware-independent bound.
- The 12 s startup stall was not reproduced exactly; driver pages were cached.
  Disk saturation inflated D3D12 adapter enumeration 5× and first present
  4–5×, matching the known probe path. Eliminating it requires a wgpu adapter
  filter/patch or avoiding D3D12 enumeration.
- Real display-scale testing used the system logical DPI override (96↔120 DPI,
  restored in `finally`), not a physical drag between monitors with different
  per-monitor scales (both monitors here are 100 %).
- Device recreation is harness-induced (simulated loss callback and
  `ID3D12Device5::RemoveDevice`), not an OS/driver TDR.
- The matrix is Windows 10 22H2 on this RTX 2080 SUPER + AMD iGPU host; the
  chrome runner's 4 hands-on items and physical mixed-DPI movement remain
  manual checks.
