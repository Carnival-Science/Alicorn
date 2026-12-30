# Drawing quality of `ui.canvas`

December 30, 2026. Status: shipped as the only behavior of `ui.canvas`.

**The rule.** An application describes geometry. Alicorn decides how to render it
faithfully at the resolution there is. The simplest call gets the best quality that is
supported, so there is no antialiasing option, and an author never gives a segment
count, a fringe width, a scale or a tolerance.

## What was wrong

Punks' constellation showed rings with steps, a staircase between two samples, and
waveform marks of uneven width. Each had its own cause:

| Seen | Cause |
| --- | --- |
| Stepped diagonal lines | A line was a quad with hard edges. |
| Broken, uneven rings | `ui.polyline` was a row of separate lines, with gaps outside each turn and overlaps inside. Punks built its rings from 32 of them. |
| Square dots | A circle was 16 triangles with hard edges, whatever its size. |
| Uneven waveform marks | Bars were lines at fractions of a pixel, so some covered one pixel and some two. |
| Drawings that change when the window is laid out differently | Panels start on whole pixels, a canvas did not. |

![Before, now, and exact coverage](canvas-rendering-quality/shapes.png)

*Four times enlarged, at 100%. Left: before. Middle: now. Right: exact coverage.*

![Waveforms before and now](canvas-rendering-quality/waves.png)

*A sine, a kick and thumbnail bars. Left: before. Right: now.*

## How it is drawn

Everything is still one retained list of triangles per canvas, in the order described.
No shader, pipeline or render target was added, and there is no multisampling.

- **Strokes** (lines, polylines, rings, arcs, samples) are one connected ribbon: a solid
  lane and a fading one on each side. The fade is as wide as the rows of pixels it
  crosses are apart. That makes every row add up to the exact thickness at any angle.
  A fixed fade of one pixel makes a one-pixel line at 45 degrees 11% too heavy, and it
  flickers when it turns.
- **Large circles** are a fan with a faded rim. The number of pieces follows from the
  radius in physical pixels, for an error of at most a tenth of one.
- **Small circles**, up to 7 pixels in radius, are one quad with a picture of a disc from
  the texture the renderers already had for point markers. Sixteen sizes are stored, each
  pixel the exact area covered.
- **What is level or upright** is put on whole pixels: rectangles, clips, bars, and lines
  and paths that only run along the axes.
- **An envelope** has a column for each physical pixel. Its ends fade as far as the
  outline is steep there, except at a peak, which keeps its exact height. Columns divide
  the sound at fixed places, so scrolling moves the picture by whole pixels and no peak
  changes column.
- **Gradients** cut a stroke into at least eight pieces. Color times a fading edge is not
  linear, and two triangles alone show it.

### Quads, meshes and an analytic shader

A shader that computes coverage for each pixel was considered for circles and rings. It
would need a new vertex layout and pipeline in both renderers. The existing mesh is
within 0.03 rms of exact coverage and the stored discs within 0.02, a difference that is
not visible, so it was not added. A mesh for small discs was, at 48 or more vertices
each, the reason a canvas held only 1,365 circles.

## How it is checked

[`tests/fixtures/canvas_quality`](../../tests/fixtures/canvas_quality/scene.odin) describes
15 scenes with `ui.canvas`, rasterizes the vertices by the rules of Direct3D, and compares
every pixel with a reference of 64 samples per pixel computed from the shapes and not
from triangles. At 100, 125, 150, 175, 200 and 300%:

| Scene, at 100% | rms error before | now | worst pixel before | now |
| --- | ---: | ---: | ---: | ---: |
| Lines at 24 angles | 0.242 | 0.030 | 0.64 | 0.20 |
| Rings, 0.5 to 4 thick | 0.242 | 0.028 | 1.00 | 0.16 |
| Turns of 6 to 174 degrees | 0.293 | 0.025 | 1.00 | 0.39 |
| Arcs | 0.219 | 0.033 | 1.00 | 0.26 |
| Dots, 0.5 to 3.7 in radius | 0.202 | 0.015 | 0.59 | 0.08 |
| Gradient lines | 0.170 | 0.018 | 0.54 | 0.25 |
| Constellation | 0.229 | 0.024 | 1.00 | 0.11 |

The light of each scene is within 0.6% of what it should be; the constellation had been
9% too dark. Other tests check against arithmetic: thickness at 45 angles, a line turning
through 180 degrees, circles drifting an eighth of a pixel per frame, a ring growing, a
cluster zoomed, a dense sound scrolled under a still view, the height of a single peak,
and rules and clips on whole pixels.

[`testui/capture/webgpu`](../../testui/capture/webgpu/canvas_quality_test.odin) then checks
that WebGPU and SDL_GPU draw what the vertices say on the graphics card at hand, within
the rounding of a corner. It does not ask for identical pixels.

To see the scenes, run the fixture's tests with `-o:speed -define:CANVAS_REPORT=<directory>`.

## What it costs

Windows, RTX 2080 SUPER, WebGPU on D3D12, 3,840 by 600 pixels, optimized. The least of 36
rounds, with every drawing changed in each. GPU time is the time to finish 20 passes,
divided by 20, less that of an empty window; it is not a timestamp query.

| Drawing | Vertices | Uploaded | Describe and build | Upload | GPU |
| --- | ---: | ---: | ---: | ---: | ---: |
| Two rings of 18 | 1,152 | 41 KB | 27 µs | 33 µs | 2 µs |
| 200 markers | 1,200 | 42 KB | 47 µs | 42 µs | 3 µs |
| 1,000 markers | 6,000 | 211 KB | 138 µs | 56 µs | 5 µs |
| 10,000 markers | 60,000 | 2.1 MB | 1,210 µs | 355 µs | 30 µs |
| 40 thumbnails | 9,600 | 338 KB | 131 µs | 199 µs | 10 µs |
| A waveform 3,840 wide | 69,120 | 2.4 MB | 617 µs | 337 µs | 28 µs |

Lines take more vertices than before (42 for 6) and small circles fewer (6 for 48).
A canvas may now hold 262,144 vertices in place of 65,536. The limit is counted before
anything is uploaded, and a primitive is drawn whole or not at all.

An unchanged canvas is not built, uploaded or submitted. A canvas is uploaded whole when
it changes, so what moves belongs on its own: with a wave, 1,000 points, a playhead and a
selection on four canvases, moving the playhead or the selection uploads only that one.
`test_only_what_moves_is_uploaded` guards this.

## Limits

- Where a stroke folds back almost onto itself, one pixel at the end of the shorter side
  can be missed, and a translucent stroke is a little too light or heavy in the crook.
- A dot with a radius under half a pixel is up to 3% off its light.
- Run on one graphics card, with both renderers on Direct3D 12 and on Vulkan. Not run:
  Metal, other cards, and a browser. They draw the same vertices with the same shaders as
  before; only the size of the marker texture changed.
- `ui.geometry_surface` keeps its own geometry and its hard edges.
