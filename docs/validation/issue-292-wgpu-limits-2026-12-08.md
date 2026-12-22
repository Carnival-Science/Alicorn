# Issue #292 P1: stock WebGPU backend restriction and descriptor capacity

Measured on 2026-12-22 against base `master` `6331857`, on the
`perf/issue-292-wgpu-limits` branch. This record covers the stock-library
optimizations from the [#292 findings](https://github.com/Carnival-Science/Alicorn/issues/292#issuecomment-7970241188):
restricting `wgpuCreateInstance` with `InstanceExtras.backends` and bounding
`NativeLimits.maxNonSamplerBindings` to 16,384. It does not change the pinned
wgpu-native v29.0.1.1 DLL or touch `CHANGELOG.md`. The 128 MB/64 MB allocator
memory hints (fix 1) remain upstream/out of scope.

## Environment

- Windows 10, RTX 2080 SUPER (D3D12 driver 32.0.15.9597, Vulkan driver 595.97)
  and AMD Radeon integrated graphics (D3D12 driver 31.0.24002.92, Vulkan
  23.40.02), both exposed to wgpu.
- Odin `C:\odin\odin.exe`, `dev-2026-11-nightly:08539cd`; wgpu-native
  `v29.0.1.1` (unmodified stock release).
- Memory probes were debug-mode `build.ps1` builds with
  `-define:WGPU_SHARED=true`; frame-time comparisons used `-o:speed` workload
  matrix builds.
- `MB` in the tables is MiB. Memory numbers are absolute for this probe and
  compiler; only the same-probe before/after deltas are comparable.

## Implemented surface

- `runtime/webgpu_memory.odin` defines `WebGPU_Memory_Config`
  (`backend_policy`, `max_bindings`, `memory_preference` hook point),
  `WebGPU_Backend_Policy`, `WEBGPU_DEFAULT_MAX_NON_SAMPLER_BINDINGS = 16_384`,
  and `webgpu_memory_config_max_bindings`. The zero config selects platform
  defaults. The hook currently has only `Default`: stock wgpu-native v29.0.1.1
  has no C API for memory hints (`conv.rs` fixes `MemoryHints::Performance`).
- `Hosted_Runtime_Config.webgpu_memory` carries the config to the native host;
  `ui/webgpu.run` accepts it as optional `webgpu_memory = {}`. Browser
  `Hosted_Runtime_Config` users compile unchanged and ignore native wgpu limits
  (the browser binding has the known `requiredLimits` offset issue).
- `host/sdl3/webgpu_memory.odin` builds the wgpu-native extras:
  - Instance: `wgpu.InstanceDescriptor.nextInChain` points to
    `wgpu.InstanceExtras` with `chain.sType = .InstanceExtras`,
    `backends` set to the selected API, and `flags = {.Default}` preserving
    wgpu's default instance flags.
  - Device: `wgpu.DeviceDescriptor.requiredLimits` points to `wgpu.Limits` with
    every standard field left `LIMIT_U32_UNDEFINED`/`LIMIT_U64_UNDEFINED` and a
    chained `wgpu.NativeLimits{chain.sType = .NativeLimits,
    maxNonSamplerBindings = 16384}` (other native fields undefined).
- Backend policy:
  - Windows: D3D12 primary, Vulkan fallback.
  - macOS: Metal.
  - Linux: Vulkan primary, GL fallback.
  - `All` enables every compiled backend (diagnostic/before-after).
  - `--backend=d3d12|vulkan|metal|gl` remains the explicit override and
    initializes only that backend.
- Lazy fallback: only the primary backend is initialized in the normal path. If
  the preferred adapter request fails, the host releases the instance/surface,
  creates a fresh instance with the next candidate's single backend, recreates
  the surface(s), and requests that adapter. This preserves startup fallback
  without paying Vulkan initialization on successful D3D12 launches. Recovery
  reattaches through the same rebuild path. No hardware failure was induced on
  this machine; the policy/plan and fallback-instance construction are covered
  by `host/sdl3/webgpu_memory_test.odin`.
- Diagnostic overrides follow existing `--flag=value` conventions:
  `--wgpu-backend-policy=default|all|d3d12|vulkan|metal|gl`,
  `--wgpu-max-bindings=N` (1..1,000,000), and
  `--wgpu-power-pref=low|high|none` (adapter-class selection for measuring the
  integrated GPU). Invalid values return `Invalid_Input`.

## Descriptor-capacity stress

Fixture: `tests/fixtures/webgpu_descriptor_stress/main.odin`, run through the
ordinary `ui/webgpu.run` path with default config.

```powershell
.\tools\validate_webgpu_descriptor_stress.ps1 -Odin C:\odin\odin.exe -IncludeVulkan
```

All legs passed with exit 0, no uncaptured WebGPU/device validation errors, and
the expected PASS line:

| Leg | Workload | Result |
| --- | --- | --- |
| D3D12 default | 2,048 retained 16x16 images (texture/view/bind group each), 3 presented frames | PASS |
| D3D12 default | churn: 32 batches x 128 images created/released = 4,096 texture bind groups, 128 live | PASS |
| D3D12 default | fonts: 246 glyphs at 240 px across 50 frames; atlas pages 0 -> 2 | PASS |
| D3D12 default | windows: 6 sequential secondary-window open/present/close cycles, 128 images and 4 frames each | PASS |
| Vulkan explicit | images, churn, fonts, windows | PASS (all 4) |
| D3D12 capacity | one instance, configured 16,384, created 16,320 bind groups | PASS, 0 errors |
| D3D12 capacity | two independent instances, 8,192 bind groups each, 16,384 total | PASS, 0 errors |
| D3D12 capacity | negative control `--wgpu-max-bindings=64 --per-instance=80` | expected failure: first error at created=63, `Validation Error ... Not enough memory left.` |

The 16,320 target is 64 below the requested 16,384, leaving headroom for
wgpu internals (the negative control confirms one descriptor is consumed before
the requested pool fills; configured 64 allowed 63). 16,384 therefore has
comfortable headroom for these workloads; no upward revision was needed. The
negative control proves the `NativeLimits` chain is effective and that
exhaustion surfaces as a wgpu validation error.

## Before/after memory

Fixture: `tests/fixtures/webgpu_memory_probe/main.odin` (the same source
compiled against `master` and this branch). It renders three frames of an empty
window or the shared `benchmarks/scratchpad_scene` idle scene, signals readiness,
and holds while `tools/measure_webgpu_memory.ps1` samples
`Get-Process.PrivateMemorySize64` and the sum of the process's
`\GPU Process Memory(*)\Dedicated Usage` counters. One sample per cell, matching
the founder's probe granularity.

Baseline `master` forces the backend with `--backend=d3d12` /
`--backend=vulkan`; the branch uses its default (D3D12) or explicit Vulkan.
The branch's default equals explicit D3D12 within noise because of lazy
fallback (empty: 302.1 vs 301.8 MB private, 151.6 GPU both).

### Empty window (private / GPU dedicated, MiB)

| GPU + backend | Before (master) | After (branch) | Delta private / GPU |
| --- | ---: | ---: | ---: |
| RTX 2080 SUPER D3D12 | 363.4 / 185.1 | 302.1 / 151.6 | -61.3 / -33.5 |
| RTX 2080 SUPER Vulkan | 358.2 / 229.1 | 349.7 / 225.8 | -8.5 / -3.3 |
| AMD Radeon iGPU D3D12 | 481.0 / 207.2 | 359.9 / 143.6 | -121.1 / -63.6 |
| AMD Radeon iGPU Vulkan | 369.1 / 209.5 | 362.8 / 206.2 | -6.3 / -3.3 |

### Scratchpad scene (private / GPU dedicated, MiB)

| GPU + backend | Before (master) | After (branch) | Delta private / GPU |
| --- | ---: | ---: | ---: |
| RTX 2080 SUPER D3D12 | 370.2 / 185.1 | 308.3 / 151.6 | -61.9 / -33.5 |
| RTX 2080 SUPER Vulkan | 364.9 / 229.1 | 357.8 / 225.8 | -7.1 / -3.3 |
| AMD Radeon iGPU D3D12 | 488.9 / 207.2 | 365.0 / 143.6 | -123.9 / -63.6 |
| AMD Radeon iGPU Vulkan | 379.5 / 209.5 | 365.3 / 206.2 | -14.2 / -3.3 |

Attribution on D3D12:

- Descriptor capacity accounts for the ~33.5 MiB GPU-dedicated reduction on
  the dGPU (the 1,000,000-entry heap replaced by 16,384; the iGPU sees a larger
  ~63.6 MiB reduction from its descriptor heaps). This matches the founder's
  ~30.5 MiB per-heap estimate.
- Backend restriction accounts for the additional ~23 MiB private reduction
  when D3D12 is the primary backend and Vulkan is not initialized. On Vulkan,
  where only the Vulkan API was already used, the reduction is smaller
  (~6-14 MiB private; `maxNonSamplerBindings` is a D3D12 descriptor-heap limit
  and Vulkan shows only ~3.3 MiB GPU change).
- The remaining absolute gap from the founder's "lean allocator + one API +
  16,384" row (143/33 MiB iGPU) is fix 1 (the 128 MB/64 MB memory-hint
  reservation), which is not in the stock library C API and is intentionally
  out of P1. The founder's "fixes 2+3 alone" D3D12 reduction (359 -> 296 MB
  private, ~63 MB) matches this branch's 363 -> 302 MB private.

## Startup-stall / adapter enumeration

Backend restriction removes non-selected API initialization (e.g. Vulkan/GL
when D3D12 is selected), but it does **not** stop D3D12 from enumerating the
unused integrated GPU. The capacity probe's D3D12-only instance enumerates:

```text
capacity enumerated=0 backend=D3D12 type=DiscreteGPU device=NVIDIA GeForce RTX 2080 SUPER
capacity enumerated=1 backend=D3D12 type=IntegratedGPU device=AMD Radeon(TM) Graphics
capacity enumerated=2 backend=D3D12 type=CPU device=Microsoft Basic Render Driver
```

This matches wgpu v29.0.1 source: `wgpu-hal/src/dx12/instance.rs`
`enumerate_adapters` calls `Adapter::expose` for every DXGI adapter, and
`dx12/adapter.rs` creates a `D3D12` device on each to query capabilities before
`InstanceRequestAdapter` picks one. Restricting `backends` to DX12 cannot avoid
`D3D12CreateDevice` on the unused iGPU. No stall was reproduced during these
runs, but the founder's `NtGdiDdDDICreateAllocation <- amdxc64 <-
D3D12CreateDevice <- wgpuInstanceRequestAdapter` path on the unused iGPU remains
possible and is unchanged. Avoiding it requires a wgpu-native/core change
(adapter filtering or lazy capability probing) rather than a stock C-API
setting. Explicit `--backend=vulkan` avoids D3D12 enumeration entirely.

## Frame-time regression check

Paired `benchmarks/workload_matrix` builds (`-o:speed`,
`--backend=d3d12`, `--timings`, 16 frames, 3 runs, median of p50 CPU wall
times, no GPU timestamps) before vs after the descriptor limit:

| Scenario | Before runtime p50 (us) | After runtime p50 (us) | Before step-to-present p50 (us) | After step-to-present p50 (us) |
| --- | ---: | ---: | ---: | ---: |
| scratchpad typing | 542.8 | 573.6 | 1,468.1 | 1,457.5 |
| scratchpad scroll | 532.9 | 554.0 | 1,135.8 | 1,142.6 |
| scratchpad churn | 1,538.6 | 1,578.5 | 2,445.2 | 2,518.6 |
| identical | 25.9 | 32.4 | 316.6 | 394.1 |
| layout | 56.0 | 58.9 | 433.5 | 444.5 |
| color | 29.8 | 36.4 | 395.8 | 396.3 |

Description spans were unchanged within ~1% (e.g. scratchpad typing
364.8 vs 364.2 ms over 9 describes). Differences are in the expected noise band
for CPU wall-time samples; no consistent regression from the 16,384 descriptor
limit is visible. A reduced-parameter
`tools/bench_webgpu_vs_sdlgpu.ps1 -Matrix -MatrixRuns 1 -Frames 8
-IdleHoldMs 100` run also matched master's frame/describe/wake counts
(settled 2 submissions; identical 9 submissions / 8 describes / 7 wakes on both
master and branch). The script's fixed expectations assume its longer default
frame and idle settings, so that reduced run was used only for the
master/branch count comparison, not as a pass gate.

## Verification

| Suite / check | Result |
| --- | --- |
| `tools/test.ps1 runtime` | 752 passed |
| `tools/test.ps1 host\sdl3` | 19 passed (includes new memory-config/plan/limits tests) |
| `tools/test.ps1 host\web` | 26 passed |
| `tools/test.ps1 renderer\webgpu` | 14 passed (text specimen GPU checks included) |
| `tools/test.ps1 native\sdl_gpu` | 193 passed |
| `tools/test.ps1 ui` | 119 passed |
| `tools/check_web_ui_package.ps1` (`js_wasm32` package/lifetime builds) | passed |
| `tools/validate_webgpu_descriptor_stress.ps1 -IncludeVulkan` | all legs passed |
| `tools/measure_webgpu_memory.ps1` before/after matrix | recorded above |

The fixture builds are part of `tools/check.ps1` with `WGPU_SHARED=true`
(the shared wgpu-native import that avoids the AccessKit Rust runtime symbol
collision), like the existing DPI-transition fixture. Plugin-host and
diagnostic feasibility fixtures still create their own raw wgpu instances and
are outside this P1 surface.
