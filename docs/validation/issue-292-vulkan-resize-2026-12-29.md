# Vulkan live-resize memory growth â€” 2026-12-29

Follow-up to the [Windows reliability matrix](webgpu-reliability-windows-2026-12-27.md)
for the founder-flagged P0: does continuous/drag resizing on Vulkan grow
committed private or GPU-dedicated memory unboundedly compared with D3D12?

**Verdict: no Vulkan resize memory leak.** The per-process Windows counter
`\GPU Process Memory(*)\Dedicated Usage` climbs after Vulkan swapchain
replacements, but the NVIDIA driver's own total (NVML) stays flat, system RAM
and commit show no resize-correlated growth above other desktop activity, and
wgpu-hal destroys each replaced swapchain. D3D12's process counter is flat. Private bytes rise on
**both** backends while descriptions are rebuilt every frame during the drag
and stop rising at settle; that is the fixture's per-frame `fmt.tprintf` strings
accumulating in Odin's default temporary arena, not Vulkan or swapchain
retention. No in-repo swapchain/configure leak was found.

The two over-budget Vulkan frames in the reliability matrix are **configure
synchronization**, not present stalls: in the archived final trace both have
`resize_configure_ns` = 15.34 ms / 15.10 ms out of 17.16 ms / 16.96 ms
geometry-to-present (89 %); description is ~1.0-1.1 ms, encode 0.42-0.51 ms,
present 0.03 ms, acquire 0.02-0.03 ms. Those frames are `SurfaceConfigure`
(`vkDeviceWaitIdle` in `Swapchain::release_resources` plus
`vkCreateSwapchainKHR`/old-swapchain destruction), the same class as the D3D12
reconfigure tails.

## Environment

- Windows 10 22H2 (build 19045), NVIDIA GeForce RTX 2080 SUPER (driver
  32.0.15.9597, Vulkan 595.97), AMD Radeon(TM) Graphics (driver 31.0.24002.92),
  2560x1440 display.
- Odin `C:\odin\odin.exe` (`dev-2026-11-nightly:08539cd`), SDL 3.4.20,
  wgpu-native v29.0.1.1 (stock Odin DLL).
- Branch `research/issue-292-vulkan-resize` based on `origin/master` `b39559e`
  (includes the 12 ms same-geometry live-resize coalescing).
- The machine was shared with other active desktop work during the runs;
  whole-machine RAM/commit and NVML totals include that activity and are read
  as trend evidence, not exact isolated baselines.

## Instrument

`tools/measure_vulkan_resize_memory.ps1` runs the #211/#229 fixture
(`examples/16_native_webgpu_ui --live-resize-smoke --interactive
--test-live-resize-trace`) through the same scripted real-Windows edge drag as
the reliability matrix and samples every ~500 ms:

- process private bytes, working set, handle count and thread count
  (`Process.PrivateMemorySize64`, `WorkingSet64`, `HandleCount`);
- Windows GPU process counters through PDH: `GPU Process Memory`
  dedicated/shared/total committed for the fixture PID, and `GPU Adapter
  Memory` dedicated/shared for the adapter LUID that owns that process;
- whole-card NVIDIA used memory through NVML (`nvmlDeviceGetMemoryInfo`);
- system RAM in use and commit charge through `GlobalMemoryStatusEx`;
- every `live_resize_frame` line (cause, reconfigure stage split, configure
  count, inter-present interval, acquire/encode/submit/present) and the final
  `webgpu_live_resize` summary.

Gestures, identical on both backends and both scales:

- **continuous** â€” 75 s drag, 760..1320 px outer width, 5 s triangle, 12 ms
  step (the reliability matrix gesture).
- **oscillate** â€” 180 s drag in 25 s blocks: 12 s of the same slow triangle,
  then 13 s of rapid 1 s sweeps of the full range at a 4 ms step, to force
  back-to-back swapchain recreation.
- **scale 1x / 2x** â€” system logical DPI override 0 / 4 (96 / 192 DPI,
  restored in `finally`); the recording confirms the active monitor DPI was
  192x192 and the fixture's native chrome band doubled (32 -> 64 pt). Surface
  pixel extents remain the physical window pixels at both scales.
- 2 s baseline, 15 s post-drag settle; after settle the fixture still keeps its
  window and surface alive.

```powershell
.\tools\measure_vulkan_resize_memory.ps1 -Odin C:\odin\odin.exe `
  -Backends d3d12,vulkan -Scales 1,2 -Scenario both `
  -ContinuousSeconds 75 -OscillateSeconds 180 -SettleSeconds 15 `
  -RunName resize-2026-12-29
```

## Memory curves

All eight runs exited 0 with `live_resize_smoke PASS`, zero step failures and
`dpi_active=192x192` for the 2x runs. Values below are MiB sampled from the raw
500 ms CSVs; `0s` is the last baseline sample, intermediate columns are
approximately 30 s apart, `end` is the last sample while the drag is still
active, and `settle` is the last sample of the 15 s post-drag settle. The
matching raw CSV per run is archived under
[`raw/issue-292-vulkan-resize-2026-12-29/`](raw/issue-292-vulkan-resize-2026-12-29/resize-summary.md).

### 75 s continuous drag (start / 30 s / 60 s / end / settle)

**Private bytes (MiB):**

| Run | 0 s | 30 s | 60 s | end | settle |
| --- | ---: | ---: | ---: | ---: | ---: |
| D3D12 1x | 301.7 | 312.8 | 314.7 | 315.5 | 315.6 |
| D3D12 2x | 300.1 | 310.9 | 312.7 | 313.5 | 313.5 |
| Vulkan 1x | 350.3 | 359.7 | 363.9 | 364.3 | 364.7 |
| Vulkan 2x | 349.9 | 359.1 | 362.9 | 363.4 | 363.5 |

**Windows `GPU Process Memory\Dedicated Usage` counter (MiB):**

| Run | 0 s | 30 s | 60 s | end | settle |
| --- | ---: | ---: | ---: | ---: | ---: |
| D3D12 1x | 154.3 | 152.7 | 152.6 | 151.8 | 151.2 |
| D3D12 2x | 154.3 | 152.4 | 152.4 | 152.0 | 151.2 |
| Vulkan 1x | 233.5 | 332.0 | 471.5 | 551.6 | 550.0 |
| Vulkan 2x | 230.2 | 451.7 | 683.4 | 806.3 | 805.0 |

**NVML whole-card driver total (MiB), noisy with other desktop activity:**

| Run | 0 s | 30 s | 60 s | end | settle |
| --- | ---: | ---: | ---: | ---: | ---: |
| D3D12 1x | 1626.1 | 1630.0 | 1631.4 | 1627.7 | 1627.1 |
| D3D12 2x | 1863.4 | 1727.6 | 1717.1 | 1726.8 | 1715.7 |
| Vulkan 1x | 1795.2 | 1512.4 | 1498.2 | 1495.9 | 1489.2 |
| Vulkan 2x | 1734.7 | 1536.0 | 1836.3 | 1684.7 | 1520.0 |

### 180 s oscillating + rapid-burst drag

**Private bytes (MiB):**

| Run | 0 s | 30 s | 60 s | 90 s | 120 s | 150 s | end | settle |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| D3D12 1x | 301.1 | 312.5 | 314.2 | 316.1 | 317.3 | 319.1 | 321.0 | 321.0 |
| D3D12 2x | 301.1 | 310.1 | 313.5 | 314.8 | 316.1 | 316.5 | 317.5 | 317.6 |
| Vulkan 1x | 349.3 | 358.6 | 362.3 | 363.7 | 365.1 | 366.7 | 367.9 | 367.9 |
| Vulkan 2x | 350.5 | 360.9 | 363.5 | 365.1 | 366.6 | 367.9 | 369.7 | 369.7 |

**Windows `GPU Process Memory\Dedicated Usage` counter (MiB):**

| Run | 0 s | 30 s | 60 s | 90 s | 120 s | 150 s | end | settle |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| D3D12 1x | 154.2 | 152.9 | 152.6 | 155.0 | 155.9 | 154.6 | 152.2 | 151.2 |
| D3D12 2x | 154.2 | 152.9 | 152.9 | 155.2 | 153.5 | 153.7 | 154.2 | 154.2 |
| Vulkan 1x | 230.2 | 358.1 | 545.1 | 678.8 | 786.8 | 884.3 | 1098.8 | 1100.8 |
| Vulkan 2x | 230.2 | 437.0 | 605.9 | 769.1 | 959.4 | 1253.2 | 1464.9 | 1464.9 |

**NVML whole-card driver total (MiB):**

| Run | 0 s | 30 s | 60 s | 90 s | 120 s | 150 s | end | settle |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| D3D12 1x | 1630.9 | 1629.2 | 1641.4 | 1665.6 | 1651.4 | 1638.9 | 1640.2 | 1631.2 |
| D3D12 2x | 1841.7 | 1518.5 | 1515.8 | 1529.6 | 1516.5 | 1516.8 | 1669.7 | 1517.6 |
| Vulkan 1x | 1762.2 | 1763.7 | 1763.2 | 1764.0 | 1774.0 | 1765.9 | 1756.6 | 1756.3 |
| Vulkan 2x | 2184.9 | 2013.6 | 2017.2 | 2024.5 | 2023.1 | 1849.0 | 1841.7 | 2005.9 |

The per-process Windows GPU-dedicated counter climbs on **every Vulkan run**
(+318 to +1235 MiB) and stays inflated after settle, while:
- the same process counter stays flat on **every D3D12 run** (151-155 MiB);
- the whole-card **NVML driver total stays flat within other-activity noise**
  (its end delta is -343 to +9 MiB across the eight runs, in both directions -
  in several runs other desktop apps freed more memory than the fixture used);
- the **GPU Adapter Memory dedicated** counter for the owning adapter also
  stays flat or falls (Vulkan oscillate 1x: 1564.9 -> 1563.7 MiB while the
  process counter climbs 230 -> 1099 MiB);
- GPU shared memory is flat (D3D12 91.04 MiB, Vulkan 39.34 MiB throughout);
- handle counts stay bounded (428-694 D3D12/Vulkan around their differing
  baseline; no upward trend; threads likewise).

Per-run summary:

| Run | Frames | Geometry | Configures | Counter growth | NVML growth | Private growth | Settle private |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| D3D12 1x continuous | 5,561 | 5,429 | 5,440 | -2.45 | +1.68 | +13.76 | 315.61 flat |
| D3D12 2x continuous | 4,798 | 4,570 | 4,579 | -2.26 | -136.62 | +13.37 | 313.51 flat |
| Vulkan 1x continuous | 4,688 | 4,522 | 4,530 | +318.13 | -299.28 | +14.01 | 364.61 -> 364.67 |
| Vulkan 2x continuous | 4,495 | 4,401 | 4,416 | +576.07 | -49.96 | +13.52 | 363.48 flat |
| D3D12 1x oscillate | 16,068 | 15,827 | 15,835 | -2.07 | +9.32 | +19.83 | 320.95 flat |
| D3D12 2x oscillate | 11,241 | 10,808 | 10,817 | 0.00 | -171.95 | +16.45 | 317.51 -> 317.56 |
| Vulkan 1x oscillate | 10,903 | 10,460 | 10,468 | +868.63 | -5.57 | +18.56 | 367.87 flat |
| Vulkan 2x oscillate | 10,968 | 10,474 | 10,483 | +1234.69 | -343.14 | +19.25 | 369.73 -> 369.68 |

(The counter growth is wildly non-linear with swapchain count - about 70-134
KiB per geometry frame at 1x/2x - another sign it is driver/WDDM accounting
churn rather than allocated bytes.)

## Private bytes: backend-neutral fixture temporary arena

Committed private bytes grow during the active drag on **both** backends and
both scales, at matching rates: +13.4-14.0 MiB over the 75 s continuous drag
(9.8-10.5 MiB/min) and +16.5-19.8 MiB over the 180 s oscillating drag
(5.3-6.5 MiB/min). The rise stops completely at settle when geometry stops
changing (e.g. D3D12 2x 313.51 -> 313.51 MiB, Vulkan 2x 363.48 -> 363.48 MiB;
across the 30 settle samples private changes by at most 0.06 MiB in every
run). It is not
Vulkan-specific and not swapchain retention: the per-frame samples show it is
tied to description rebuilds, not presentation count alone.

The fixture's `titlebar_render` formats its metrics line with `fmt.tprintf`
on every description rebuild; the wider `render` path has similar labels.
`fmt.tprintf` uses `context.temp_allocator`, and Odin's default temp allocator
is a growing arena (`base/runtime/default_temp_allocator.odin`) that hosts do
not reset. During a drag every width change rebuilds that description, so the
arena commits new pages (a few KiB per frame); when the drag stops, no more
descriptions are rebuilt and private stays flat. A no-trace drag run grew at
the same rate, ruling out the trace formatting itself; the renderer's encode
path already uses `DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD`, and runtime trace
formatting uses the runtime scratch arena. This is a separate fixture/app
temporary-allocation finding, not the Vulkan resize P0. A possible follow-up
is for hosts to reset the default temp allocator around description callbacks
so consumer `fmt.tprintf` labels do not accumulate for the process lifetime.

## Secondary symptom: the two Vulkan frames over 16.7 ms

The reliability matrix final trace is
`out/webgpu-reliability/reliability-2026-12-27-final/frames/resize-continuous-vulkan.log`.
It contains 4,811 frames, 4,805 geometry frames, 4,813 surface configures
(initial plus ~1.002 per geometry frame) and exactly two geometry frames over a
16.7 ms budget:

| Frame | `geometry_to_present` | `resize_configure` | `adopt` | description | encode | submit | present | acquire | interval |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| worst | 17.16 ms | 15.34 ms | 15.39 ms | 1.10 ms | 0.42 ms | 0.06 ms | 0.03 ms | 0.03 ms | 23.76 ms |
| second | 16.96 ms | 15.10 ms | 15.15 ms | 1.04 ms | 0.51 ms | 0.06 ms | 0.03 ms | 0.02 ms | 22.64 ms |

Both are configure-bound: 89 % of geometry-to-present is inside
`wgpu.SurfaceConfigure`; description, encode, submit, acquire and present are
normal. The D3D12 final trace for the same gesture is flat
(configure p95 1.86 / max 6.72 ms, geometry-to-present p95 3.96 / max 8.54 ms,
0 frames over 16.7 ms). In wgpu-hal 29's Vulkan backend,
`Surface::configure` calls `Swapchain::release_resources` (which calls
`vkDeviceWaitIdle`, destroys the fence and semaphores), then
`vkCreateSwapchainKHR` with the old swapchain and destroys it. That
synchronous driver/DWM configure is the tail; it is a latency cost, not a
present queue backlog or a leak. Our 75 s run trace shows the same split for
its slowest frames.

## Attribution

- **wgpu releases each swapchain.** wgpu-hal 29 `Surface::configure` takes the
  old swapchain, calls `release_resources` (wait idle, destroy fence and
  semaphores), creates the new swapchain with `old_swapchain`, then
  `destroy_swapchain(old_swapchain)`. `wgpu-core` waits for the queue to empty
  before configuring. The 75 s live drag configures ~1.002 times per geometry
  frame; the fixture trace shows no missing release or accumulated surface
  texture.
- **The Windows per-process GPU dedicated counter overcounts replaced Vulkan
  swapchains.** It climbs monotonically on Vulkan during the drag and retains
  the inflated value after settle, while NVML's whole-card used total stays
  flat, system RAM/commit track other desktop activity rather than resizing, and
  the process handle/thread counts stay flat. D3D12 on the same gestures keeps
  the process counter flat. The counter is a
  Windows/WDDM accounting artifact after Vulkan swapchain replacement, not
  resident driver memory.
- **Private bytes grow identically on both backends because the fixture
  formats labels per description rebuild.** During the drag, every width change
  rebuilds the titlebar description and calls `fmt.tprintf` in
  `examples/16_native_webgpu_ui/main.odin` (e.g. the titlebar metrics and
  probe labels) on `context.temp_allocator`. Odin's default temp allocator is a
  growing arena (`base/runtime/default_temp_allocator.odin`) that the host does
  not reset; its committed pages grow by a few KiB per frame in 4 MiB arena
  blocks. The same slope appears on D3D12 and Vulkan, with and without the
  trace flag, and stops at settle when geometry stops changing. The renderer's
  own encode path already uses `DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD`, and
  runtime trace formatting uses the runtime scratch arena; this is a test
  fixture/app temporary-allocation finding separate from Vulkan and resize
  memory retention. A follow-up can have hosts reset the default temp
  allocator around description callbacks if that pattern is desired for
  consumer apps.
- **No in-repo fix is required for the Vulkan memory P0.** Considered
  mitigations are not needed for real memory: reduce swapchain churn only if
  the counter noise or configure latency matters (suppress same-size configure
  on duplicate SDL resize events for non-modal resizes; coalesce tiny width
  steps; recreate-on-idle), but the modal drag already coalesces same-geometry
  frames and configures about once per geometry frame, and the driver total is
  flat even immediately after the drag.

## Validation

| Check | Result |
| --- | --- |
| `tools/measure_vulkan_resize_memory.ps1` full matrix (8 runs: D3D12/Vulkan x 1x/2x x continuous/oscillate) | all runs exit 0, `live_resize_smoke PASS`, 0 step failures |
| `tools/validate_native_webgpu_resize.ps1 -Backend vulkan` (contract) | **17 pass, 0 fail, 1 hands-on** (physical mixed-DPI drag); archived log/metrics |
| `tools/test.ps1 runtime` | **816 tests passed** |
| `tools/test.ps1 host\sdl3` | **25 tests passed** |
| `tools/test.ps1 host\presentation` | **8 tests passed** |
| `tools/test.ps1 renderer\webgpu -WebGPU` | **16 tests passed** (including real WebGPU text-specimen captures) |

The contract's scripted resize gesture recorded geometry-to-present p50
6.67 / p95 7.66 / max 10.02 ms on Vulkan, surface reconfigure p50 5.02 / p95
5.87 / max 8.62 ms, and 24/24 distinct pixel widths tracked.

Evidence:

- [`raw/issue-292-vulkan-resize-2026-12-29/resize-summary.md`](raw/issue-292-vulkan-resize-2026-12-29/resize-summary.md)
  and `.csv`/`.json` (per-run frames, percentiles, memory start/30 s/end/settle)
- per-run `*-memory.csv` samples (500 ms, all counters)
- [`raw/issue-292-vulkan-resize-2026-12-29/reliability-vulkan-two-over-budget-frames.txt`](raw/issue-292-vulkan-resize-2026-12-29/reliability-vulkan-two-over-budget-frames.txt)
  (the exact two lines from the reliability final trace)
- [`raw/issue-292-vulkan-resize-2026-12-29/contract-vulkan.txt`](raw/issue-292-vulkan-resize-2026-12-29/contract-vulkan.txt)
  and `contract-vulkan-metrics.csv`
- full per-frame traces remain under the git-ignored
  `out/vulkan-resize-memory/resize-2026-12-29/`

No `CHANGELOG.md` edits were made.
