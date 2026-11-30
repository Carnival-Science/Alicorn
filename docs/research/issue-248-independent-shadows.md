# Issue #248 — independent surface shadows

This Phase C prototype is on the isolated `research/issue-248-shadows` branch,
reconciled with current `master` at `ac7791a`. It extends the private #248 sidecar only;
there is no public shadow API, general effect graph, SDF renderer, or lighting
system.

## Latest hosted shader acceptance — 2026-11-29

The four hosted workflows for [`9283509`](https://github.com/Carnival-Science/Alicorn/commit/9283509b0ae27648a7bd102a4485e245dccc1a8b) passed:

| Backend | Result |
| --- | --- |
| [SDL_GPU Metal](https://github.com/Carnival-Science/Alicorn/actions/runs/46319607743/job/141524413293) | Shader readback passed all 16 fixture/scale combinations, including the nested translucent control; analytic-oracle maximum channel error was 1. |
| [SDL_GPU D3D12](https://github.com/Carnival-Science/Alicorn/actions/runs/46319607682/job/141524413968) | CPU-reference path passed. This does not count as D3D12 shader execution. |
| [WebGPU D3D12](https://github.com/Carnival-Science/Alicorn/actions/runs/46319607682/job/141524413083) | Shader/reference parity passed exactly (maximum channel delta 0) against a nonempty CPU reference with 13,692 vertices. |
| [WebGPU Metal](https://github.com/Carnival-Science/Alicorn/actions/runs/46319607743/job/141524413094) | Shader/reference parity passed; maximum channel delta 1. |

The WebGPU active-update fixture also passed on both backends: one mesh rebuild,
one vertex upload, and four shadow-record uploads. Exterior-only shadow
semantics through translucent owners, inherited opacity, ancestor clipping,
and the zero-strength negative control were covered. SDL_GPU Vulkan shader
execution, SDL_GPU DXIL/SPIR-V artifacts, and browser shadow execution remain
open.

### Matched hosted Metal measurement

One floating-menu fixture at 2× on an Apple Paravirtual GPU produced this
matched observation:

| Metric | CPU pixel reference | Fragment shader |
| --- | ---: | ---: |
| Shadow vertices | 315,336 | 6 |
| Shadow vertex payload | 11,352,096 B | 216 B |
| Shadow parameter upload | — | 80 B |
| Total solid vertex upload | 11,398,968 B | 47,088 B |
| Solid CPU build | 48.031 ms | 0.034 ms |
| Vertex expansion | 18.787 ms | 0.030 ms |
| End-to-end encode/submit/wait/readback | 79.392 ms | 13.612 ms |
| Solid draw calls | 6 | 6 |
| Additional render passes | 0 | 0 |

The measured total solid-vertex upload fell 99.59% for this fixture. These are
single observations on a hosted virtual adapter, not physical-GPU or
integrated-GPU performance distributions. End-to-end readback includes CPU
preparation, submission, GPU completion, and readback; it is not a GPU-only
timer. Physical-device performance, low-power GPU behavior, and OS DPI remain
unmeasured. AliKit and Punks have not yet adopted the shader treatment in their
application surfaces.

The chronological attempt log below records earlier failures and pending
readbacks; the status above supersedes those earlier states.



## Decision so far

**GO for continued bounded shader acceptance; no production or public-API
decision.** The hosted Metal and WebGPU paths now have actual readback and
reference-parity evidence, and the measured Metal fixture shows a large CPU
preparation and upload reduction. SDL_GPU D3D12 currently validates its CPU
reference fallback, not the shader. Vulkan shader artifacts, browser execution,
physical-device performance, and AliKit/Punks adoption are still open.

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
| Runtime, CPU renderer, and SDL_GPU package tests | 553, 33, and 163 passed on the earlier reconciled branch; rerun through CI after merging current master at `ac7791a` |
| Build of `native/effects_validation_entry` | Passed on the earlier reconciled branch |
| Validator CPU-only preflight | Six paint-stream cases passed; fresh-runtime parity passed and the stroke/fill negative control was rejected |
| Runtime settled idle | 100 idle polls caused no description, measurement, layout, paint, finalization, or persistent-allocation work |
| Local SDL_GPU readback | Blocked before device creation: `The video driver did not add any displays` |
| SDL_GPU Metal shadow shader | Hosted shader readback passed 16/16 fixture/scale combinations; maximum analytic-oracle error 1 |
| SDL_GPU D3D12 shadow path | Hosted CPU-reference fallback passed; shader execution is not validated |
| WebGPU D3D12 / Metal | Hosted shader/reference comparisons passed with maximum channel delta 0 / 1 |
| SDL_GPU DXIL/SPIR-V and Vulkan shader | Artifacts and shader execution remain outstanding |
| Browser WebGPU shadow shader | Outstanding |
| Physical/integrated GPU cost and OS DPI | Pending measurements |
| AliKit/Punks consumer adoption and production recommendation | Pending |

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
analytic field passed its reference oracle; its cost failure motivated the
fragment-shader path. The shader now has hosted readback and matched CPU/upload
evidence described above. These results support continued backend acceptance,
not a production recommendation. Cached masks and blur remain unjustified, and
there is still no evidence for a public shadow/effect API.

## Remaining acceptance gates

1. Generate and validate SDL_GPU DXIL and SPIR-V artifacts; run actual shader
   readback on D3D12 and Vulkan, then complete browser WebGPU shadow execution.
2. Rerun the relevant foundation and focused suites on the branch reconciled
   with current master at `ac7791a`.
3. Measure repeated active workloads on physical and integrated GPUs, separating
   CPU preparation, uploads, GPU execution, memory, and idle behavior. Physical
   DPI and low-power GPU cost remain open.
4. Dogfood the treatment in AliKit and Punks, compare it with existing relief,
   and validate accessibility appearance before any production or public-API
   recommendation.
5. Keep the CPU pixel-quad path as a reference only. Do not add masks, blur, or
   another effect category without a concrete visual limitation.

Public API extraction remains **NO-GO** until consumer authoring value and
accessibility behavior are demonstrated independently.
