# Issue #247: Compound shapes and geometry-relative visuals

November 29, 2026 · Source review at Alicorn `767ede0`; Punks `main` at
`530392134b0d85eaac93a3ef2a1168eb70bb0a2c`.

Tried again on December 30, 2026 with `ui.canvas`, with the same result: see the
[last section](#reopened-december-30-2026-the-same-shapes-on-uicanvas).

## Decision

**NO-GO for a general compound-shape or boolean-geometry API now.** Existing
semantic surfaces and bounded shape primitives express the current knob,
meter, selector, focus, and layered-handle examples. The proposed Punks rotary
control is not present in the current application: its audition volume remains
a conventional linear `ui.slider_f32`. There is no second real consumer or
measured workload showing that union, subtraction, intersection, or a compound
path would remove meaningful complexity or cost.

Keep [#247](https://github.com/Carnival-Science/Alicorn/issues/247) open as a
research trigger. Revisit it when a real component demonstrates a specific
shape operation that cannot be expressed cleanly with the current public
primitives and when the benefit can be compared against layered surfaces.
No runtime or renderer changes are proposed by this report.

## Existing authoring covers the cited examples

`Surface_Shape` already includes rectangles, per-corner rounded rectangles,
circles, open arcs, and cubic Bezier strokes. Arc and Bezier coordinates are
normalized to their retained surface bounds; circles scale from the surface
bounds. Every semantic surface remains a normal layout owner with its own
theme role, stroke, clipping, and paint order. See
[`runtime/paint_types.odin`](../../runtime/paint_types.odin#L123) and
[`runtime/style_surface.odin`](../../runtime/style_surface.odin).

- **Concentric knob:** [Example 14](../../examples/14_shape_primitives/main.odin#L45)
  uses one circular Button owner, a focus-ring surface, a face, and a center
  surface. The renderer and accessibility contract remain separate from the
  visual layers.
- **Meter and curved connection:** the same example uses one normalized Arc
  and one Cubic Bezier stroke. Neither requires an app-authored mesh.
- **Selector and indicator:** the [third-party Segmented Control](../../examples/12_custom_segmented_control/segmented/segmented.odin#L309)
  gives its selected marker a stable surface owner and animates opacity and
  translation through `ui.motion`. Track, segment faces, focus frame, hover
  overlay, and marker stay independently themeable and retain their visual-part
  relationships.
- **Punks today:** the current upstream
  [audition volume row](https://github.com/samanshaiza004/punks/blob/530392134b0d85eaac93a3ef2a1168eb70bb0a2c/punks-standalone/odin/library_view.odin#L810-L829)
  uses a linear slider and percentage label. A rotary control would be a new
  product decision, not an existing consumer to extract around.

These examples deliberately use multiple retained surfaces. That keeps
appearance, selected/hovered visibility, motion, and hit/semantic ownership
independent. Combining them into a single geometry value would not simplify
those contracts.

## What a compound API would need to promise

The examples in #247 mix two distinct ideas:

1. **Layered composition** — draw several ordinary surfaces in order. Existing
   source-over composition already handles this and preserves per-part styling.
2. **Geometric boolean operations** — compute a union, subtraction, or
   intersection before painting. This is a different rendering contract.

A transparent overlay cannot subtract a hole from earlier paint: ordinary
source-over leaves the earlier pixels visible. Painting a patch in the
background color only simulates a hole for a known, opaque, uniform backdrop;
it fails with gradients, translucent content, or nested surfaces. A true
cutout therefore needs a defined fill rule and mask/clip or tessellated-hole
semantics, including antialiasing at shared edges. Union of translucent shapes
also differs from layered source-over because overlap alpha is applied twice.

Visual geometry must remain distinct from clipping and interaction geometry.
The existing circular Button option changes pointer targeting only and keeps
layout and accessibility bounds rectangular. A new compound visual must not
silently change hit testing, semantics, focus, or clipping.

## Cost evidence and limits

The committed [#110 Windows validation](../validation/issue-110-shapes-windows-2026-11-20.md)
already measures the current primitive path. At 64×64 logical bounds and 2×,
Circle fill+stroke emits 2,592 vertices, Arc stroke 1,452, and Bezier stroke
1,740. They remain within bounded CPU tessellation and use the existing solid
surface rendering path. The report records one retained draw slot per surface
and no added shader, texture, pass, or scheduler. Its benchmark shows the
geometry-generation and upload cost of curved surfaces, but it does not
compare a compound implementation against a real dense control workload.

The renderer batches adjacent surface commands in stream order, while each
surface still contributes its own bounded mesh and draw record. Combining
layers might reduce records in a sufficiently dense scene, but no current
consumer demonstrates a material frame cost or a source-complexity reduction
that justifies the added geometry and renderer contract.

The existing `gpu_geometry_surface` path remains available for bounded,
application-authored geometry when semantic-surface shapes are insufficient.
It is intentionally lower-level and does not pretend to provide compound
semantic-surface styling. The prior [#104 SDF investigation](../validation/issue-104-phase-a-2026-11-22.md)
rejected a general SDF renderer; this report provides no new evidence to reopen
that decision.

## Revisit criteria

Reopen implementation research only when both of these are true:

- At least two real controls or applications need the same specific operation
  (for example, a true backdrop-preserving hole), and the existing Circle, Arc,
  Bezier, per-corner, layered-surface, and retained-geometry paths are
  demonstrably awkward or insufficient.
- An A/B prototype shows a meaningful authoring or runtime improvement,
  including CPU geometry generation, command/draw records, GPU upload/encode,
  p95/p99, memory, DPI/backend pixel behavior, and unchanged/transform-only
  retained frames.

Until then, use existing primitives and keep shape, clip, and hit-region
contracts explicit. Do not add generic CSG, SVG/path parsing, arbitrary SDFs,
or a universal compound-component framework to satisfy hypothetical future
controls.

## Reopened December 30, 2026: the same shapes on `ui.canvas`

**Still NO-GO.** `ui.canvas` did not exist when this was decided. The shapes the issue
now names were drawn with it and nothing else, in
[about 200 lines](issue-247-canvas-shapes/main.odin):

![Gain, playback progress, meter, selection handles, transport, region and drag preview](assets/issue-247-canvas-shapes.png)

| Shape | Needs beyond `ui.canvas` | In Punks |
| --- | --- | --- |
| Rotary gain, circular progress | an arc: 8 lines around `ui.polyline` | a slider and a waveform do these |
| Segmented meter | nothing | no meter |
| Selection handles | a filled triangle | no selection in a waveform |
| Connected transport | filled polygons | real buttons in one outline, which bring focus and names |
| Region of the map | a filled polygon, and a hit test of 6 lines | see #339 |
| Drag preview | nothing | the system draws it |

Nothing here is a union, a cutout or a boolean. The two missing pieces are ordinary
primitives, an arc and a convex fill, each a helper of about ten lines.

Speed gives no reason either. Forty arc gauges that all change every frame take 124 µs on
canvases (48 lines an arc, three runs of 500 frames: 123.8 to 130.4) and 85 µs as the
existing arc surfaces (84.4 to 86.3). Knobs should stay surfaces, as in the Gallery.

Add a convex `ui.polygon` when an application ships a shape that needs one: a
filled triangle is the commonest gap above, and the row-by-row helper cannot smooth its
edges. It costs a third point in every command (80 to 96 bytes) or a side list. Large
circles show their sides at 2x; more segments for large radii would fix that without a
new primitive.
