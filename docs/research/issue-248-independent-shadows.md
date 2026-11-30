# Issue #248 — independent surface shadows

This Phase C prototype is on the isolated `research/issue-248-shadows` branch,
reconciled with current `master` at `6bd779e`. It extends the private #248 sidecar only;
there is no public shadow API, general effect graph, SDF renderer, or lighting
system.

## Latest hosted shader acceptance — 2026-11-29

The current combined shadow branch was validated at [89776d5](https://github.com/Carnival-Science/Alicorn/commit/89776d514bd84bf4451784021946badf7337c498). The subsequent source cleanup at 10fda63 only removes temporary diagnostics and renames the permanent parity marker; its CI rerun is pending.

| Backend/check | Result |
| --- | --- |
| [SDL_GPU D3D12](https://github.com/Carnival-Science/Alicorn/actions/runs/46355929156/job/141639888322) | Actual shadow shader executed; all fixture/scale readbacks passed. |
| [SDL_GPU Vulkan / lavapipe](https://github.com/Carnival-Science/Alicorn/actions/runs/46355929061/job/141639887802) | Actual shadow shader executed; all fixtures/scales passed. For the nested-translucent inner-only case, the analytic comparator allows a two-channel delta because lavapipe stores each source-over draw in RGBA8; the shader and explicit CPU reference match exactly (maximum delta 0). Every other comparison remains at tolerance 1. |
| [DXIL/SPIR-V shader artifacts](https://github.com/Carnival-Science/Alicorn/actions/runs/46355929156/job/141639887894) | Generated artifacts verified successfully. |
| [Native WebGPU Linux](https://github.com/Carnival-Science/Alicorn/actions/runs/46355929061/job/141639887772) | Passed. |
| [Browser WebGPU](https://github.com/Carnival-Science/Alicorn/actions/runs/46355929080/job/141639887458) | Overall workflow remains failed. The shadow-specific ANGLE shader/reference parity marker passed exactly (zero differing pixels); Lavapipe/SwiftShader device loss and the aggregate browser composition/gradient failures remain separate. |
| [SDL_GPU Metal and macOS foundation](https://github.com/Carnival-Science/Alicorn/actions/runs/46355929132) | Queued at the time of this update. |
| [WebGPU Metal](https://github.com/Carnival-Science/Alicorn/actions/runs/46355929096/job/141639887397) | Queued at the time of this update. |
| [macOS native packaging](https://github.com/Carnival-Science/Alicorn/actions/runs/46355929161/job/141639888432) | Queued; Windows packaging passed. |

The browser workflow's red status does not indicate a failure in the shadow-specific parity check, but the overall browser feasibility path is not green. Metal acceptance and the fresh CI run after diagnostic cleanup remain pending.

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
decision.** Actual SDL_GPU shadow shader readbacks now pass on D3D12 and Vulkan,
and the shadow-specific ANGLE WebGPU shader/reference check passes exactly.
DXIL/SPIR-V artifacts are verified. On Vulkan's nested-translucent inner-only
case, shader and CPU reference output are identical; the full-precision
analytic oracle differs by at most two channel values because the GPU rounds
after each RGBA8 blend. This exception is limited to that one backend/fixture;
all other pixel checks retain tolerance 1.

The SDL_GPU Metal and WebGPU Metal jobs are still queued, and the overall
browser feasibility workflow remains red on software-device loss and other
aggregate checks. Physical-device performance, physical DPI, and AliKit/Punks
adoption remain open.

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
The SDL_GPU backend now has Metal source plus generated DXIL and SPIR-V
artifacts; the hosted artifact-verification job passed. D3D12 and Vulkan
readback jobs confirmed that the shadow shader actually executed. A backend
that cannot load its shader is reported as a CPU-reference run and does not
count as shader acceptance. The CPU pixel path remains explicitly selectable
for validation and comparison, not an automatic production fallback.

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
| Runtime / CPU / SDL_GPU package checks | Windows foundation passed on the combined branch; latest cleanup rerun pending |
| DXIL/SPIR-V shader artifacts | Generated and verified in hosted CI |
| SDL_GPU D3D12 | Actual shader readback passed |
| SDL_GPU Vulkan / lavapipe | Actual shader readback passed; scoped two-channel analytic bound for nested-translucent inner-only case; exact shader/CPU parity |
| Native WebGPU Linux | Passed |
| Browser WebGPU | Overall workflow failed; shadow-specific ANGLE shader/reference marker passed exactly; software Vulkan device loss and unrelated aggregate composition/gradient failures remain |
| SDL_GPU Metal / macOS foundation | Queued on the combined branch |
| WebGPU Metal | Queued on the combined branch |
| Physical/integrated GPU cost and OS DPI | Pending measurements |
| AliKit/Punks consumer adoption and production recommendation | Pending |

The local executable passed CPU stream validation and then stopped during SDL
video initialization. That is a host-display limitation; hosted jobs now provide
the shader execution and readback evidence listed above.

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

1. Complete the queued SDL_GPU/WebGPU Metal checks and rerun focused validation
   after the temporary diagnostic cleanup.
2. Investigate the overall browser WebGPU feasibility failures against the
   unchanged baseline; retain the passing shadow-specific ANGLE parity check
   and do not widen global pixel tolerances.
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

## Final status after merge — 2026-11-30

The historical pending/queued statuses above are superseded by the merged acceptance record in [issue-248-effects.md](issue-248-effects.md) and [the physical M1 capture](issue-248-physical-m1-2026-11-30.md). The integrated shader implementation merged in [#256 at 3da0591](https://github.com/Carnival-Science/Alicorn/commit/3da05915bbdaed2feb1d50720a6dcc01d0405552). Hosted SDL_GPU D3D12/Vulkan/Metal, native WebGPU, artifact generation, and shadow-specific browser parity passed. The broader browser Chromium workflow still has its existing aggregate failure; track it under [#258](https://github.com/Carnival-Science/Alicorn/issues/258), with device-loss recovery coordinated through [#210](https://github.com/Carnival-Science/Alicorn/issues/210).

On a physical Apple M1 integrated GPU (macOS 27.2.1, SDL_GPU Metal), four fixtures passed at render-target scales 1×, 1.25×, 1.5×, and 2×. Shader/reference parity was exact and the independent analytic point oracle stayed within one channel value. Five fresh-process 2× runs and raw values are in the M1 capture. Timings include CPU work, submission, completion, and readback; they do not isolate GPU execution and do not validate physical OS DPI transitions.

Accessibility unit tests verify the current private fallback policy, but live OS preference changes and screen-reader acceptance were not run. AliKit and Punks have not adopted the private shader fields. The production and API follow-up is [#257](https://github.com/Carnival-Science/Alicorn/issues/257). The public typed API decision remains NO-GO until actual consumer value and accessibility behavior are established.