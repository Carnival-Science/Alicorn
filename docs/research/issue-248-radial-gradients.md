# Issue #248 — Radial gradient preparation

This note records the first bounded Phase B experiment. It adds a private CPU
field model and tests only; it does not add a renderer path or a public API.

## Field contract under test

The prototype represents the radial field with an owner-relative center and
elliptical radii. For point `p` inside owner bounds `b`, normalized coordinates
are `u = (p - b.origin) / b.size`; the gradient coordinate is:

```text
t = length((u - center) / radii)
```

The center and radii are fractions of the un-clipped owner bounds. A point at
the center has `t = 0`; points on either ellipse radius have `t = 1`. Values
outside the ellipse are clamped by the shared multi-stop evaluator. Degenerate
owner bounds resolve to the first stop without dividing by zero.

The radial descriptor reuses the existing two-to-eight ordered stop type,
linear-sRGB RGB interpolation, and equal-alpha restriction. The implementation
factors the stop validation and interpolation functions so linear and radial
math use the same rules. The radial type and helpers are package-private. No
runtime owner state, `Node` payload, `Paint_Command` payload, or public API is
added in this preparation step.

## Evidence so far

The runtime tests exercise an off-center elliptical highlight, the horizontal
and vertical ellipse radii, a degenerate owner bound, shared stop interpolation,
the disabled value, and invalid center, radius, stop-count, and alpha inputs.

These tests establish only the scalar field contract. They do not establish GPU
shader execution, rendered pixels, clipping, fractional scale, accessibility
appearance policy, retained identity, cache locality, or consumer value.

## Renderer experiment to follow

The next prototype should evaluate `t` per fragment and reuse the current
gradient stop table and interpolation code. Keep center/radii owner-relative
and outside the shared immutable stop record so different knobs can share the
same stop definition. Preserve the solid and linear paths for non-radial
surfaces. Do not grow `Node` or `Paint_Command` for this geometry.

The first visual case should be an off-center highlight on an audio knob, then
the same stops on an elliptical indicator. Compare the shader against this CPU
field reference at the same sample locations. Test asymmetric corner geometry,
owner clipping, transparent overlap, painter order, resize, fractional scales,
and high-contrast/reduced-transparency fallback before drawing a capability
conclusion. SDL_GPU and WebGPU execution, actual readback, uploads, pass count,
retained memory, and idle behavior remain acceptance gates.

## Decision

**GO** for the private field-model preparation. **No decision** on renderer
integration, production support, or public API extraction until GPU readback
and consumer evidence exist.
