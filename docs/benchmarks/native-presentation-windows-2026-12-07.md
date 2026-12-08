# Native presentation on Windows D3D12 (issue #168)

Recorded 2026-12-07 with [`benchmarks/gpu_frame`](../../benchmarks/gpu_frame/main.odin)
and [`tools/bench_gpu_frame.ps1`](../../tools/bench_gpu_frame.ps1). It extends the
[Metal record](../research/issue-168-native-presentation.md) to the other native
backend. Everything here concerns the SDL_GPU renderer.

## Setup

- Ryzen 5 7600X, RTX 2080 SUPER (driver 32.0.15.9597), Windows 10 build 19045,
  High performance power plan.
- Odin `dev-2026-11-nightly:08539cd`, `-o:speed`. The repository targets
  `dev-2026-12`; these runs did not use it.
- Source: `2eede1d` plus the fixture and the fix described below.
- 960x640 logical points into an offscreen target. No window, swapchain or vsync.
- Five fresh processes of 600 measured frames after 8 warm-up frames, interleaved
  across cases and builds. Tables show the median over processes.

```powershell
.\tools\bench_gpu_frame.ps1 -Compare PATH_TO_OTHER_CHECKOUT
```

```powershell
.\tools\bench_gpu_frame.ps1 -Compare PATH_TO_OTHER_CHECKOUT -Parity
```

The comparison checkout was this source with `f68bf46` and `afb72c1` reverted in
`native/sdl_gpu`, which is the renderer before the #171 changes.

### How to read the columns

- **Turn** is the application step plus the runtime's description or
  presentation pass. **Encode** is `draw_display_list`. **CPU** is their sum for
  the same frame. Neither includes waiting for the GPU or for presentation.
- **GPU** is an estimate, not a trace: the last frame is recorded 16 and 64 times
  into one command buffer and the difference in submit-to-fence time is divided
  by 48. It measures back-to-back throughput on a busy GPU, not the latency of one
  frame. Across the five processes it varied by about 20%.

## Results at 2x, p50 / p99 ms

| Case | CPU | Turn | Encode | GPU |
|---|---|---|---|---|
| unchanged | 0.27 / 0.39 | 0.00 / 0.00 | 0.27 / 0.39 | 0.13 |
| typing | 0.93 / 1.47 | 0.47 / 0.79 | 0.40 / 0.97 | 0.13 |
| selection | 0.54 / 0.84 | 0.27 / 0.46 | 0.27 / 0.41 | 0.13 |
| scroll | 0.91 / 1.54 | 0.51 / 0.83 | 0.40 / 0.90 | 0.13 |
| tabs | 0.72 / 1.03 | 0.33 / 0.56 | 0.39 / 0.51 | 0.12 |
| resize | 1.47 / 2.07 | 1.08 / 1.66 | 0.39 / 0.50 | 0.13 |
| theme | 0.84 / 1.14 | 0.45 / 0.64 | 0.39 / 0.51 | 0.13 |
| dense | 0.22 / 0.38 | 0.09 / 0.17 | 0.12 / 0.21 | 0.09 |
| mixed | 0.16 / 0.77 | 0.06 / 0.11 | 0.10 / 0.64 | 0.08 |
| meters | 0.10 / 0.16 | 0.02 / 0.03 | 0.08 / 0.13 | 0.11 |
| tab_motion | 0.16 / 0.23 | 0.03 / 0.05 | 0.12 / 0.19 | 0.11 |
| damage_floor | 0.02 / 0.03 | 0.00 / 0.00 | 0.02 / 0.03 | 0.03 |
| grid_one, 100 | 0.07 / 0.09 | 0.03 / 0.05 | 0.04 / 0.05 | 0.03 |
| grid_all, 100 | 0.12 / 0.21 | 0.08 / 0.15 | 0.04 / 0.06 | 0.03 |
| grid_one, 1,000 | 0.48 / 0.65 | 0.25 / 0.37 | 0.23 / 0.30 | 0.07 |
| grid_all, 1,000 | 1.05 / 1.38 | 0.82 / 1.08 | 0.23 / 0.33 | 0.07 |
| grid_one, 3,000 | 1.48 / 1.99 | 0.83 / 1.25 | 0.65 / 0.81 | 0.17 |
| grid_all, 3,000 | 3.66 / 5.03 | 3.01 / 4.35 | 0.65 / 0.78 | 0.19 |

`unchanged` through `theme` are the Scratchpad-shaped scene. `meters` updates two
waveforms and their level meters; `tab_motion` slides an indicator over 150 rows
of text. Both fail the run if anything is described or reshaped.

### Scale

CPU time did not depend on scale: every case's p50 at 1x, 1.25x, 1.5x and 2x was
within 0.1 ms. The Scratchpad GPU estimate rose from about 0.08 ms at 1x to 0.13 ms
at 2x.

### The #171 renderer changes, before / after at 2x

| Case | Encode p50 ms | GPU ms | Text draw calls |
|---|---|---|---|
| unchanged | 0.46 / 0.27 | 0.29 / 0.13 | 1523 / 98 |
| typing | 0.61 / 0.40 | 0.29 / 0.13 | 1648 / 99 |
| scroll | 0.60 / 0.40 | 0.27 / 0.13 | 1564 / 98 |
| dense | 0.81 / 0.12 | 0.48 / 0.09 | 4710 / 150 |
| tab_motion | 0.80 / 0.12 | 0.49 / 0.11 | 4710 / 150 |
| grid_all, 3,000 | 0.65 / 0.65 | 0.18 / 0.19 | none |

Both changes help on D3D12 too, by less than on Metal in absolute terms. Scenes
without text did not move. The two changes were not measured separately here.

### Runtime stages at 2x, p50 ms

Reconcile contains measure, layout, paint and composition; description contains
reconcile.

| Case | Description | Reconcile | Layout | Paint | Composition |
|---|---|---|---|---|---|
| typing | 0.47 | 0.19 | 0.02 | 0.01 | 0.00 |
| scroll | 0.51 | 0.26 | 0.12 | 0.03 | 0.02 |
| resize | 1.07 | 0.41 | 0.20 | 0.05 | 0.04 |
| tab_motion | 0.03 | 0.00 | 0.00 | 0.00 | 0.03 |
| grid_one, 3,000 | 0.83 | 0.50 | 0.00 | 0.00 | 0.00 |
| grid_all, 3,000 | 3.01 | 2.67 | 0.00 | 0.74 | 0.31 |

## What this says about the decisions

- **Mesh retention (#169) stays NO-GO.** Solid geometry is again the largest
  renderer stage in the Scratchpad frame: 0.19 of 0.27 ms, rebuilding and
  uploading 715 KB. Removing all of it would save under 0.2 ms.
  [#235](https://github.com/Carnival-Science/Alicorn/issues/235) stays deferred.
- **Damage repaint (#170) stays NO-GO**, now also on a GPU that is not
  tile-based. The floor is 0.03 ms against 0.13 ms for a full Scratchpad redraw
  at 2x, so a real implementation could save less than 0.1 ms.
- **Atlas uploads.** Frames that upload a glyph page encode in 0.86 ms against
  0.39 ms. This raises typing and scroll p99 and ends as the cache warms.
- **Solid draws are not merged.** The 3,000 panel grid issues 3,001 draw calls and
  encodes in 0.65 ms, of which 0.33 ms is geometry. The Scratchpad frame has 77,
  so there is no consumer evidence for changing it.

## Allocations and memory

Heap requests through `context.allocator`; the temporary allocator is not counted.

- Encoding made fewer than one request per frame on average in every case.
- A turn made none when nothing changed, about 12 for a selection move, 66 for
  typing and 380 for scrolling.
- `grid_all` makes two requests per changed panel (6,003 at 3,000). Reconcile and
  paint each copy a trace reason string, and the default trace ring holds one
  entry, so the copy is discarded at once. Not changed here.

The fixture process used 137 to 169 MiB private bytes, 88 to 108 MiB working set,
32 to 37 MiB of local video memory at 1x and 46 to 51 MiB at 2x, and about 34 MiB
of shared video memory. It has two offscreen targets and no swapchain, so these
are not an application's footprint; see the
[startup attribution](native-startup-attribution-windows-2026-11-21.md) for that.

## Idle

A native window with a focused text field, left open for 4 and for 34 seconds,
submitted one frame in each run, took no timer or application wake, and used no
measurable CPU time after the first three seconds. Alicorn does not blink the
caret, so there is no separate blink case.

`--smoke-hold-ms` cannot show this: with nothing else waking the loop, the
3 second smoke deadline ends the run before the hold does. The probe ran as an
ordinary window and was closed from outside.

## Correctness

Over 17 scenes at 1x, 1.25x, 1.5x and 2x:

- D3D12 output was byte-identical to the renderer before #171.
- Vulkan output on the same GPU was byte-identical to D3D12.

## Device recreation: a bug found and fixed

A renderer created for a Runtime that had already presented drew no text. The
SDL_GPU text renderer uploaded a glyph atlas page only while the shared atlas
marked it dirty, and the first renderer's acknowledgement cleared that mark. It
affected hosts that replace an `Sdl_GPU_Presenter` or a device under a live
Runtime. The native application host creates its renderers once per Runtime.

A renderer now also uploads every page it has never submitted. The presenter
boundary validation, which CI runs on D3D12, replaces its presenter, cancels the
first frame and compares pixels; it failed before the fix.

`--recreate=5` passes on both backends. Creating the device and renderers took
270 to 330 ms on D3D12 and 80 to 130 ms on Vulkan, and the first frame after that
2 to 4 ms.

## Not measured

Linux Vulkan, the Punks application itself, windowed presentation,
input-to-visible latency, occlusion and minimize, a GPU trace, and power.
