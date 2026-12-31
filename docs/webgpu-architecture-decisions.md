# WebGPU migration architecture decisions

Status: accepted constraints for the staged migration. Implementation and
validation status live on [the WebGPU status page](webgpu-migration.md); this
log records why the boundaries are being kept.

Reviewed 2026-12-02 against the current migration branch and Odin
`dev-2026-12-nightly:709b1cf` / wgpu-native `v29.0.1.1` toolchain pin.

## WGPU-001 — One renderer, platform-specific hosts

**Decision:** Share paint interpretation, CPU geometry, batching policy,
WGSL, GPU resource policy, and composition between native desktop and browser
targets. SDL3 remains the native window, input, IME, clipboard, and OS host;
the browser host owns canvas, DOM integration, browser input, and lifecycle.

**Reason:** Backend selection must not fork Alicorn’s rendering semantics or
move layout and interaction policy into host glue.

**Consequence:** Platform-specific surface creation and WebGPU API bindings
may differ. Paint order and output semantics remain shared. Browser WebGPU uses
Odin `js_wasm32` interop and narrow JavaScript integration; Emscripten and a
WebGL fallback are outside the target.

## WGPU-002 — Keep Runtime and authoring contracts backend-neutral

**Decision:** Runtime identity, reconciliation, layout, shaping products,
ordered paint, focus, input policy, semantics, motion, and invalidation do not
depend on SDL3, WebGPU, or browser APIs. Preserve `ui.run` and widget-facing
contracts where practical.

**Current boundary:** On the experimental `experimental/webgpu-default`
branch, native `ui.run` selects the shared SDL3/WebGPU host; `ui/webgpu.run`
is a compatibility alias and `-define:ALICORN_RENDERER=sdl_gpu` or
`ui.run_sdl_gpu` selects the SDL_GPU override. Browser `ui.run` selects the
WebGPU browser host. A renderer collection/file-path split is still needed so
an SDL_GPU-only build no longer needs Odin's `vendor:wgpu` package files; see
the [experimental default record](research/webgpu-default-experimental-2026-12-28.md).

## WGPU-003 — Optimize retained products inside the renderer

**Decision:** Do not add a public raw-GPU canvas API for performance. Prefer
renderer-local caches keyed by retained resource identity and revision, with
bounded residency, in-flight-safe retirement, and CPU-side reconstruction
inputs.

**Evidence:** The [#164 comparison](research/issue-164-gpu-canvas.md) found a
renderer-side retained-geometry deficiency rather than an application API
deficiency. The WebGPU custom-surface mesh cache already follows this policy;
dynamic overlays remain independent of resident geometry.

## WGPU-004 — SDL_GPU remains the reference until desktop acceptance

**Decision:** Keep SDL_GPU as the comparative reference and explicit
development override; the experimental default branch promotes WebGPU before
the final removal gate. Remove SDL_GPU's renderer, artifacts, build switches,
and obsolete documentation only after the desktop acceptance gate is supported
by recorded evidence.

**Consequence:** A successful WebGPU example, hosted build, or software
adapter run cannot by itself authorize switching the default or deleting the
reference backend. Phase 5 is a deliberate follow-up gate.

## WGPU-005 — GPU work and loss recovery are asynchronous and bounded

**Decision:** Never require a browser-blocking GPU wait or an unconditional
per-frame synchronization loop. Track submissions, retain resources through
their last use, bound retirement/backpressure, and rebuild GPU state from
retained CPU products where possible.

**Validation rule:** Intentional device destruction and callback cancellation
are not evidence of spontaneous driver/OS device loss. Harness-induced
backend removal is useful recovery coverage but must remain labeled as
induced. Record real loss only when it is initiated by the OS or driver.

## WGPU-006 — Pin the binding and native implementation together

**Decision:** Use the official Odin `vendor:wgpu` bindings with their matched
wgpu-native release; do not independently update the native binary or track
upstream master. The current recorded pair is Odin
`dev-2026-12-nightly:709b1cf` and wgpu-native `v29.0.1.1`; the browser target
is `js_wasm32`.

**Consequence:** Validate linker, architecture, packaging, and callback
behavior against the exact pair. Keep known binding defects and targeted
workarounds in `dependencies/webgpu-toolchain.md` until a fixed upstream pin
is verified.

## WGPU-007 — Label validation by what actually ran

**Decision:** Separate physical hardware, hosted virtualization, and software
WebGPU evidence. Keep build-only checks distinct from rendering/readback;
keep test-triggered recovery distinct from spontaneous device loss. Report
the exact OS, adapter class, compiler, revision, workload, and metric boundary
for performance claims.

**Consequence:** Hosted Metal or SwiftShader results are valuable CI coverage
but do not stand in for a maintainer-run physical GPU, browser IME, or
assistive-technology session.

## Revisit conditions

Revisit these decisions only when evidence changes a constraint—for example,
a verified Odin binding correction, an application requirement that cannot
be met by retained paint products, or a reproducible desktop acceptance
failure. Record the evidence and migration phase with any change.
