# Issue #164: canvas investigation

Issue #164 now records two separate investigations. The first, completed in
November 2026, asked whether applications needed a new low-level GPU capability.
The issue has reopened for a second question: whether ordinary custom drawing
can use Alicorn's description, retention, stale verification, and scheduling
model. The first result remains valid and is not being rerun as the new question.

## Investigation 1: low-level GPU canvas capability (completed)

### Decision

**NO NEW PUBLIC CORE API.** Existing retained geometry surfaces express the dogfood workload, preserve ordinary Alicorn layout and slider semantics, survive resize/DPI changes, and participate in the host's render-target effect path. A host-private callback can reduce CPU geometry work, uploads, and passes, but it duplicates GPU resource ownership inside the application boundary. The measured bottleneck belongs in Alicorn's native retained renderer, not in a public raw-GPU callback.

The follow-up worth considering is a renderer-local cache keyed by geometry resource generation, payload revision, resolved bounds/clip, and scale, or an equivalent retained mesh arena. It could keep unchanged waveform peaks on the GPU while updating only a moving playhead. That would preserve the current public API and host ownership. This experiment does not implement that renderer optimization.

### Existing API and dogfood

The selected workload mirrors Punks' waveform timeline in `punks-standalone/odin/waveform.odin` and `library_view.odin` (`WAVEFORM_BARS = 512`): a bounded peak envelope, a filled-circle playhead, a progress fill, a focused outline, and an ordinary slider overlaid in the same layout cell. The Alicorn fixture runs two timelines at once. The fixture reproduces Punks' public composition and update pattern; it does not instrument or launch the Punks executable.

Alicorn already provides the relevant boundary:

- `runtime/gpu_surface_api.odin` declares a layout-owned `gpu_geometry_surface`.
- `runtime/gpu_surface.odin` copies bounded, surface-local geometry into runtime storage, assigns payload revisions, rejects oversized or stale updates, and exposes resolved logical bounds, clip, and pixel dimensions through `gpu_surface_context`.
- `runtime/layout_widgets.odin` and `runtime/input.odin` provide the ordinary slider's range semantics, pointer capture, keyboard behavior, and accessibility representation.
- `native/sdl_gpu/surface.odin` turns retained geometry commands into GPU vertices and draws each command in its own pass. `Native_Surface_Renderer` currently has one `mesh_fingerprint`, one vertex list, one GPU vertex buffer, and one transfer buffer shared across all geometry surfaces. Alternating an unchanged peak surface and a changing playhead therefore rebuilds/uploads each layer on every frame.
- `native/sdl_gpu/effects_compositor.odin` captures retained paint prefixes for the existing render-target blur path.

The prototype custom pass is private validation code in `native/sdl_gpu/gpu_canvas_validation.odin`. It is invoked synchronously by the host, receives the current command buffer only as a borrowed call argument, and is never exposed to application code. Static peak buffers are owned and destroyed by the host after the last-use fences retire. This validates a best-case host implementation; it does **not** establish a safe public callback or frame-token contract.

### Method

Run on Windows with the optimized native fixture:

```powershell
.\tools\native_sdl_gpu.ps1 -GpuCanvasValidation -Speed
```

The selected SDL GPU backend was Direct3D 12 and the offscreen target format was `B8G8R8A8_UNORM`. The fixture compares the retained geometry path with the private host-pass prototype using identical waveform geometry and output dimensions. It includes two simultaneous waveforms, independent seek sliders, 512 peak columns per waveform, and a separately updated playhead.

The fixture includes the waveform bars, Punks-style filled-circle playhead, progress fill, focused outline, and slider in each canvas. It also checks exact pixel readback, a same-runtime resize, a retained blur/render-target effect, 128 coalesced producer updates, a hidden 250 ms idle interval, 64 synthetic pointer-to-app-value samples, and three submitted frames whose GPU buffers are released only after their fences complete. Benchmark samples alternate the retained and host-private pass paths for 64 frames at 100% scale. The optimized executable was run three times; the table reports the median of the three per-run p95s and p99s.

### Results

#### Correctness and lifecycle

| Check | Result |
| --- | --- |
| Two simultaneous canvases | Pass |
| Pixel comparison at 100%: 640 x 400 | 0 differing channel bytes; maximum delta 0 |
| Pixel comparison at 125%: 720 x 440 logical, 900 x 550 physical | 0 differing channel bytes; maximum delta 0 |
| Pixel comparison at 150%: 800 x 480 logical, 1200 x 720 physical | 0 differing channel bytes; maximum delta 0 |
| Pixel comparison at 200%: 640 x 400 logical, 1280 x 800 physical | 0 differing channel bytes; maximum delta 0 |
| Resize the same runtime to 720 x 440 at 125% | 0 differing channel bytes; slider semantics retained |
| Retained blur/render-target composition | 0 differing channel bytes between implementations |
| Rapid producer updates | 128 accepted; static peak revision unchanged; latest playhead pixels equal; no UI description requested |
| Accessibility/input fallback | Ordinary `.Slider` remains the input owner with range 0–1 and step 0.01; both implementations produced the same value |
| Hidden static idle | 250 ms wait; 0 persistent allocations; no frame requested; 0 custom-pass invocations |
| Shutdown with GPU work in flight | 3 frames submitted; buffers released after all fences completed |

The DPI cases render into offscreen targets rather than changing the Windows monitor's desktop scaling. The additional resize case changes the existing runtime viewport and presentation scale before rebuilding layout. The effect case wraps each path in Alicorn's existing retained blur compositor; it does not require an application-facing GPU callback.

#### Optimized Windows benchmark

Times are host wall-clock nanoseconds. “Submit-to-fence” includes the CPU wait for SDL's GPU fence and is not GPU execution time.

| Metric | Retained geometry | Private cached-peak pass |
| --- | ---: | ---: |
| Producer update p95 / p99 | 1.0 / 1.0 µs | 0.3 / 3.3 µs |
| CPU encode p95 / p99 | 58.8 / 75.8 µs | 22.9 / 31.9 µs |
| Submit-to-fence p95 / p99 | 153.3 / 538.6 µs | 116.1 / 513.5 µs |
| Vertex uploads per frame | 4 | 2 |
| Vertex bytes uploaded per frame | 227,232 B | 5,184 B |
| Geometry render passes per frame | 4 | 2 |
| Extra persistent peak GPU buffers | 0 B | 222,048 B |
| One-time static peak upload | 0 B | 222,048 B |

The private path cuts this fixture's per-frame vertex upload by about 44x and halves its geometry passes. It adds about 217 KiB of requested GPU buffer storage for the two cached peak meshes. These byte counts exclude CPU geometry payloads, driver allocation metadata, pipeline objects, and allocator overhead.

The 64-sample synthetic pointer-to-app-value trace had three-run median p95/p99 of 44.2 / 108.0 µs for the retained path and 44.7 / 74.7 µs for the callback path. Both use the same ordinary Alicorn sliders; these values include synthetic `process_pointer` calls and UI re-description, and do not measure physical device-to-photon latency. The renderer choice is not on the input path, so these small-sample differences are not evidence for a callback API.

### Limits and interpretation

The current SDL3 Odin binding exposes no portable GPU timestamp queries, so this experiment cannot report GPU execution p95/p99. Submit-to-fence timing is useful as an end-to-end queue/driver signal but remains noisy and can include scheduler delays: across the three runs, p99 ranged from 384.5 to 586.0 µs for retained geometry and 499.7 to 564.1 µs for the callback. The ranges overlap, so this experiment does not establish a stable end-to-end GPU latency improvement. The benchmark is one Windows D3D12 machine, one waveform workload, 64 frames per run, and two canvases; it does not generalize to every GPU backend or canvas workload.

The fixture reproduces Punks' public waveform composition and bounded update pattern; it does not instrument the Punks executable itself. Pointer traces are synthetic runtime events. Device loss, separate GPU devices, native multi-window lifetime, and video/image workloads were not part of this experiment. The reported p95/p99 values are the median of each run's percentile across three optimized executions; submit-to-fence includes a CPU wait for the fence and is not a GPU timestamp.

The result is sufficient to reject a general app-owned GPU callback for this use case: the application does not need new rendering semantics or ownership to build the waveform. The strong performance delta points to the single shared native geometry mesh cache as the more direct optimization target. Keep GPU canvases within retained layout and host-owned composition, and pursue a backend-local retained-geometry cache as a separate measured change if real workloads still need it.

## Investigation 2: described drawing (reopened 2026-12-28; results 2026-12-29)

This is a P0 architectural experiment, prioritized ahead of automatic region
recommendations and most remaining performance research. It is not a v0.3.0
release gate.

### Decision

**GO for described drawing.** `ui.canvas` stays experimental, and is where ordinary
custom graphics should start. `ui.geometry_surface` stays for data that changes without
a description. The answer to investigation 1 does not change: no public GPU pass or
callback. Text, images and pointer targets on a canvas are separate questions that need
their own consumer.

### Revised question

Can custom drawing participate in Alicorn's ordinary description, retention,
verification, and scheduling model without application-managed cache
invalidation?

This is not another test of whether applications need a low-level GPU callback.
The previous NO-GO remains the answer to that question: existing retained
geometry can express the workload, and the private host pass's upload/pass
reduction did not establish a stable end-to-end latency improvement. The new
investigation can keep the renderer unchanged. Its subject is whether an
application can describe desired drawing with ordinary procedures and data and
have Alicorn own identity, retained command storage, change detection, geometry
invalidation, GPU resource lifetime, clipping, scaling, paint order, stale
verification, and presentation scheduling.

Proposed API sketches are experimental, not current public API:

```odin
waveform :: proc(ctx: ^ui.UI, peaks: []Peak) {
    if canvas := ui.canvas(ctx, "waveform", height=66); canvas.open {
        for peak, i in peaks {
            x := f32(i) / f32(len(peaks))
            ui.line(&canvas, {x, peak.low}, {x, peak.high}, color=ui.accent(ctx))
        }
    }
}
```

### Resolve size without a discovery frame

Compare three approaches:

| Approach | Advantage | Concern |
| --- | --- | --- |
| Normalized drawing coordinates | Simple inline authoring | Resolution-dependent sampling is harder |
| Drawing procedure evaluated after layout | Exact final dimensions | Callback ownership and data lifetime |
| Described primitives resolved during layout or paint | Direct authoring | More complex retained representation |

Start with normalized drawing and a size-aware alternative; both should lower
to the same retained representation. A resized waveform must render correctly
on the first applicable frame; the application must not request an extra
description to discover its finalized size. Measure CPU command construction
independently from geometry uploads, because comparing commands may prevent
uploads while still rebuilding every command.

### Deliberately small drawing vocabulary

| Primitive | Immediate consumer |
| --- | --- |
| Line | Waveforms, playheads, grids |
| Polyline | Envelopes and automation curves |
| Rectangle | Selection ranges and meters |
| Circle | Control points and markers |
| Text | Axis labels and measurements |
| Image | Thumbnails and artwork |
| Clip | Waveform and timeline viewports |
| Transform | Pan and zoom |

Do not introduce arbitrary shaders, custom render passes, or direct GPU command
buffers in this experiment.

### Described drawing and direct updates

Keep two complementary paths:

| | Described drawing | Direct updates |
| --- | --- | --- |
| Intended use | Ordinary custom graphics | High-frequency producers |
| Author supplies | Desired drawing | Updated resource payload |
| Change detection | Alicorn | Explicit producer update |
| Example | Waveform, graph, timeline background | Playhead, live meter, spectrum |

In Punks, the waveform is mostly static and the playhead moves continuously.
Moving the playhead must not rebuild or upload thousands of stationary waveform
segments. Preserve a direct resource-update fast path where the producer already
has independently produced high-frequency data. Benchmark command construction
and uploads separately for both paths.

### Stale-drawing verification

The described canvas must participate in the same stale-description process as
ordinary controls. Deterministic regressions should cover:

| Mutation | Expected result |
| --- | --- |
| Bar height changes from 0.2 to 0.9 | Detect stale retained output |
| Waveform changes with identical dimensions | Detect |
| Theme color changes | Detect |
| Clip changes | Detect |
| Transform changes | Detect |
| Drawing order changes | Detect |
| Identical drawing is described again | No finding |
| Canvas is removed | No retained visible output |
| Hidden canvas becomes visible | Show the current drawing |
| Device is recreated | Restore retained drawing |

An eventual diagnostic should identify the canvas, source location, first
differing command, and expected versus retained values. Alicorn can verify a
reproducible description or independently observable expected state. It cannot
infer an intended new value from arbitrary application-owned data when the
application never describes it or submits a new direct payload.

### Punks acceptance benchmark

Use Punks as the primary acceptance consumer. Measure application
responsibilities removed as well as field count: legitimate zoom, pending seek
acknowledgements, and audio transport synchronization remain application policy.
Before considering a stable public API, validate a second, different consumer
such as an Acetate timeline, equalizer graph, or automation editor.

Acceptance workloads include one waveform; reference and candidate waveforms;
30 visible result thumbnails; rapid selection through the real library; zoom
and pan; continuous resize; theme switching; 100%, 125%, 150%, and 200% scale;
device loss and recovery; and headless capture. Preserve seeking and keyboard
behavior and the accessibility slider contract. Target zero manual geometry
redraw predicates, zero application-cached theme colors or surface dimensions
for invalidation, and zero application-managed geometry lifetime for ordinary
described drawing. During playback, unchanged waveform geometry should upload
zero times. Idle presentation and idle application descriptions should both be
zero, memory should remain bounded, and representative performance should stay
within 5% of the baseline. Aim for at most 12 waveform state fields, while
reporting which remaining fields are legitimate product state.

Keep the experiment out of the v0.3.0 release gate. Do not combine it with the
separate motion evaluation for disappearing controls; otherwise performance
and regressions cannot be attributed cleanly. The next public API decision
depends on the Punks result and a second consumer.

### Results (2026-12-29)

**Answer: yes, for the vocabulary built here.** Two applications describe their
drawing and contain no redraw condition, retained geometry or copy of a theme color
or size. The renderer changed only to paint triangles and the author's order.
`ui.canvas` stays experimental.

Design, in `runtime/gpu_surface_drawing.odin`:

- A canvas records commands during the description. The runtime copies them, keeps
  them when they equal the retained ones, and builds geometry after layout.
- A position is `at*size + logical`. The normalized part follows the canvas and the
  logical part holds margins, so both sizing approaches share one representation and
  no callback outlives the description. The first frame at a new size is right, and
  a resize does not ask for a description.
- `ui.canvas_waveform` is the size-aware command: it chooses columns after layout.
- Clips cut lines and circles on the CPU into triangles, so a clip adds no pass.

**Stale verification.** Each required mutation is a regression in
`runtime/gpu_surface_drawing_test.odin`, in and out of a reused region. The report
names the canvas, its source, the first differing command and both values. Alicorn
cannot find a stale direct update, or data that no description read.

**Cost of describing identical data** (Windows, `-o:speed`,
`benchmarks/described_canvas`, typical of three runs; nothing uploads in any row):

| Waveforms, 512 bars each | Direct update | `ui.canvas_waveform` | One `ui.line` per bar |
| --- | ---: | ---: | ---: |
| 1 | 1.4 us | 1.5 us | 7.2 us |
| 30 | 5.1 us | 8.4 us | 183 us |

A direct cursor update costs about 78 ns in every column. The third column is the
finding to keep: change detection stops uploads, not command construction.

**Punks** (deck waveform, playhead, reference strip and thumbnails):

| Target | Result |
| --- | --- |
| At most 12 waveform state fields | 10, from 34. All are seek, zoom or drag state |
| No redraw predicates, cached colors, cached sizes or geometry lifetime | Met; 109 fewer lines overall, counting a new test |
| No waveform upload while the playhead moves | Met; the peaks revision holds during playback and a drag |
| Within 5% | Met with a 512-peak waveform: 195 us against 194 us for one description with 40 thumbnails. Missed with a fully analyzed 65,536-peak file: 206 us against 192 us, 7%. Medians of alternating runs |
| Seeking, keyboard and slider accessibility | Existing tests pass unchanged in intent |
| Idle descriptions | None, by test |

The first port drew each thumbnail as 48 rectangles and was 20% slower. Comparing
commands by bytes brought that to 13%, and one `ui.canvas_waveform` per thumbnail
removed the rest.

Those 14 us copied and compared 256 KB of peaks on every description. A canvas now
compares peaks with the ones it retains and copies only what changed, so the cost left
is one comparison. It still grows with the source peaks, at a fixed size on screen
(two runs, one description with a moving playhead):

| Canvases | Peaks each | Description |
| ---: | ---: | ---: |
| 1 | 512 | 1.5-1.8 us |
| 1 | 4,096 | 1.7-2.3 us |
| 1 | 65,536 | 6.4-8.1 us |
| 1 | 1,048,576 | 79-82 us |
| 2 | 65,536 | 12-14 us |
| 40 | 128 | 10 us |

The playhead is a description too, because Punks already describes on each position
event. An application that moves a cursor without describing should keep a
`ui.geometry_surface` for it.

**Final comparison (2026-12-30).** Both versions of Punks against the same current
Alicorn, nine alternating runs of 600 descriptions each, one 65,536-peak waveform and
40 thumbnails: 204.5 us described, 193.3 us with application-managed redraws (medians
of p50). That is 5.8%, or 11 us of a 16.7 ms frame, so **the 5% target is missed for the
largest waveform** and met for a small one. About 7 us of it is comparing 256 KB of
peaks, which is what finds a changed sound at the same size. The alternative is a
revision number that the application must remember to raise, which is the bookkeeping
this removed. It stays as it is.

A canvas whose drawing changes on each of 6,000 descriptions holds the same memory at
the end as after the first 1,000 (`test_drawing_memory_is_bounded`).

**Second consumer.** [Equalizer](../../examples/23_equalizer/README.md) draws a curve,
grid and markers with a zoom transform and a clip.

| Workload | Evidence |
| --- | --- |
| 100, 125, 150 and 200% scale; paint order | WebGPU pixels |
| Recreated device | Identical WebGPU pixels on a new device; a lost device in a live window was not tried |
| Resize | Runtime and Equalizer tests, one step at a time; no continuous live resize |
| Theme color change | Runtime test; Punks themes were not switched live |
| Zoom and pan; headless capture | Punks tests and its 29 capture scenes |
| Rapid selection in a real library | Not run; only the generated fixture library was used |
| Memory over a long session | Bounded by test over 6,000 changing drawings; no hours-long session |

**Not built:** text and images on a canvas. Neither consumer needed them, and both
overlay controls instead.

**Geometry budget.** The first version dropped everything past 8,192 vertices and only
counted it. A canvas now holds 65,536, and passing that is a hard error that names the
canvas, its source line, the first dropped command and the number dropped. Every
`testui` turn fails on it.

- A larger limit was chosen over splitting a drawing into batches. The WebGPU renderer
  already sized its buffer to the drawing, and SDL_GPU grows its shared buffer the same
  way, so batches would add draw calls and ordering rules without drawing more.
- Direct updates keep the 8,192 limit. They already return `false` when they do not fit.
- Thousands of markers still need the compact points of #201.

**Closed (2026-12-30).** The question is answered and `ui.canvas` stays experimental.
What is left are separate questions, each with its own issue: [interactive
regions](https://github.com/Carnival-Science/Alicorn/issues/339), [motion inside a
canvas](https://github.com/Carnival-Science/Alicorn/issues/340), and [text and
images](https://github.com/Carnival-Science/Alicorn/issues/341) once a consumer cannot
overlay controls. Waveforms at display resolution were delivered in `b2a1dae5`; what
remains of that is [its own issue](https://github.com/Carnival-Science/Alicorn/issues/342).
