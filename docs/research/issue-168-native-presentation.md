# Native presentation cost — issues #168, #169, #170 and #171

Research and implementation record, 2026-12-07. Covers the Metal baseline for
[#168](https://github.com/Carnival-Science/Alicorn/issues/168) and the decisions
for [#169](https://github.com/Carnival-Science/Alicorn/issues/169) (mesh
retention), [#170](https://github.com/Carnival-Science/Alicorn/issues/170)
(damage-region repaint) and
[#171](https://github.com/Carnival-Science/Alicorn/issues/171) (batching audit).
The original experiments concern SDL_GPU. The follow-up also checks WebGPU.

## Decisions

| Question | Decision |
|---|---|
| One render pass per display list (#171) | **GO**, implemented |
| One draw call per run of glyph quads (#171) | **GO**, implemented |
| Opaque-background elimination, compact instances (#171) | **NO-GO** for now |
| Per-owner GPU mesh cache in SDL_GPU (#169) | **NO-GO** while the renderer is temporary |
| Persistent target with damage repaint (#170) | **NO-GO** |

## What the evidence covers

**The decisions were made on Metal and then checked on D3D12.** The sections up
to [Metal follow-up](#metal-follow-up) come from one Apple M1 running Metal.
The
[Windows D3D12 baseline](../benchmarks/native-presentation-windows-2026-12-07.md)
was recorded afterwards on one RTX 2080 SUPER, and none of the decisions changed.
The two use different GPU timing methods; do not compare their numbers.

**Renderer correctness is checked separately, and not equally everywhere.**

| Backend | What was checked at `015d3fc5` |
|---|---|
| Metal | Byte-identical output against the original renderer (below), and the native validation scripts |
| D3D12 | CI readbacks of source-over blending, dense point markers and retained effects, presenter swapchain-failure recovery, the native fixture smoke and the example smokes. They compare against expected pixels, not against the old renderer, and do not cover the icon, image or rectangle validations |
| Vulkan | No SDL_GPU rendering runs in CI. The Windows baseline matched D3D12 pixel for pixel on one NVIDIA GPU. Linux is unverified |

See the [follow-up](#metal-follow-up) for newer Linux coverage and windowed limitations.

## Method

[`benchmarks/gpu_frame`](../../benchmarks/gpu_frame/main.odin) drives a scene
headlessly through `testui` and renders its retained display list through the
production `draw_display_list` into an offscreen target. There is no window,
swapchain or vsync in the numbers. The Scratchpad interactions come from
`benchmarks/scratchpad_scene`, as
[repaired on this date](../benchmarks/scratchpad-scene-repair-dec-2026-macos-arm64.md).
`dense` is 150 visible text rows with a moving selection.

The fixture, like the other performance fixtures, now fails a run whose scene did
not realize what it claims to measure: a collapsed list, a scroll that does not
move, missing rows or surfaces.

- Hardware: Apple M1 MacBook Air, macOS 27.2.1, Metal.
- Compiler: Odin `dev-2026-11:9a6991685`, `-o:speed`.
- Target: 960×640 logical points at 1× and 2×.
- Builds: **original** is the renderer at `6af4414f`; **single pass** adds the
  render pass change; **final** also merges glyph draws.
- CPU: median of five fresh processes of 240 frames, builds interleaved.
  Encode is `draw_display_list`; completion is submit until the fence signals.
- GPU: Xcode Metal System Trace, 120 frames per case, through
  [`tools/bench_gpu_frame.py`](../../tools/bench_gpu_frame.py). Busy time is the
  union of the command buffer's GPU intervals.

Build the fixture, then run it alone or under the trace:

```sh
REPO_ROOT=$PWD bash -c '. tools/common.sh; ODIN=$(alicorn_resolve_odin ""); \
  alicorn_odin_with_linker_flags "$ODIN" "$(alicorn_accesskit_linker_flags)" \
  build benchmarks/gpu_frame "-collection:alicorn=$REPO_ROOT" -o:speed -out:out/gpu_frame'
python3 tools/bench_gpu_frame.py --binary out/gpu_frame
```

## Baseline finding

The original renderer opened a render pass for every text command, solid batch,
icon run, image run and surface. A Scratchpad frame of 191 paint commands became
115 Metal passes, and the dense text frame became 302. Apple GPUs are tile-based,
so every pass that loads and stores the target moves the whole image through
memory again.

## Changes

**One render pass.** `draw_display_list` now records consecutive runs into one
pass. It still closes the pass for custom geometry surfaces, which record their
own uploads and pass, and for retained effects, which sample the target. Painter
order is unchanged. Each run sets its own scissor.

**Merged glyph draws.** `Native_Text_Draw` held one glyph, so each glyph cost a
draw call and a texture bind, and each text command scanned the whole glyph list.
Adjacent quads of one command on one atlas page now share a draw. In the
Scratchpad frame 1,523 glyph draws became 98; in the dense frame 4,710 became
150.

## Results

### GPU busy time per frame, p50 / p95 ms

| Case | Original passes | Original | Single pass | Final |
|---|---|---|---|---|
| unchanged 1× | 115 | 1.40 / 2.22 | 0.43 / 0.44 | 0.26 / 0.27 |
| typing 1× | 116 | 2.08 / 2.52 | 0.47 / 0.63 | 0.28 / 0.42 |
| selection 1× | 115 | 2.06 / 2.40 | 0.43 / 0.44 | 0.26 / 0.27 |
| scroll 1× | 116 | 1.97 / 2.43 | 0.44 / 0.59 | 0.27 / 0.44 |
| tabs 1× | 116 | 2.02 / 2.47 | 0.44 / 0.45 | 0.26 / 0.27 |
| dense 1× | 302 | 2.19 / 2.78 | 1.06 / 1.07 | 0.44 / 0.45 |
| unchanged 2× | 115 | 2.21 / 3.06 | 0.67 / 0.68 | 0.50 / 0.51 |
| typing 2× | 116 | 2.50 / 3.26 | 0.71 / 0.88 | 0.52 / 0.67 |
| selection 2× | 115 | 2.67 / 3.14 | 0.67 / 0.68 | 0.50 / 0.51 |
| scroll 2× | 116 | 2.43 / 3.21 | 0.68 / 0.83 | 0.51 / 0.65 |
| tabs 2× | 116 | 2.63 / 2.94 | 0.68 / 0.69 | 0.51 / 0.52 |
| dense 2× | 302 | 2.75 / 2.91 | 1.37 / 1.38 | 0.75 / 0.77 |

Every changed build records two Metal passes: one upload, one draw.

### CPU, original / single pass / final ms

| Case | Encode p50 | Encode p95 | Completion p50 | Completion p95 |
|---|---|---|---|---|
| unchanged 1× | 3.33 / 0.66 / 0.39 | 4.43 / 1.12 / 0.54 | 11.17 / 0.76 / 0.61 | 12.64 / 0.86 / 0.74 |
| typing 1× | 2.51 / 0.79 / 0.58 | 4.24 / 1.46 / 1.22 | 8.47 / 0.81 / 0.63 | 11.31 / 1.13 / 0.83 |
| selection 1× | 2.57 / 0.63 / 0.39 | 3.79 / 0.85 / 0.54 | 10.55 / 0.77 / 0.58 | 12.41 / 0.85 / 0.66 |
| scroll 1× | 2.18 / 0.81 / 0.54 | 3.72 / 1.26 / 1.04 | 8.70 / 0.78 / 0.61 | 11.70 / 1.08 / 0.78 |
| tabs 1× | 2.55 / 0.81 / 0.53 | 4.07 / 1.05 / 0.70 | 10.31 / 0.78 / 0.60 | 12.12 / 0.87 / 0.68 |
| dense 1× | 5.97 / 1.62 / 0.30 | 8.98 / 2.17 / 0.52 | 20.46 / 1.46 / 0.85 | 25.43 / 1.74 / 1.01 |
| unchanged 2× | 3.29 / 0.74 / 0.43 | 4.39 / 1.71 / 0.88 | 11.15 / 1.06 / 0.90 | 12.72 / 1.30 / 1.05 |
| typing 2× | 2.36 / 0.93 / 0.61 | 4.31 / 1.61 / 1.28 | 9.48 / 1.12 / 0.88 | 11.99 / 1.49 / 1.18 |
| selection 2× | 2.36 / 0.74 / 0.47 | 3.74 / 1.00 / 0.73 | 9.67 / 1.02 / 0.84 | 12.50 / 1.28 / 0.98 |
| scroll 2× | 2.43 / 0.83 / 0.59 | 3.81 / 1.38 / 1.14 | 9.57 / 1.06 / 0.85 | 11.69 / 1.43 / 1.11 |
| tabs 2× | 2.58 / 0.82 / 0.58 | 4.12 / 1.19 / 0.85 | 9.71 / 1.02 / 0.85 | 12.66 / 1.20 / 1.01 |
| dense 2× | 5.85 / 1.81 / 0.38 | 8.70 / 2.53 / 0.86 | 19.93 / 1.85 / 1.26 | 24.31 / 2.11 / 1.49 |

### Pixel parity

Both changed builds render byte-identical to the original for `unchanged`,
`typing`, `selection`, `scroll`, `tabs`, `dense` and `mixed` at 1×, 1.25×, 1.5×
and 2×. `mixed` interleaves clipped text, rounded stroked panels, icons, images
and custom geometry. As a negative control, removing the icon and image scissor
reset changed 21,321 bytes of that scene.

## #169: where the CPU time goes

Final build at 2×, mean ms per frame:

| Case | Encode | Solid build | Text mesh rebuild | Text fingerprint |
|---|---|---|---|---|
| unchanged | 0.50 | 0.32 | 0 | 0.008 |
| selection | 0.46 | 0.30 | 0 | 0.007 |
| typing | 0.69 | 0.25 | 0.14 | 0.006 |
| scroll | 0.64 | 0.26 | 0.14 | 0.007 |
| tabs | 0.60 | 0.28 | 0.14 | 0.007 |
| dense | 0.44 | 0.05 | 0 | 0.017 |

- Text retention works. `unchanged` and `selection` rebuild nothing, and a full
  rebuild of the Scratchpad frame's 1,523 glyphs costs about 0.14 ms.
- Solid geometry is the largest stage in the Scratchpad frame. It is rebuilt and
  uploaded every time: 715 KB for 191 commands.
- Frames that upload the glyph atlas take about 1.15 ms to encode against
  0.57 ms for the others, which raises the typing and scroll p95. Any new glyph
  variant re-uploads its whole page. The churn ends once the cache is warm. See
  [Glyph atlas uploads on WebGPU](#glyph-atlas-uploads-on-webgpu).

A solid cache is the one retention change these numbers favor. It is
[#235](https://github.com/Carnival-Science/Alicorn/issues/235), which is deferred
pending the WebGPU promotion and SDL_GPU retirement (#211, #212): the
optimization is not to be duplicated in SDL_GPU without a production regression
or an extended support period. These measurements show neither. The WebGPU
compositor already retains its meshes.

## #170: damage-region repaint

The `damage_floor` case measures the least a damage repaint could cost: the
smallest surface drawn over a persistent frame, then a full-target blit. It does
no damage tracking and replays nothing under the damaged area, so a real
implementation costs more.

| GPU busy p50 ms | Damage floor | Full redraw, Scratchpad | Full redraw, dense |
|---|---|---|---|
| 1× | 0.09 | 0.26 | 0.44 |
| 2× | 0.25 | 0.50 | 0.75 |

At 2× the floor is already half a Scratchpad redraw. The most a damage repaint
could save is 0.25 ms there and 0.50 ms on dense text, which is 3% and 6% of a
120 Hz frame. Against that it needs a window-sized persistent texture (9.8 MB for
this window at 2×), its resize and device-loss lifetime, and correct old and new
bounds for every effect. **NO-GO** on Metal, as a judgment that the absolute
saving is too small for that cost. Power was not measured and could argue
otherwise. A GPU that is not tile-based could weigh load, store and blit
differently; D3D12 was not measured.

## #171: remaining audit

| Final build, 2× | Scratchpad | Dense |
|---|---|---|
| Paint commands / runs | 191 / 120 | 301 / 300 |
| Solid / text draw calls | 77 / 98 | 151 / 150 |
| Solid upload per frame | 715 KB | 33 KB |
| Bounds area over target area | 1.80 | 2.91 |

- A run ends where the pipeline changes (solid, text, icon, image), which painter
  order requires. A render pass now ends only for custom geometry and retained
  effects.
- Bounds area is an upper estimate of overdraw. At the measured GPU times,
  removing covered backgrounds is not worth the alpha, clip and rounded-edge
  accounting it needs.
- Compact instancing was already rejected by
  [#104](https://github.com/Carnival-Science/Alicorn/issues/104).

## Glyph atlas uploads on WebGPU

Checked before spending more on the SDL_GPU upload path, because WebGPU is the
renderer being promoted. WebGPU already uploaded only the dirty rectangle after
a page was initialized, in R8 for monochrome pages, while SDL_GPU re-uploads the
whole page as RGBA. But `text_atlas_sync_draw_pages` uploaded a dirty page once
for every draw that used it. It now uploads each page once.

Scratchpad scene, hosted WebGPU on Metal, nine runs of each build:

| Interaction | Atlas uploads | Bytes |
|---|---|---|
| typing, before / after | 100 / 1 | 10,375,168 / 1,048,576 |
| scroll, before / after | 99 / 1 | 10,280,960 / 1,048,576 |

SDL_GPU uploads 4,194,304 bytes once for the same scene.

The first frame, measured offscreen at 960×640 and 2× (50 text draws, 707
glyphs), CPU wall time including the queue flush, median of nine interleaved
runs:

| | Before | After |
|---|---|---|
| Atlas uploads | 50, 6.4 MB | 1, 1.0 MB |
| Upload pass alone | 4.9 ms | 1.4 ms |
| Whole first text prepare | 7.2 ms | 3.4 ms |

- The rendered pixels are identical before and after.
- Encode p50, p95 and p99 of the hosted runs did not move beyond run-to-run
  spread. The saving is on the cold first frame: 45 further typing rebuilds
  added no uploads.
- Metal only. D3D12 and Vulkan were not timed.

Change the SDL_GPU upload path only for a measured consumer bottleneck.

## Metal follow-up

At `791032d4`, changing one of 3,000 primitives saved 2.73 ms of median
CPU work relative to changing all of them. Both cases still issued 3,001
solid draws and uploaded 648,216 bytes. The runtime saves work before
encoding. SDL_GPU still processes the whole grid. This confirms the cost
without establishing that a persistent mesh cache or damage target would
improve an application's frame time. Keep the #171 batching changes and
the #169 and #170 NO-GO decisions.

Apple M1, macOS 27.2.1 (26B131), Metal, Odin `dev-2026-12:709b1cf51`.
Three fresh processes per row, reversing case order for the second round.
Each cell is the median of three process statistics after eight warmups
and 120 measured frames. CPU includes the runtime turn and encoding.
Submit through fence includes waiting. Neither measures scanout or
isolated GPU execution. These are single-machine observations without
load control, unsuitable as regression thresholds.

[Process results](../benchmarks/issue-168-metal-791032d4.csv)

| Case | Scale | CPU p50 / p95 / p99 (µs) | Encode p50 (µs) | Submit through fence p50 (µs) |
|---|---:|---:|---:|---:|
| grid_one 100 | 2× | 134 / 191 / 269 | 99 | 527 |
| grid_all 100 | 2× | 188 / 246 / 286 | 101 | 519 |
| grid_one 1000 | 2× | 1199 / 1382 / 1434 | 846 | 828 |
| grid_all 1000 | 2× | 1960 / 2830 / 3069 | 868 | 901 |
| grid_one 3000 | 2× | 4077 / 4713 / 6694 | 2830 | 1602 |
| grid_all 3000 | 2× | 6803 / 10924 / 12436 | 2721 | 1653 |
| mixed  | 1× | 353 / 1040 / 1211 | 267 | 980 |
| mixed  | 1.25× | 331 / 1107 / 1152 | 244 | 908 |
| mixed  | 1.5× | 362 / 1111 / 1196 | 272 | 957 |
| mixed  | 2× | 355 / 1034 / 1081 | 268 | 985 |

The mixed fixture passed all 24 byte comparisons after controlled device
recreation. This does not simulate a driver failure. Zero Windows memory
counters in the CSV mean unavailable on macOS.

Run from the repository root with native dependencies prepared. Repeat
with grid counts 100, 1000 and 3000 for both grid modes, then mixed at
1, 1.25, 1.5 and 2.

```sh
./tools/build.sh benchmarks/gpu_frame -o:speed --output /tmp/gpu_frame
/tmp/gpu_frame --driver=metal --frames=120 --interaction=grid_one --primitives=100 --scale=2
/tmp/gpu_frame --driver=metal --frames=120 --interaction=grid_all --primitives=100 --scale=2
/tmp/gpu_frame --driver=metal --frames=120 --interaction=mixed --scale=1.25 --recreate=2
```

### Windowed negative result and remaining evidence

```sh
./tools/build.sh benchmarks/workload_matrix --webgpu -o:speed --output /tmp/matrix
/tmp/matrix --workload=scratchpad --interaction=typing --backend=metal --frames=24 --smoke --smoke-hold-ms=2500 --timings
```

Repeat with `--backend=sdl-gpu`, scroll (24 frames) and idle (one).
WebGPU selected Apple M1 but every attempt returned Hidden (81 typing,
78 scroll, 61 idle). All three failed the 15-second smoke deadline with
zero presents. SDL_GPU submitted and retired 21, 1 and 1 frames respectively,
despite 24 descriptions for each active workload. Exclude all six runs
from latency comparisons. Require a visible surface and matched presented
work before comparing. The [earlier macOS lifecycle run](../validation/webgpu-macos-occlusion-retest-2026-12-09.md)
covers recovery separately.

[Linux CI at the same revision](https://github.com/Carnival-Science/Alicorn/actions/runs/51710589507)
passed Vulkan software readbacks and motion checks. Physical Linux timing,
visible input latency, Windows GPU traces and sustained consumer workloads
remain for the [desktop baseline](../webgpu-migration.md) under #211
before #212 removes SDL_GPU. Include actual Punks alongside the synthetic
meters. #292 tracks footprint. No power or cross-framework advantage is
established. #173 remains independent UX work.
