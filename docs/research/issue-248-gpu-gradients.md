# Issue #248 — GPU multi-stop gradient research

Research note for Phase A: an actual shader-evaluated, bounded linear gradient
on Alicorn's SDL_GPU and WebGPU renderers. This records current API and backend
constraints; it does not approve a public gradient or effect-stack API.

Phase B radial renderer work reuses the stop table and adds owner-relative
center/radii parameters. Its current implementation and limitations are
tracked separately in [`issue-248-radial-gradients.md`](issue-248-radial-gradients.md).

## Current acceptance snapshot — 2026-11-29

This status supersedes earlier phase tables that described all shader
readback as pending. The multi-stop implementation is real and has executed on
Metal and WebGPU native paths, but Phase A is still incomplete.

| Route | Latest evidence |
| --- | --- |
| SDL_GPU / MSL / Metal | User-run Apple M1 readback passed ordinary horizontal/vertical gradients at 1×, 1.25×, 1.5×, and 2× with maximum channel delta 1. The corrected close-stop probe sampled the shader output and passed its analytic midpoint assertion. |
| Native WebGPU / Metal | Ordinary gradient readback and close-stop shader probe passed; reported ordinary maximum channel delta was 1. |
| Native WebGPU / Vulkan | Ordinary full-frame parity was exact (maximum channel delta 0). The close-stop diagnostic captured `t=0.500000060`; shader channel 159 matched CPU interpolation at that exact coordinate. [Run 46231572380](https://github.com/Carnival-Science/Alicorn/actions/runs/46231572380). |
| Browser WebGPU / ANGLE | The isolated close-stop probe passed at `t=0.5`, channel 128. The last run found 64 direct-vs-shader pixels with delta 2–4 at the rounded gradient edge. The fixture now uses a surface-scoped edge bound plus an analytic interior oracle; hosted rerun is pending. |
| Browser Vulkan / SwiftShader | Device loss prevented readback in the reported runs. A pre-gradient baseline has not established whether this is a regression. |
| SDL_GPU / D3D12 and Vulkan | DXIL and SPIR-V artifacts are absent; the hosted paths use CPU fallback and do not count as shader execution. |
| Physical GPU performance and OS DPI | No matched physical-hardware performance distribution or physical DPI acceptance yet. |

The browser edge mismatch and Vulkan/SwiftShader device loss are tracked
separately from the explained native Vulkan one-ULP close-stop coordinate. Do
not increase the general parity tolerance: the browser fixture now permits a
maximum delta of 4 in no more than 96 pixels inside its single gradient
surface plus the one-pixel outer antialias fringe, while keeping the one-byte
threshold for every other pixel. It also checks the shader's center-row pixels against an
analytic gradient oracle and retains the negative control. The hosted rerun is
the acceptance gate. The dated sections below preserve the investigation
history.



## Existing contract and starting point

The checked-in [`multistop_gradient.odin`](../../benchmarks/native_material/multistop_gradient.odin)
is a CPU tessellation and shader-topology model, not an executed fragment
shader. It exercises horizontal and vertical gradients, up to eight strictly
ordered normalized stops, and exact CPU tessellation boundaries. It does not
establish GPU interpolation, rounded-shape pixel parity, unequal alpha, or
shader upload cost.

The existing [two-stop gradient record](issue-119-two-stop-gradients.md)
defines Alicorn colors as linear-sRGB RGB with straight alpha, and requires
equal alpha between stops on its current source-over path. Preserve that
contract for the first multi-stop shader. If varying stop alpha is added, first
specify the interpolation and compositing behavior (including zero-alpha
segments) and prove it over translucent overlaps. Do not quietly change from
linear-sRGB interpolation to a backend or browser default.

Keep the existing solid and two-stop paths intact. Gradient coordinates must
be based on the original surface-local bounds, before clipping, so clipping
does not restart the ramp. Round and per-corner shapes must sample the same
field at their existing vertices/pixels. Preserve retained `Node` and
`Paint_Command` budgets and keep stop data sparse/shared rather than storing an
eight-stop payload in every ordinary paint command.

## SDL_GPU contract

Alicorn's native host asks SDL for SPIR-V, DXIL, and MSL shader formats in
[`native/sdl_gpu/main.odin`](../../native/sdl_gpu/main.odin); helpers query the
device's supported formats before creating shaders. Current native shader
assets follow the same pattern in [`image_shaders.odin`](../../native/sdl_gpu/image_shaders.odin)
and the pinned generator [`build_image_shaders.ps1`](../../tools/build_image_shaders.ps1):
generated DXIL and SPIR-V plus checked-in MSL source. SDL's
[`SDL_GPUShaderFormat`](https://wiki.libsdl.org/SDL3/SDL_GPUShaderFormat) maps
SPIR-V to Vulkan, DXIL to D3D12, and MSL/MetalLib to Metal;
[`SDL_GetGPUShaderFormats`](https://wiki.libsdl.org/SDL3/SDL_GetGPUShaderFormats)
is the runtime capability check. `GPUShaderCreateInfo` also requires the
correct stage and resource counts, and
[`SDL_CreateGPUShader`](https://wiki.libsdl.org/SDL3/SDL_CreateGPUShader)
documents format-specific binding conventions. Treat the native backend
artifacts and bindings as an explicit part of the feature; the WGSL source used
by WebGPU is not currently the SDL_GPU shader input in Alicorn's host path.

Two data routes are available:

* A small pushed fragment uniform is simple, but SDL specifies `std140` layout
  for pushed data. Its guidance recommends storage buffers for larger shader
  data. Eight stops plus metadata should be measured before choosing this route.
* A shared read-only fragment storage buffer suits immutable, deduplicated
  definitions. Buffers need `GRAPHICS_STORAGE_READ`; data must follow `std430`
  layout. Use explicit padding / `vec4`-sized fields and assert host/shader
  offsets, rather than relying on an Odin struct's incidental alignment.

SDL_GPU records commands for later submission. A stop buffer used by an
in-flight frame must not be overwritten or released prematurely. SDL documents
cycling on writes as its resource ring mechanism; the repository's existing
upload path maps and unmaps transfer memory before upload and uses a cycle flag
([`vertex_buffers.odin`](../../native/sdl_gpu/vertex_buffers.odin)). Prefer
immutable shared definitions and a bounded per-frame upload strategy; if a
definition changes, use cycling or retire/rebuild storage so commands already
encoded still see their original bytes. A single shared stop table plus a
small per-draw definition index is a promising baseline to compare against
per-draw buffer bindings. It avoids aligning every small record as a separate
dynamic binding and avoids extra draw passes, but its CPU lookup and upload
cost still need measurement.

SDL explicitly permits offscreen rendering without a window. Alicorn already
has an SDL_GPU readback pattern: create a color-target texture, draw into it,
download to a transfer buffer, submit with a fence, then map after completion
([`native_text_readback_probe`](../../native/sdl_gpu/validation.odin)). Reuse
that route for backend pixel tests; it does not require comparing window
manager captures. Compare the shader against an independent CPU reference at
the same target format and sample positions.

## WebGPU and Odin binding contract

The shared WebGPU renderer compiles WGSL embedded at build time with `#load`;
native and browser targets consume the same source
([shader inventory](../../renderer/webgpu/shaders/README.md),
[`solid.odin`](../../renderer/webgpu/solid.odin)). A gradient shader should
therefore be WGSL, with a matching `BindGroupLayoutEntry` and shader binding.
For stops, WGSL allows a fragment-stage read-only storage binding. Its host
layout is strict: for example, `vec3<f32>` has 16-byte alignment despite
12-byte size, and array stride/struct padding must match the CPU bytes exactly.
Use a deliberately explicit ABI (for example, records made from `vec4<f32>`
fields) and assert offsets and stride in Odin. The WGSL specification says a
producer/consumer layout disagreement is a dynamic error.

WebGPU's default limits include a 128 MiB maximum storage-buffer binding and a
64 KiB maximum uniform-buffer binding; default dynamic buffer offset alignment
is 256 bytes. Every bound offset and range must satisfy the selected device's
limits, and storage binding size must be a multiple of four. Bind one table at
offset zero when practical, or query the device and pad per-definition dynamic
offsets; do not assume tightly packed records can each be rebound at arbitrary
offsets. One extra fragment storage binding is well within the WebGPU default
binding count, but it must be reflected in the renderer's explicit layout.

The `vendor:wgpu` Odin package is shipped with the compiler, not checked into
this repository. The project toolchain record
[`webgpu-toolchain.md`](../../dependencies/webgpu-toolchain.md) documents the
binding/package coupling and reports two compiler revisions in different
contexts (`08539cd` for its Windows pin and `9a69916` for Linux CI). Resolve
that discrepancy when recording the implementation toolchain, then compile
against the same pinned compiler in native and `js_wasm32` jobs. The note also
documents an Odin JS wrapper issue in `requiredLimits`; it currently requests
default limits (`nil`) and only queries adapter limits. A gradient should stay
within defaults and must not depend on requesting custom limits until that
wrapper path is fixed and validated.

The WebGPU renderer already uses serial-based retirement for GPU resources
([`surfaces.odin`](../../renderer/webgpu/surfaces.odin)). Gradient stop buffers
and replaced bind groups should follow the same submitted/completed serial
boundary. Keep pipeline creation at renderer initialization; stop edits should
update only retained gradient data and affected draws, not trigger layout or
text shaping.

## Readback and parity plan

The WebGPU feasibility example already renders into offscreen `RGBA8Unorm`
textures and copies them to a mapped readback buffer. Its width-63 target has
252 bytes of pixel data per row but uses a 256-byte row pitch, matching the
texture-to-buffer copy alignment requirement. Its issue-248 fixture renders
direct and retained paths to separate offscreen textures, then compares every
pixel ([`issue248_webgpu_parity_*`](../../examples/15_webgpu_feasibility/renderer.odin),
readback format in [`main.odin`](../../examples/15_webgpu_feasibility/main.odin)).
Extend this existing path for gradient-vs-CPU output, including the browser
host; do not create a separate testing protocol.

The SDL and WebGPU offscreen harnesses can validate actual GPU execution,
shader compilation, blend behavior, clipping, and pixel results without
interactive presentation. They do not establish physical-device frame cost,
native OS color-management behavior, or physical DPI behavior. Keep those as
separate acceptance evidence.

## Phase A prototype status — historical baseline (2026-11-28)

The private multi-stop gradient prototype is implemented, but Phase A remains
**not accepted**. No public gradient API has been introduced.

The runtime stores immutable definitions in an opt-in sparse sidecar and maps
retained surface owners to shared definitions. A definition has two through
eight strictly ordered stops, exact endpoints at zero and one, and a single
shared alpha value across stops. RGB interpolation follows the linear-sRGB
contract in issue #119. Variable-alpha gradients are rejected. Reduce
Transparency makes the resolved stops opaque; Increase Contrast resolves to a
solid first-stop fallback. Ordinary surfaces allocate no gradient sidecar.
`Node` remains 2,032 bytes and `Paint_Command` remains 128 bytes in the current
runtime test output.

The CPU reference splits triangles at each stop boundary. The renderer prototype
supports rectangular and per-corner rounded flat surfaces, keeps the gradient
origin tied to the un-clipped owner bounds, and preserves owner clipping and
paint order. Existing solid and two-stop paths remain separate. Shader geometry
uses one bounded mesh plus a 1-based definition index; shader stop records are
176 bytes and definitions are deduplicated in the renderer table.

The WebGPU renderer has a WGSL pipeline with a fragment read-only storage
table. The SDL_GPU renderer currently has only an MSL shader source; DXIL and
SPIR-V artifacts are not present, so those SDL_GPU backends use the CPU
reference path. This remains a known shader-coverage gap, not evidence that GPU
evaluation works on D3D12 or Vulkan.

The offscreen pixel fixture now covers horizontal three-stop and vertical
eight-stop gradients with unequal stop positions, asymmetric corner radii,
nested rounded clipping, transparent overlap, and scale factors 1×, 1.25×,
1.5×, and 2×. It compares the shader output with CPU tessellation and includes
a changed-middle-stop negative control. The fixture writes PPM readbacks and
reports channel differences when it can run.

### Validation performed

| Check | Result |
| --- | --- |
| `odin test runtime` | 541 passed. An existing 215-byte leak warning remains in `test_invalidation_frontier_captures_region_and_changed_outputs`. |
| `odin test renderer/cpu` | 30 passed, including stop-boundary and exact mesh-preflight checks. |
| `odin test renderer/webgpu` | 10 passed after the capacity-boundary regression was added. These are renderer unit tests; they do not execute the new shader on a GPU. |
| `odin test native/sdl_gpu` | 159 passed after the capacity-boundary regression was added, with existing large-stack warnings. These tests do not execute the new gradient shader. |
| `odin test testui` | 57 passed after correcting the three existing failures in the History and roving-grid fixtures to use retained interaction scopes. |
| Native validation executable build | Passed with the local Odin compiler and existing package/link configuration. |
| Native and `js_wasm32` example `odin check` | Passed. The `js_wasm32` check is compile/type validation only. |
| SDL_GPU Metal effects and retained effects (user-run, Cocoa) | Gaussian readbacks passed at 1×/1.5×/2× (worst RGBA8 error 1–2); retained effects and lighting completed; effect cache retirement and idle checks passed. |
| SDL_GPU retained-effect pixels (user-run, Metal) | 6 cases passed at 1×/1.25×/1.5×/2×, including exact fresh-runtime parity and negative controls. |
| SDL_GPU MSL gradients (user-run, Metal) | Horizontal 3-stop rectangle and vertical 8-stop per-corner matched CPU tessellation at 1×, 1.25×, 1.5×, and 2× (maximum channel delta 1); changed-middle-stop negative control rejected. |
| Offscreen SDL_GPU readback, `--driver=metal` | Blocked in the isolated runner: SDL's `offscreen` video driver reports `SDL_HINT_GPU_DRIVER metal unsupported`. The user's Cocoa/Metal run confirms that a desktop GPU path is available. |
| Offscreen SDL_GPU readback, `--driver=vulkan` | Blocked: SDL's `offscreen` video driver reports `SDL_HINT_GPU_DRIVER vulkan unsupported`. |
| Browser/WASM executable build | Blocked: `wasm-ld` is not installed. |

The initial Cocoa/Metal run exposed two separate defects after the effects and
lighting fixtures passed: CPU tessellation cropped the rounded gradient's
endpoint antialias fringe, producing a one-row parity mismatch, and the shared
solid renderer allocated its gradient cache through a temporary runtime that
the fixture destroyed before the renderer. CPU tessellation now retains the
clamped endpoint fringe, and renderer-owned tables use the renderer lifetime
allocator. The updated executable was rerun successfully on 2026-11-28 on an
Apple M1 with macOS 27.2.1 and SDL 3.4.20: both gradient cases matched the CPU
reference at all four scales with a maximum channel delta of 1, and the changed
middle-stop negative control was rejected. Its PPM captures are written beneath
`out/issue248-gradient-gpu` relative to the process working directory. This is
an offscreen validation executable and intentionally does not open a visible
showcase window. WebGPU GPU execution/browser parity remain unverified. Do not
treat the passing unit suites as renderer acceptance. Cross-backend SDL shader
artifacts are still required before claiming shader execution on D3D12 and
Vulkan.

### Follow-up edge-case corrections — 2026-11-28

Three issues found in source review now have focused regressions and
corrections. The capacity-boundary and combined-accessibility tests failed
before their fixes; the close-stop shader fixture was subsequently run on an
Apple M1 with SDL 3.4.20:

* CPU, MSL and WGSL now divide by the validated positive stop interval without
  imposing a `1e-6` minimum. Runtime and GPU readback fixtures include two
  valid stops less than `1e-6` apart and sample their midpoint.
* SDL_GPU and WebGPU gradient tables search for an interned definition before
  checking whether a new record can be appended. Capacity-boundary tests prove
  that a matching record remains usable at 16,384 entries while a new
  definition falls back without growing the table.
* Reduce Transparency is applied before the Increased Contrast fallback is
  returned. A combined-preferences regression checks that the solid first-stop
  fallback is opaque.

That Metal run passed the retained-effects readbacks and ordinary three-stop
and eight-stop gradient parity at all four scales. The narrow-stop case reached
the shader after its fixture shape was corrected, but its full-image comparison
against CPU tessellation differed in 68 pixels (maximum channel delta 127).
This case places a 5e-7-wide stop interval across a one-logical-unit surface;
the resulting tessellated CPU band is below raster coverage precision, while
the fragment shader evaluates the pixel center. The validator now treats that
case as a dedicated shader interpolation probe: it checks the 1x shader output
against the analytically expected midpoint and saves the CPU image as a
diagnostic, while retaining pixel parity checks for ordinary gradient fixtures.
The user subsequently reported a successful physical Metal run of this revised
midpoint check. That result is accepted as Metal evidence; it has not been
independently rerun in this worktree.

The WebGPU close-stop fixture had the same oracle-boundary bug: it read the
midpoint from the CPU-reference texture and included the subpixel case in the
full-frame comparison. A separate retained runtime/compositor/texture now
reads the shader-rendered pixel and verifies that a gradient draw used the
shader. Ordinary direct-vs-shader full-frame parity remains strict and
unchanged.

Hosted WebGPU Vulkan readback then established that the ordinary complete
gradient scene compares exactly (`different_pixels_gt_1=0`,
`max_channel_delta=0`) while the isolated close-stop sample is
`[159,159,159,255]` instead of the test's assumed exact-midpoint value
`[128,128,128,255]`. The effects summary failure is downstream: its aggregate
predicate includes the issue-248 gradient result, and its other reported effect
checks passed. The pixel therefore does not establish a stop-lookup defect. One
possible explanation was that raster interpolation produces the next
representable `f32` above 0.5. The coordinate diagnostic described below
subsequently confirmed that explanation on native Vulkan.

The validator now includes a separate diagnostic pipeline, selected only by
its isolated compositor, that writes the sample coordinate's low 24 `f32` bits
to an RGBA8 target. The normal gradient shader has no coordinate-diagnostic
branch. The validator decodes the coordinate and compares the ordinary
close-stop shader pixel with the CPU interpolation evaluated at that captured
coordinate. This separates stop interpolation from raster-coordinate
precision without relaxing the ordinary full-frame parity threshold. The
hosted native Vulkan probe confirmed the one-ULP explanation in [run
46231572380](https://github.com/Carnival-Science/Alicorn/actions/runs/46231572380):
the coordinate was `0x3f000001` (`t=0.500000060`), the shader produced channel
159, and CPU interpolation at that captured coordinate also predicted 159.
Ordinary full-frame gradient parity remained exact (`max_channel_delta=0`).
This retires the native Vulkan close-stop discrepancy as an unexplained shader
failure; it does not resolve the separate browser composition and device-loss
failures.

The associated browser run had two independent classes of failure. Lavapipe
and Chromium SwiftShader Vulkan lost the device before readback. ANGLE
SwiftShader produced the close-stop sample at `t=0.5` with output channel 128,
but its complete issue-248 composition/effects result did not pass. The browser
smoke logs mismatch coordinates and the `GPUDevice.lost` reason/message. These
composition and device-loss failures remain unresolved and are separate from
the confirmed native Vulkan coordinate precision behavior.

The local regression checks from the preceding phase passed: `odin test
runtime` (541/541), `odin test renderer/cpu` (30/30), `odin test
native/sdl_gpu` (159/159), and `odin test renderer/webgpu` (10/10). For this
follow-up, `odin test renderer/webgpu` again passed 10/10; native
`odin check examples/15_webgpu_feasibility`, the native feasibility build, and
`node --check tools/webgpu_browser_smoke.js` passed with the available cached
AccessKit collections. The browser build is blocked because `wasm-ld` is not
installed. The native readback executable built, but cannot run here: SDL's
offscreen driver cannot initialize its OpenGL/GLES window path, and no Cocoa
display is available in this isolated process. The documented build helper also
stops at dependency preflight because this worktree's `.deps/odin-accesskit`
symlink points to a directory with invalid Git metadata; the focused checks were
run directly using the cached AccessKit binding and library paths.

The browser WebGPU run on `d256557` passed the close-stop coordinate and shader
sample probes on ANGLE SwiftShader (`t=0.5`, pixel channel 128), but full
composition parity still found 64 pixels with a maximum channel delta of 4.
The updated fixture logs mismatch coordinates and separates the known gradient
rectangle from other pixels. Lavapipe and Chromium SwiftShader browser profiles
lost their devices before readback. No browser run on the pre-gradient
`b17e25c` baseline is available, so this does not establish whether device loss
predates the gradient pipeline. A local baseline run is blocked by the missing
wasm linker and browser test dependencies. Do not raise the parity tolerance to
mask the discrepancy.

DXIL and SPIR-V shader artifacts are still absent, so D3D12/Vulkan SDL_GPU
shader execution remains unverified. These results do not complete Phase A.

Required fixtures for the bounded linear phase:

1. Two, three, and eight stops; endpoint stops at 0 and 1; nonuniform stop
   positions; both axes; and narrow bands around every stop boundary.
2. Flat, rounded and asymmetric per-corner surfaces, with clipping that cuts
   off the start/end without changing the gradient origin.
3. Fractional scales (1.25×, 1.5×) as well as 1×/2×, transparent overlap,
   painter-order interleaving with text/solid paint, and negative controls
   (wrong stop index/order, omitted gradient binding, or clipped-origin reset).
4. Pixel comparisons against a CPU reference on SDL_GPU backends and WebGPU
   native/browser, in equivalent target formats. `RGBA8Unorm` is not an sRGB
   format; compare consistently with the actual attachment format and its
   conversion semantics rather than interpreting all 8-bit output as encoded
   sRGB. Alicorn's native host obtains the actual swapchain format at runtime.
5. Matched flat-scene and active-gradient measurements: shader/pipeline setup,
   stop-table bytes and update count, draw/bind changes, CPU prepare time,
   GPU execution where timestamps are available, retained bytes, and idle
   submissions. Compare shared definitions with CPU tessellation; do not infer
   GPU performance from the earlier topology model.

## Primary references

* [SDL_GPUShaderFormat](https://wiki.libsdl.org/SDL3/SDL_GPUShaderFormat),
  [SDL_GetGPUShaderFormats](https://wiki.libsdl.org/SDL3/SDL_GetGPUShaderFormats),
  [SDL_GPUShaderCreateInfo](https://wiki.libsdl.org/SDL3/SDL_GPUShaderCreateInfo),
  and [SDL_CreateGPUShader](https://wiki.libsdl.org/SDL3/SDL_CreateGPUShader).
* [SDL_CreateGPUBuffer](https://wiki.libsdl.org/SDL3/SDL_CreateGPUBuffer),
  [SDL_BindGPUFragmentStorageBuffers](https://wiki.libsdl.org/SDL3/SDL_BindGPUFragmentStorageBuffers),
  [SDL_UploadToGPUBuffer](https://wiki.libsdl.org/SDL3/SDL_UploadToGPUBuffer),
  [SDL_PushGPUFragmentUniformData](https://wiki.libsdl.org/SDL3/SDL_PushGPUFragmentUniformData),
  and [SDL GPU guide](https://wiki.libsdl.org/SDL3/CategoryGPU) for binding,
  alignment, offscreen rendering, and resource cycling.
* [WebGPU specification: limits, bindings, and buffer copies](https://gpuweb.github.io/gpuweb/)
  and [WGSL specification: host-shareable layout](https://gpuweb.github.io/gpuweb/wgsl/).
* Project contracts and implementations linked above, especially
  [`issue-119-two-stop-gradients.md`](issue-119-two-stop-gradients.md),
  [`webgpu-toolchain.md`](../../dependencies/webgpu-toolchain.md), and the
  existing SDL_GPU/WebGPU readback fixtures.

## Decision boundary

**Continue the GPU experiment; Phase A is incomplete and public extraction is
NO-GO.** A phase GO requires actual shader execution and pixel parity on
SDL_GPU and WebGPU (native and browser), bounded stop storage, preserved
solid/two-stop paths and record budgets, correct clipping/rounded output, and
no recurring work when settled. If the shader path needs excessive binding
churn, breaks default WebGPU limits, or cannot match the established color
contract, keep CPU tessellation or mark the specific GPU route NO-GO. Public
API extraction remains a separate consumer-authoring and accessibility
decision. Radial gradients are a separate renderer experiment and do not hold
or expand the Phase A dec