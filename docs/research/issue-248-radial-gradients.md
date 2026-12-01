# Issue #248 — Radial gradient renderer experiment

Phase B reuses the bounded multi-stop gradient representation from Phase A.
The branch was reconciled with current `master` at `ac7791a` on 2026-11-29. The full-interior hosted readbacks below predate that final reconciliation, so CI should rerun on the merged head.
This remains a private research capability; it does not add a public styling
API.

## Field contract

For sample point `p` inside an owner with un-clipped bounds `b`, normalized
coordinates are `u = (p - b.origin) / b.size`; the field coordinate is:

```text
t = length((u - center) / radii)
```

The center and elliptical radii are fractions of the owner bounds. The center
has `t = 0`; a point on either ellipse radius has `t = 1`. The existing shared
stop evaluator clamps samples outside the ellipse. Invalid bounds, radii, or
sample coordinates return finite fallback coordinates. Finite extreme
coordinates saturate instead of overflowing the renderer input.

The finite GPU-coordinate contract is explicit: both radii must be at least
`1e-18` of the owner dimension. Because centers are constrained to `[0, 1]`,
this bounds in-owner field components to `1e18`, whose squared pair remains
finite in f32. Vertex coordinates stay signed and affine through rasterizer
interpolation; the shader clamps radial distance only after interpolation.
For an extreme finite point outside this supported range, each field component
saturates independently to signed `1e18`. Invalid or nonfinite inputs resolve
to finite fallback values. This avoids collapsing all four rectangular
corners to the same radial coordinate before the fragment shader can evaluate
the field.

Gradient identity is split in two. The sparse Runtime sidecar interns only the
immutable stop definition; each owner stores its field kind and linear axis or
radial center/radii. Linear and radial fields with identical stops therefore
share one definition. Renderer stop-table records contain no field geometry.
No per-node `Node` or `Paint_Command` payload was added; the record size gates
remain unchanged.

Both fields use two-to-eight strictly ordered stops, linear-sRGB RGB
interpolation, and the existing equal-alpha restriction. Reduce Transparency
makes the stops opaque. Increased Contrast uses the established solid
first-stop fallback; the combined preferences keep that fallback opaque.

## Renderer integration

The shared CPU mesh path resolves the owner-relative field to texture
coordinates. With the shader path enabled, each draw carries the field vector
and a flat radial/linear marker while the shared fragment table continues to
carry only stop positions and colors. The SDL_GPU Metal fragment shader and
WebGPU WGSL fragment shader evaluate the same `t` and use the same stop
interpolation. Linear UVs remain scalar coordinates; radial UVs are normalized
elliptical coordinates. Moving the owner does not change its local field.

For SDL_GPU backends without the current Metal shader artifact, the CPU fallback
uses a 16-step mesh for rectangular triangles and eight radial bands per rounded
fan wedge, plus its existing antialias fringe. It samples the same field at
each vertex while keeping rounded fallback geometry below 3,000 vertices per
surface. It is a visual fallback and is not used as the exact pixel oracle for
radial shader execution.

The SDL_GPU Metal runs exposed two oracle mismatches. First, the radial stop
colors have alpha 0.88, but the assertion compared the readback with the raw
stop color instead of the framebuffer color composited over the opaque clipping
surface. The logged pixels matched the expected source-over result. The
validator now uses the same pixel-rounded bounds as the renderer to place and
evaluate samples, composites the expected source over the known backdrop, and
reports expected and actual pixels. The first radial stop interval is constant
so a pixel-nearest-center sample remains stable at fractional scales; the
separate `t=0.47` sample verifies a changing radial interval. The unchanged
strict per-channel tolerance is retained. Hosted SDL_GPU Metal readback passed
at 1×, 1.25×, 1.5×, and 2× in [run 46238782143](https://github.com/Carnival-Science/Alicorn/actions/runs/46238782143).

The radial GPU coordinate regression adds a six-vertex rectangle whose
centered ellipse is fully contained by the owner, four additional rectangular
cases with the highlight near each corner, and a rounded surface sharing the
same field as a rectangle. SDL_GPU compares every interior readback pixel at
1×, 1.25×, 1.5× and 2× against the analytic point evaluator; it also compares
the common interior of the same-field rectangle and rounded surface. The
WebGPU fixture adds the contained-ellipse rectangle and same-field rounded
surface to its offscreen narrow-stop probe and uses the full-interior analytic
oracle. Both fixtures require shader-backed draws, so CPU fallback output
cannot mask a vertex-coordinate regression. These probes are separate from
direct-vs-retained linear composition parity.

Hosted native WebGPU Vulkan readback passed the radial field sample and the
linear composition parity check in [run 46238782270](https://github.com/Carnival-Science/Alicorn/actions/runs/46238782270).
The browser run [46238782079](https://github.com/Carnival-Science/Alicorn/actions/runs/46238782079)
also passed its radial sample, but its ANGLE profile still reports 64 composition
pixels differing by more than one channel value (maximum delta 4); Lavapipe and
SwiftShader profiles lose their WebGPU devices before completing readback. These
browser failures are separate from the radial field sample and remain unresolved.
The macOS WebGPU Metal readback and surface-resize smoke passed in
[run 46238782142](https://github.com/Carnival-Science/Alicorn/actions/runs/46238782142),
but that smoke is not radial-gradient parity coverage.

### Reconciliation and full-interior reruns

The package-install failures in the native WebGPU Vulkan and lavapipe host jobs
were retried in [run 46243602112](https://github.com/Carnival-Science/Alicorn/actions/runs/46243602112).
Both jobs passed on retry, including native WebGPU build/readback and the
lavapipe retained-motion smoke. Their initial failures were Ubuntu package
download 503/connection errors and did not reach radial renderer validation.

| Backend | Full-interior result |
| --- | --- |
| SDL_GPU Metal, [run 46243602047](https://github.com/Carnival-Science/Alicorn/actions/runs/46243602047) | 28 analytic comparisons and 4 rectangle/rounded shape comparisons passed across 1×, 1.25×, 1.5×, and 2×; maximum channel error 1/255. |
| WebGPU Metal, [run 46243602055](https://github.com/Carnival-Science/Alicorn/actions/runs/46243602055) | Radial readback passed. |
| Browser ANGLE, [run 46243601939](https://github.com/Carnival-Science/Alicorn/actions/runs/46243601939) | Radial analytic oracle passed; 576 rectangular samples had zero differing pixels, 64 rounded samples had maximum delta 1, and the shared-shape interior had maximum delta 1. The separate full-composition check still reports 64 pixels over tolerance, maximum delta 4. |
| Native WebGPU Vulkan, [run 46243602112](https://github.com/Carnival-Science/Alicorn/actions/runs/46243602112) | Infrastructure retry passed. The prior radial sample and linear composition parity had passed in run 46238782270. |

The earlier ANGLE composition mismatch does not invalidate the radial-field
oracle. The shared WebGPU fixture scopes its CPU-tessellation versus
fragment-shader rounding allowance to the linear gradient surface and its
one-pixel outer edge, and adds an analytic interior check. The headless
Chromium/ANGLE run passed in [run 46728252923](https://github.com/Carnival-Science/Alicorn/actions/runs/46728252923).
Vulkan/SwiftShader device loss, SDL_GPU DXIL/SPIR-V artifacts, and physical
performance remain outstanding.

## Current validation

| Check | Result in this worktree |
| --- | --- |
| Runtime sidecar and field tests | 553 passed on the earlier `767ede0` integration; rerun after the `ac7791a` reconciliation is pending |
| CPU renderer tests, including fallback highlight, cache invalidation, and shared identity | 32 passed on the earlier integration; rerun after `ac7791a` is pending |
| WebGPU renderer unit tests | 10 passed |
| Native SDL_GPU entry semantic check | Passed with the pinned AccessKit cache |
| WebGPU feasibility example semantic check | Passed with the pinned AccessKit cache |
| Native SDL_GPU test suite | 160 passed on the earlier `767ede0` integration; rerun after the `ac7791a` reconciliation is pending |
| SDL_GPU full-interior analytic radial oracle | Hosted Metal readback passed; local GPU execution is blocked because SDL reports no displays |
| WebGPU full-interior analytic radial oracle | Semantic check passed; hosted Metal and ANGLE radial readbacks passed; broader ANGLE composition and Lavapipe/SwiftShader device-loss issues remain |
| SDL_GPU Metal radial readback | 28/28 analytic and 4/4 shape comparisons passed at 1×, 1.25×, 1.5×, and 2×; maximum delta 1/255 |
| WebGPU Metal radial readback | Passed |
| Native WebGPU Vulkan radial sample | Passed; infrastructure rerun passed after package-install errors |
| Browser WebGPU radial sample | Full-interior radial oracle and the shared bounded composition check with analytic linear-gradient oracle passed under ANGLE in [run 46728252923](https://github.com/Carnival-Science/Alicorn/actions/runs/46728252923); Lavapipe/SwiftShader device-loss checks remain failing |
| WebGPU macOS Metal smoke | Readback and surface-resize smoke passed; no radial parity claim |

The existing runtime leak warning remains: 215 bytes in
`test_invalidation_frontier_captures_region_and_changed_outputs`. It predates
this radial work.

## Limitations and decision

**GO for the bounded renderer experiment; no production-support decision yet.**
The changes add geometry to cached meshes when a radial field changes, but do
not trigger layout or text shaping. Owner-relative geometry remains separate
from shared colors and is covered by runtime identity tests. Actual Metal and
WebGPU radial samples now have hosted readback evidence, while browser
browser rerun/device-loss checks, native DPI capture, and CPU-versus-GPU
performance remain acceptance gates. The CPU fallback is approximate and its
cost is not yet benchmarked.

There is no consumer adoption study yet. An off-center audio-control highlight
is the next visual dogfood target. Public API extraction still requires
consumer value, accessibility appearance, and cross-backend evidence.
