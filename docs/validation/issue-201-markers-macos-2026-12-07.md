# Issue #201: dense retained point markers on Metal

Apple M1 MacBook Air, macOS 27.2.1, 2026-12-07. SDL_GPU `metal` driver.
Completes the Metal half of the
[Windows record](issue-201-markers-windows-2026-11-20.md).

## Readback, budget and overflow

`tools/validate_point_markers.sh --driver=metal` passes all 32 readback cases
(1,280 and 1,920 px, 3x3 and 4x4, 1x/1.25x/1.5x/2x), both edge-clipping checks,
the 128-1,365 marker sweep, and atomic rejection of 1,366, 10,000 and 100,000
markers with the accepted payload preserved. Vertex counts, upload bytes (640
markers + 639 lines: 276,264 bytes per revision), one persistent allocation per
payload replacement and no idle work match the Windows results.

### Fixture correction

The fixture sampled the runtime's default root backdrop, which became dark in
`1dbd589e`. Its tolerance is a byte delta, which grows with the distance between
backdrop and white ink: the 1x 3x3 case had drifted from 5 to 28 against a limit
of 28 with the same marker coverage. The fixture now paints its own backdrop
(199, 209, 229), and Metal reads the same mean deltas as D3D12.

## Comparison with Audacity's wxWidgets

The references are drawn by the wxWidgets 3.1.3 (wxOSX/Cocoa) package that an
Acetate build links, captured with `tools/wx_reference.sh`. Unlike the Windows
captures they reproduce the state `WaveformView` leaves the DC in:

- the 1px sample pen is selected along with the sample brush;
- graphics-context antialiasing is off;
- coordinates are logical, on a content-scaled backing.

### The pen changes the marker size on macOS

CoreGraphics strokes half a pixel outside the rect, so a `tickSize` of 3 covers
4x4 logical pixels and a `tickSize` of 4 covers 5x5. At Audacity's
3px-per-sample threshold, neighboring dots on a flat run merge into a solid
band. wxMSW keeps the ellipse inside the rect, which is why the Windows record
needed no adjustment.

Sending `diameter = tickSize` on macOS therefore draws visibly smaller dots:
area 0.30-0.73x of wx, and 11 of 16 cases outside the comparison tolerances.
This is the host's mapping, not the renderer: Alicorn draws the center and
diameter it is given. A host matching macOS Audacity should send:

```text
center   = (rect.x + tickSize/2, rect.y + tickSize/2)    // not integer division
diameter = tickSize + 1                                  // logical units
```

With that mapping (`--marker-mapping=stroked`), all 16 cases pass:

| case | area ratio min/max | centroid delta max (px) | mean coverage delta max | GPU AA px |
| --- | --- | ---: | ---: | ---: |
| 1280px 3x3 @1.00x | 0.83 / 0.85 | 0.74 | 0.156 | 0 |
| 1280px 4x4 @1.00x | 0.88 / 0.88 | 0.74 | 0.142 | 30 |
| 1280px 3x3 @1.25x | 0.80 / 0.83 | 0.42 | 0.117 | 27 |
| 1280px 4x4 @1.25x | 0.77 / 0.81 | 0.13 | 0.145 | 28 |
| 1280px 3x3 @1.50x | 0.81 / 0.84 | 0.25 | 0.117 | 42 |
| 1280px 4x4 @1.50x | 0.89 / 0.91 | 0.12 | 0.073 | 94 |
| 1280px 3x3 @2.00x | 0.91 / 0.92 | 0.04 | 0.062 | 42 |
| 1280px 4x4 @2.00x | 0.94 / 0.95 | 0.06 | 0.039 | 44 |
| 1920px 3x3 @1.00x | 0.71 / 0.85 | 0.86 | 0.190 | 0 |
| 1920px 4x4 @1.00x | 0.81 / 0.88 | 0.78 | 0.158 | 30 |
| 1920px 3x3 @1.25x | 0.77 / 0.83 | 0.42 | 0.122 | 26 |
| 1920px 4x4 @1.25x | 0.71 / 0.81 | 0.34 | 0.170 | 24 |
| 1920px 3x3 @1.50x | 0.77 / 0.84 | 0.40 | 0.131 | 43 |
| 1920px 4x4 @1.50x | 0.83 / 0.91 | 0.40 | 0.103 | 90 |
| 1920px 3x3 @2.00x | 0.89 / 0.92 | 0.14 | 0.067 | 44 |
| 1920px 4x4 @2.00x | 0.93 / 0.95 | 0.14 | 0.042 | 46 |

- **Size.** Alicorn's disc has slightly less area than the stroked CoreGraphics
  dot, most at 1x.
- **Antialiasing.** wx produces no partially covered pixels in any case.
  Alicorn's edges are antialiased wherever the disc does not land on whole
  pixels. This is a deliberate difference.
- **Overlap.** Both renderers cover the column shared by neighbors in all cases.
- **Clipping.** Both edge probes are visible and clipped in both images; the
  visible area is 7.3-31.7 coverage units for Alicorn and 10-36 for wx.
- **Fractional DPI.** macOS scales logical geometry itself, so no device-pixel
  rounding by the host is needed. 1.25x and 1.5x are synthetic backings; Macs
  ship 1x and 2x.

Acetate's wx-presented bridge already draws its marker payload with a pen, so
its dots keep Audacity's footprint. The mapping above matters when a GPU
presenter draws the payload.

## Timing

CPU wall time, p95, range over three runs:

| case | update | encode | submit-to-fence |
| --- | ---: | ---: | ---: |
| 640 markers + 639 lines | 11-20 µs | 105-315 µs | 558-791 µs |
| 128 markers | 2-5 µs | 61-265 µs | 666-882 µs |
| 512 markers | 5-12 µs | 74-252 µs | 705-889 µs |
| 1,024 markers | 8-17 µs | 84-250 µs | 555-914 µs |
| 1,365 markers | 12-47 µs | 93-415 µs | 629-1,017 µs |

One of the three runs was slower throughout and supplies each upper bound.

GPU execution time, from `tools/point_marker_gpu_time.py`: the union of the
GPU's vertex, fragment and blit intervals for each command buffer in an Xcode
Metal System Trace, 64 frames per case, range over three traces:

| case | GPU busy p50 | GPU busy p95 |
| --- | ---: | ---: |
| 640 markers + 639 lines | 104-108 µs | 105-115 µs |
| 128 markers | 66-70 µs | 68-74 µs |
| 512 markers | 77-85 µs | 78-87 µs |
| 1,024 markers | 93-101 µs | 95-108 µs |
| 1,365 markers | 108-116 µs | 109-121 µs |

Each frame includes the target clear and the vertex upload. The sweep's targets
are as wide as the marker count, so its cases do not share a pixel count.

For scale, drawing the same dots alone into a `wxMemoryDC` takes 4.9-10.6 ms
p95 for 429-642 ellipses. That measures wx's CPU rasterizer, not an Audacity
repaint, and is not directly comparable with the GPU figures.

## Acceptance

| issue #201 criterion | status |
| --- | --- |
| Dense 1,280/1,920 px batch with lines under the budget | Met (D3D12, Vulkan, Metal). |
| Readback against wx ellipses at 1x-2x | Met on wxMSW and wxOSX, with the per-platform mapping above. |
| CPU/GPU p95, bytes, allocations, idle on Metal and D3D12 | Met on Metal. **D3D12 GPU execution time is still unmeasured**; its CPU figures, bytes, allocations and idle work are in the Windows record. |
| Atomic bounded overflow | Met. |
| Presentation only | Unchanged. |

The remaining item needs Windows hardware: a PIX or GPUView capture of
`tools/validate_point_markers.ps1`.

Raw log:
[`raw/issue-201-markers-metal-2026-12-07.txt`](raw/issue-201-markers-metal-2026-12-07.txt).

## Reproducing the comparison

```sh
tools/validate_point_markers.sh --driver=metal --emit-wx-scenes=out/wx-scenes
tools/wx_reference.sh --wx-config <wx>/bin/wx-config --wx-prefix <wx> \
    --rpath <each dependency lib dir> out/wx-scenes out/wx-reference
tools/validate_point_markers.sh --driver=metal --wx-reference=out/wx-reference \
    --marker-mapping=stroked
python3 tools/point_marker_gpu_time.py
```

`<wx>` is the `wxwidgets` Conan package folder of an Acetate build.
