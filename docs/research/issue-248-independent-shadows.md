# Issue #248: independent surface shadows

Research started November 29, 2026, on an isolated branch based on Alicorn `211d07a`. This is an initial source survey and experiment plan, not a renderer implementation, performance result, or production recommendation. No production runtime or renderer files are changed in this branch.

## Question

Do ordinary rounded surfaces need independent inner and outer shadows beyond the existing analytic-relief material, and can a bounded implementation provide a visible benefit at an acceptable rendering and retained cost?

The experiment is surface-local. It does not add cross-surface lighting, arbitrary scene shadows, backdrop capture, a general effects graph, or a public shadow API.

## What Alicorn already provides

`Style_Material` already has `inner_shadow_strength`, `outer_shadow_strength`, and `outer_shadow_radius` alongside bevel parameters. These fields are accepted only for `.Analytic_Relief`; the `.Flat` material requires all of them to be zero. Material definitions are immutable values registered in a runtime table. See [`runtime/material.odin`](../../runtime/material.odin#L3-L55) and its validation and accessibility transformation at [lines 67–111](../../runtime/material.odin#L67-L111).

The current CPU renderer implements these as part of relief geometry, not as independent shadow products:

- The outer treatment is available only for positive `physical_height` with positive radius and strength. It draws two expanded, low-alpha dark fills. The source explicitly describes them as a broad approximation that uses no framebuffer, blur, texture, or extra pass. See [`renderer/cpu/material.odin`](../../renderer/cpu/material.odin#L970-L1016).
- The inner treatment draws directional edge tints derived from the fill, physical height, and shadow strength. It has no independent offset, color, or softness. Rounded and rectangular paths both add material geometry; their vertex costs are represented in [`Material_Vertex_Count`](../../renderer/cpu/material.odin#L28-L73), with the rounded emission path at [lines 1033–1047](../../renderer/cpu/material.odin#L1033-L1047).
- The ordinary flat and zero-height path returns through the original surface quad and stroke before relief geometry is generated. This is an important baseline to preserve. See [`renderer/cpu/material.odin`](../../renderer/cpu/material.odin#L984-L995).
- `surface_begin` applies appearance preferences before retaining its material recipe. Increased contrast changes bevel strength; reduce transparency sets the current material's outer-shadow strength to zero. The current implementation does not separately transform `inner_shadow_strength`. See [`runtime/style_surface.odin`](../../runtime/style_surface.odin#L250-L290) and [`runtime/material.odin`](../../runtime/material.odin#L67-L95).

These are concrete existing capabilities, not evidence that a new shadow path is needed. In particular, a screenshot comparison must distinguish a genuinely useful softness/offset/independent-color treatment from a stronger version of the existing two-band outer approximation or directional inner edge tint.

## Nearby work and scope boundaries

- [Issue #105 lighting research](issue-105-lighting.md) investigates paint-stream lighting across grouped surfaces and explicitly includes cross-surface shadows. This study will not extend that compositor or add scene lighting.
- [Issue #111 retained effects](retained-effects-issue-111.md) concerns backdrop capture and Gaussian filtering. Its resource, clipping, color, and failure constraints remain relevant if a shadow prototype uses a mask or blur, but backdrop blur itself is not part of this experiment.
- The parent [Issue #248 research record](issue-248-effects.md) says shadows remain on hold unless a real consumer shows a visible benefit over analytic relief or positioned surfaces. This experiment follows that gate.

## First experiment

Build paired, same-size rounded-rectangle fixtures with fixed fill, corner radii, stroke, content, opacity, clipping, and scale. Render these variants in painter order over both a neutral opaque background and a checkerboard/transparent background:

1. Flat surface, zero-height control.
2. Current analytic relief with its existing bevel and shadow values.
3. Existing outer shadow only.
4. Existing inner shadow only.
5. Existing inner and outer shadow together.
6. Private independent outer shadow, with a separately chosen offset, softness, and color.
7. Private independent inner shadow with independently chosen inset, softness, and color.

Use one compact rounded-panel target and one small control target. Show unlabelled pixel crops at 1×, 1.25×, 1.5×, and 2× to expose edge behavior, plus a full application-scale comparison if a consumer treatment is adopted. Include a zero-strength negative control and fresh-runtime parity after changing or removing each shadow.

The independent candidates should initially use a bounded rounded-rectangle mask/analytic approximation. Local blur is only a comparison candidate if the analytic result visibly fails a named target; backdrop capture and cross-surface casters stay excluded. Decide the radius/offset coordinate space, transparent halo extent, clipping behavior, and edge color convention before benchmarking.

## Measurements and acceptance gates

Keep the content, build, surface bounds, and capture environment identical across alternatives. Report the following separately rather than using vertex count as a proxy for total cost:

| Measurement | Required evidence |
| --- | --- |
| Appearance | Native GPU readback and human review show a specific improvement over current relief for a named control or panel. |
| Correctness | Rounded and rectangular bounds, transparent overlap, painter order, clipping, fractional scales, resize, change/removal, and fresh-runtime parity pass. |
| Accessibility | Increased Contrast and Reduce Transparency produce intentional, documented appearance; no shadow obscures text, focus, or non-color cues. |
| Flat-path cost | Flat control allocates no shadow-specific retained data and adds no shadow pass, upload, or recurring idle work. |
| Active cost | Measure CPU preparation p50/p95/p99, GPU time where available, pass count, upload bytes, retained/peak memory, and allocation churn against current relief. Include a low-power/integrated GPU before recommending blur. |
| Failure behavior | Invalid parameters, unsupported resources, or exhausted bounded storage fall back without stale or clipped shadow pixels. |

The decision is per capability: keep the existing analytic approximation, accept an analytic independent shadow, investigate a retained mask, or reject the new path. A positive result for one does not imply approval for a general effect stack or public API.

## Current status

Source review only. No shadow fixture has been rendered, no GPU result or consumer design has been captured, and no costs have been measured. The next step is a private paired visual prototype and reproducible readback fixture; production renderer changes remain out of scope until that comparison demonstrates a specific gap in the existing material path.
