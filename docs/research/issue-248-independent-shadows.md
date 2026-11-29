# Issue #248 — independent surface shadows

This Phase C prototype is on the isolated `research/issue-248-shadows` branch,
reconciled with `master` at `767ede0`. It extends the private #248 sidecar only;
there is no public shadow API, general effect graph, SDF renderer, or lighting
system.

## Decision so far

**GO for a bounded shader prototype. No production or public-API decision.**
The initial CPU-mesh implementation passed its analytic oracle but was rejected
for production cost. A separate fragment-shader implementation now exists for
SDL_GPU/Metal and WebGPU, while the CPU mesh remains a reference path. Runtime,
CPU-renderer, and native SDL_GPU package tests pass. The local machine cannot
run native pixel readback because SDL cannot initialize a video display; the
Metal compiler toolchain is also unavailable locally. Shader execution,
cross-backend coverage, and physical-GPU performance remain unverified here.

## Prototype contract

The existing `.Analytic_Relief` material still provides the baseline. The
prototype adds private `.Outer_Shadow` and `.Inner_Shadow` layers to the sparse
surface sidecar in [`runtime/issue248_effects.odin`](../../runtime/issue248_effects.odin).
Each layer has an independent color, two-axis offset, softness, and strength.
Coordinates use logical surface units. Values are bounded: softness is
0.5–16 units; each offset is within ±64 units; strength is 0–1. The visible
outer bound is the translated surface expanded by three softness radii.

Outer paint precedes the owner's base surface and uses the inherited clip. Its
expanded paint bounds do not change the retained node's layout bounds, pointer
target, or accessibility geometry. Inner paint follows the base and remains
inside its owner; child content is painted above it. Both retain the real
surface owner and use the existing paint command tag and sidecar. Flat scenes
allocate no additional shadow state, `Node` remains 2,032 bytes, and
`Paint_Command` remains 128 bytes.

The private reference renderer in [`renderer/cpu/issue248_shadow.odin`](../../renderer/cpu/issue248_shadow.odin)
evaluates a rounded-rectangle signed distance at device-pixel centers, applies
a bounded Gaussian falloff, and emits pixel-aligned quads into the ordinary
solid vertex stream. It adds no render pass or texture upload. This remains the
CPU pixel reference and legacy comparison path; its measured cost makes it
unsuitable as the intended production lowering.

The shader prototype uses the same field and bounded three-softness support. It
stores one compact 80-byte owner-relative record per shadow layer, draws one
bounded six-vertex quad, and evaluates rounded-rectangle distance and Gaussian
coverage per fragment. It requires no mask texture or added render pass. The
record carries the owner opacity, including retained motion opacity inherited
from parent nodes. Outer shadows are explicitly exterior-only: they are omitted
inside the source face even when that face is translucent. Inner shadows remain
inside the source. This preserves the established paint order and avoids
showing an exterior shadow through a translucent owner.

CPU, Metal, and WGSL classify signed distances within `0.0001` logical units
of the source edge as the shared raster boundary. This subpixel epsilon
prevents a few `f32` ULPs of CPU/fragment arithmetic drift at fractional-scale
edges from switching a shadow discontinuously on or off; it does not relax the
pixel-parity tolerance. A CPU regression covers the recessed-meter right-edge
case seen at 1.25×.

The WebGPU path loads [`issue248_shadow.wgsl`](../../renderer/webgpu/shaders/issue248_shadow.wgsl).
The SDL_GPU shader source is currently Metal-only in
[`issue248_shadow.frag.metal`](../../native/sdl_gpu/shadow_shaders/issue248_shadow.frag.metal);
DXIL and SPIR-V artifacts are still outstanding. On a device without MSL, the
validator deliberately selects the CPU reference and reports that no shader
was exercised. This is comparison coverage, not cross-backend shader
acceptance. The ordinary renderer's production behavior must not be considered
accepted until supported SDL_GPU backends have shader artifacts or a separately
approved capability policy.

WebGPU keeps the CPU-expanded shadow vertices when shader lowering is disabled
or a particular shadow has no interned shader record. Shader draw metadata only
replaces those vertices for a valid shader record; otherwise the CPU reference
would be suppressed after mesh generation.

For both Increased Contrast and Reduce Transparency, the decorative translucent
shadow is omitted. The surface, focus treatments, text, and semantics remain
unchanged. This is a conservative fallback, not a claim that the chosen policy
is the only suitable accessibility design.

## Matched fixtures and oracle

[`native/sdl_gpu/issue248_validation.odin`](../../native/sdl_gpu/issue248_validation.odin)
defines owner surfaces with internal details and paired captures using
the same geometry and content:

| Fixture | Independent treatment | Comparison |
| --- | --- | --- |
| Floating menu | Offset outer shadow | Existing analytic relief |
| Recessed meter | Offset inner shadow | Existing analytic relief |
| Hardware control | Independent inner and outer shadows | Existing analytic relief |
| Nested translucent control | Parent motion opacity plus translucent owner | Existing analytic relief |

The SDL_GPU harness captures at 1×, 1.25×, 1.5×, and 2×; a dedicated WebGPU
fixture exercises 1.25×. The native harness writes candidate, relief, and
difference PPMs, compares visible shadow pixels against a separate double-
precision CPU point reference, and rejects a zero-strength negative control.
The reference skips the surface's antialias edge and descendant surfaces that
paint over it, including a conservative 1.25-device-pixel margin around
descendant bounds; unrelated sibling surfaces do not mask the reference. It
compares unoccluded pixels at every remaining device-pixel center. Existing
#248 fixtures continue to cover transparent overlap and retained painter order.

Each capture also reports shader-quad and CPU-reference vertex counts, shader
record capacity/upload bytes, CPU-reference active pixel samples, total solid-
stream upload bytes, solid build and vertex-expansion time, draw batches/calls,
and runtime-requested persistent bytes beside the relief baseline. Shader mode
should use six vertices per layer (216 bytes at the current 36-byte vertex
stride), excluding its 80-byte record and renderer-owned table capacity. The
CPU reference still emits six vertices per active shadow pixel. End-to-end
readback duration includes CPU preparation, submission, GPU completion, and
readback; it is not an isolated GPU execution timer.

The three workflow artifact uploads include `out/issue248-shadow-gpu/**` for
Direct3D 12, Metal, and Vulkan/lavapipe runs, including captures produced by a
readback job that later fails its comparison.

## Validation status

| Check | Result |
| --- | --- |
| `odin test runtime` | 553 passed; existing 215-byte invalidation-test leak warning remains |
| `odin test renderer/cpu` | 33 passed |
| `odin test native/sdl_gpu -collection:alicorn=.` with pinned AccessKit | 163 passed after master reconciliation |
| `build native/effects_validation_entry` | Passed |
| Validator CPU-only preflight | Six paint-stream cases passed; fresh-runtime parity passed and the stroke/fill negative control was rejected |
| Runtime settled idle | 100 idle polls caused no description, measurement, layout, paint, finalization, or persistent-allocation work |
| Local SDL_GPU readback | Blocked before device creation: `The video driver did not add any displays` |
| Local Metal shader compilation | Blocked: MetalToolchain component is not installed |
| WebGPU shadow shader execution | Dedicated 1.25× fixture implemented; runtime readback pending |
| SDL_GPU shadow shader execution | MSL path and 1×/1.25×/1.5×/2× fixtures implemented; runtime readback pending |
| SDL_GPU DXIL/SPIR-V shadow shaders | Not implemented |
| Shader-vs-reference parity | Pending actual readback |
| CPU mesh time and vertex uploads | Earlier measurements were hosted D3D12 software and Metal paravirtual adapters; not hardware performance evidence |
| Physical/integrated GPU cost and process RSS | Pending measurements |
| Consumer visual review and production recommendation | Pending readback |

The local executable passed CPU stream validation and then stopped during SDL
video initialization. That is a host-display limitation; it provides no
evidence for or against shader rendering correctness. The current branch adds
the shader path, but local type checking and package tests do not compile MSL or
WGSL or prove that either shader executed.

The first hosted D3D12 readback attempt reached the analytic comparator but
reported zero eligible samples for the floating-menu fixture. This was an
oracle classification defect: it treated unrelated sibling surfaces as
occluders even though only surfaces descended from the shadow owner can cover
its reference pixels. A native regression test was observed failing with that
old predicate and passing after the descendant check was restored. The hosted
D3D12 readback must be rerun before its renderer result can be assessed.

That rerun produced 65,884 eligible samples but failed with a maximum channel
delta of 213. Inspection of its archived candidate PPM showed that the fixture
Root was painting Alicorn's default `#c7d1e6` background over the dark GPU clear,
while the analytic reference assumed the dark clear color. The shadow fixture
now uses the same explicit background constant for its Root, render-target
clear, and reference, with a regression test that checks this contract. The
hosted renderer result remains pending until this correction completes GPU
readback.

The next hosted D3D12 attempt passed scale 1× (64,786 samples, zero channel
differences, maximum delta 1), then reported 750 differing channels at 1.5×.
The worst pixel, `[123,107]`, matched the rounded menu row's antialiased paint
fringe, which extended beyond the row's layout bounds. The oracle now excludes
the same conservative 1.25-device-pixel edge margin around descendant surfaces
that it uses around the owner. An offline comparison of the archived 1.5× PPM
with this margin excluded all remaining differences. A scale-aware regression
test covers the margin at 1× and 2×; the hosted readback with this latest
oracle was pending at that point in the investigation. This is a pixel-reference
correction and does not change renderer output or acceptance tolerance.

The corrected hosted D3D12 run then passed all nine fixture/scale captures:
65,884–277,954 reference samples per capture, no channels beyond tolerance,
and maximum channel delta 1. The dedicated Metal readback step also passed all
nine captures with the same tolerance, and the zero-strength negative control
was rejected. Difference PPMs and performance counters are archived in the
workflow artifacts.

The broader Windows and macOS foundation jobs subsequently reached the
retained-effect benchmark build and failed because its older fill/stroke-only
switch did not handle the newly added shadow enum cases. The benchmark lowerer
now explicitly rejects shadow layers, which are outside that benchmark's
scope. `tools/bench_material.sh --issue248-retention-only` compiled and ran
locally after the correction. The corrected Windows foundation and D3D12
readback have passed; the latest macOS Metal readback has passed while its
remaining foundation checks continue. This compile integration issue did not
block the dedicated GPU shadow readbacks.

## CPU-mesh cost decision

The hosted D3D12 adapter identifies itself as Microsoft's Basic Render Driver;
the hosted Metal adapter is Apple's Paravirtual device. Readback correctness
is useful evidence, but these are not physical-GPU performance runs. The
floating-menu measurements still expose the CPU tessellator's work growth:

| Scale | Active shadow pixels | Shadow vertex bytes | CPU mesh build + expansion | Total solid upload | End-to-end candidate vs relief readback |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1× | 13,148 | 2.84 MB | 7.32 ms | 2.89 MB | 12.35 ms vs 1.32 ms |
| 2× | 52,556 | 11.35 MB | 28.77 ms | 11.40 MB | 46.70 ms vs 3.02 ms |

These are single hosted D3D12 software-adapter observations; end-to-end time
includes command submission, completion, and pixel readback. The mesh builder
emits six vertices for every active shadow pixel, so the per-pixel CPU and
upload growth is intrinsic to this lowering. It also adds no render pass, but
adds a draw call for each shadow layer. The 1× results are already large for a
single simple panel and the 2× upload reaches 11.4 MB.

**NO-GO for the CPU-per-pixel quad path as a production implementation.** The
analytic field itself passed the earlier reference readbacks; this was a cost
failure rather than a visual limitation. The bounded fragment-shader prototype
is the active experiment, but its renderer output and costs have not yet been
measured. Cached masks and blur remain unjustified, and there is still no
evidence for a public shadow/effect API.

## Gates before any GO beyond experimentation

1. Actual SDL_GPU and WebGPU shader readbacks pass the analytic oracle,
   fresh-runtime capture, and zero-strength negative control on supported
   backends; unsupported SDL_GPU backends are reported as unsupported rather
   than counted as shader passes.
2. Images show the requested menu, meter, and control treatments outperform
   the same-size analytic-relief baseline for a concrete use case.
3. Resize, owner motion, fractional scale, ancestor clipping, painter order,
   effect removal, and accessibility fallback remain correct.
4. Measure active CPU preparation, generated vertex count/upload bytes, GPU
   execution, passes, allocations, persistent memory, and settled idle against
   relief and flat controls. Include integrated/low-power GPU evidence before
   recommending a costly path.
5. The shader path reduces CPU preparation and uploads without unacceptable
   fragment cost, overdraw, memory, or idle work. The CPU pixel-quad path stays
   a reference only. Masks and blur are not justified unless the analytic
   shader demonstrates a specific visual limitation.

Public API extraction remains **NO-GO** until consumer authoring value and
accessibility behavior are demonstrated independently.
