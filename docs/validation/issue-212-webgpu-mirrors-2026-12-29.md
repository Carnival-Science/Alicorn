# Issue #212: WebGPU validation mirrors for SDL_GPU-only suites

Date: 2026-12-29

Branch: `test/webgpu-validation-mirrors` (based on `2fc26a85`)

Environment:

| Pin | Value |
| --- | --- |
| Host | Windows x64 |
| GPU | NVIDIA GeForce RTX 2080 SUPER |
| Backend | WebGPU D3D12 (`wgpu-native` v29.0.1.1 from the Odin vendor tree) |
| Odin | `dev-2026-11-nightly:08539cd` (`C:\odin\odin.exe`) |
| Test runner | `tools\validate_webgpu_mirrors.ps1 -Odin C:\odin\odin.exe`, one test thread |

This record covers the #212 removal-gate item "useful SDL_GPU tests have WebGPU
equivalents", initially for the P1 weight: the 348-case blend matrix, retained
backdrop effects, and the icon/image readback validations. `native/sdl_gpu`,
`runtime`, `testui` and `ui` were not modified by this branch.

## What was added

| File | Role |
| --- | --- |
| `tests/fixtures/blend_matrix/blend_matrix.odin` | Backend-neutral 348-case matrix: family counts, commands, CPU-owned mask sampling, RGBA expectation formulas, stats, and a three-callback `Backend` contract. |
| `renderer/webgpu/validation_support_test.odin` | Shared real-GPU offscreen readback helper using production `Compositor_Prepare`, `Compositor_Encode`, queue submit, map-read, and serial commit/complete. |
| `renderer/webgpu/blend_validation_test.odin` | WebGPU adapter for the shared blend matrix plus WebGPU glyph-mesh sample extraction. |
| `renderer/webgpu/effects_validation_test.odin` | WebGPU retained-effects Gaussian oracle matrix and cache/invalidation/geometry/budget probes. |
| `renderer/webgpu/icon_validation_test.odin` | WebGPU icon atlas readback, immutable page upload, and mesh reuse mirror. |
| `renderer/webgpu/image_validation_test.odin` | WebGPU SDR and linear/sRGB image readback mirror. |
| `tools/validate_webgpu_mirrors.ps1`, `.sh` | Reproducible runner for the new mirrors plus the existing shared WebGPU readback mirrors. |

All new tests drive the production WebGPU compositor and shaders. No test-only
render pipeline or replacement shader is used, and readbacks are checked against
the CPU-owned expected values or dense CPU Gaussian oracle.

## Mirror architecture

### Shared blend case definitions

The 348-case blend matrix was extracted into
`tests/fixtures/blend_matrix` rather than reimplemented inside the WebGPU test.
The shared module owns:

- `SIZE == 128`, `EXPECTED_CASES == 348`, the seven family names and expected
  family counts (`48, 192, 24, 24, 24, 24, 12`);
- the straight-alpha source-over formula (`over`), sample/pixel helpers,
  per-corner expectations, CPU-owned icon-atlas sampling, and check routines;
- the complete case loop: scene setup (geometry surfaces, QOI image, tiny host
  text run), all scales (`1, 1.25, 1.5, 2`), backgrounds (`alpha 0, 0.4, 1`),
  16 per-corner masks, layering, mixed-family stamp, and stats.

The backend-specific seams are explicit callbacks:

- `readback(display, scale, background, pixels)` - render one command list to
  RGBA8_UNORM and return tightly packed pixels;
- `text_samples(scale)` - locate full-coverage and antialiased texels in the
  CPU text atlas through the backend's retained glyph mesh;
- `setup_text(rt)` - install the `"O"` 24 px host run.

The WebGPU adapter changes only those seams: the readback calls
`WebGPU_Compositor` on a 128x128 `RGBA8Unorm` target, and text setup uses
`runtime_host_text_run_set` (the SDL_GPU renderer registers host runs on its
`Native_Text_Renderer` instead). Expected coverage never comes from GPU
readback or a blend enum.

`native/sdl_gpu/blend_validation.odin` was deliberately left byte-identical in
this branch to honor the validation boundary, so its inline matrix remains the
reference definition and is copied, not yet wired, to the shared module. A
thin SDL adapter can consume the shared module later without changing the 348
case definitions.

### Effects mirror

The effects test uses the WebGPU compositor's production backdrop path:

- **Nine dense Gaussian readback cases**: sigma `1, 4, 8` at scales `1, 1.5,
  2` over the 384x256 surface/text scene, region `{16,16,128,96}`, clip
  `{24,20,116,92}`, with the red overlay surface after the effect marker. The
  isolated local prefix is rendered through the same WebGPU compositor and
  clear color the production capture uses, then filtered by a dense CPU
  Gaussian (`cpu_renderer.Backdrop_Effect_Gaussian_Weights`, every integer
  coefficient). Every pixel of the full frame is compared with tolerance 3.
- **Cache reuse and invalidation**: an unchanged prefix reuses the completed
  capture/filter output; a changed prefix fill recaptures/filters and changes
  pixels while reusing the Gaussian mesh.
- **Geometry payload revision**: replacing a retained custom geometry payload
  keeps the geometry handle, advances its payload revision, changes the effect
  source generation, recaptures/filters without rebuilding the Gaussian mesh,
  and changes output pixels.
- **Over-budget fallback parity**: a valid plan above the 48 MiB aggregate
  budget (`52,013,000` bytes vs `50,331,648`) skips only the marker; the frame
  is byte-identical to the same display with the marker omitted.

The legitimate backend difference is the capture clear: WebGPU composites over
its opaque prefix clear (`0.035, 0.045, 0.065, 1`) while the SDL_GPU isolated
probe uses a transparent source clear. The mirror therefore compares WebGPU
against the dense CPU filter applied to the same WebGPU-rendered source, as the
#104/#110 pattern requires, rather than reusing SDL's transparent-source byte
expectations.

### Icon and image mirrors

The icon mirror reuses the exact SDL_GPU expected formula from CPU-owned atlas
coverage (four scales, one/two layers, two tints, 24 readbacks) and also checks
that the immutable atlas page uploads once (`786432` bytes) and identical
repaints reuse the retained mesh. The image mirror uses the same QOI colors,
two target formats (`RGBA8Unorm`, `RGBA8UnormSrgb`), four scales, and clipped
vs unclipped cases (48 readbacks), comparing every pixel against the SDL-style
sRGB decode/encode and straight-alpha CPU oracle.

## Results

Command:

```powershell
.\tools\validate_webgpu_mirrors.ps1 -Odin C:\odin\odin.exe
```

Observed local run (single test thread, warm run): **8 tests passed in
19.53 s**.

| Suite | Coverage | Result |
| --- | --- | --- |
| Blend matrix | 348 cases: Surface 48, Per_Corner_Surface 192, Geometry 24, Icon 24, Image 24, Text 24, Mixed 12; RGBA tolerance 2 bytes | 348/348 passed, 0 failed, family counts exact |
| Effects Gaussian matrix | 9 cases: sigma 1/4/8 x scale 1/1.5/2, full-frame dense CPU Gaussian comparison, tolerance 3 | 9/9 passed; worst RGBA8 error 2 (most 1) |
| Effects cache/invalidation/budget | Cache reuse, prefix fill invalidation, geometry payload revision, over-budget fallback parity | Passed |
| Icon validation | 24 readbacks, 256x128 transparent source-over, tolerance 2 | 24/24 passed; atlas uploads 1, atlas bytes 786432, mesh cache hits 8 |
| Image validation | 48 readbacks, 2 formats x 3 colors x 4 scales x 2 clip cases, tolerance 2 | 48/48 passed |
| Existing color reference | 8 shared bands on WebGPU | Passed |
| Existing rounded clip | Shared rounded-clip scene/scroll at 4 scales plus negative control | Passed |
| Existing text specimen | Glyph pixels/x-heights/moved at 4 scales | Passed (worst 1, 0 failed) |

The run also printed `effects_gaussian_readback` per-case radii/tap counts and
`blend_gpu_family` counts; the unified runner has no compile-time warnings or
errors in these suites.

Run validation for unchanged packages is recorded in the branch report; the
diff itself touches only `renderer/webgpu`, `tests/fixtures/blend_matrix`,
`tools/validate_webgpu_mirrors.*`, and documentation.

## Remaining unmirrored SDL_GPU validation work

| SDL_GPU suite / phase | Assessment | Status |
| --- | --- | --- |
| `caption_validation_windows.odin` | Not backend-neutral. Uses `Win32_Menu_State`, `native_menu_overlay_commands`, synthetic DWM measurements, caption mask geometry, and real Win32 window maximize/restore/hit-test plus SDL_GPU capture. Caption glyph checks are embedded in Windows host chrome/menu code. | Unmirrored; needs shared host chrome/menu overlay commands before a WebGPU test is meaningful. |
| `presentation_validation.odin` | SDL_GPU host boundary/presenter ownership, window-frame intermediate target, pointer pairing, lifetime, and SDL cost measurements. Not a renderer pixel oracle. WebGPU has its own presenter/device-loss tests (`presenter_test`, `presenter_temp_test`, `device_loss_test`) and hosted host-parity records. | Backend/host-specific; no mirror planned as a renderer test. |
| `rectangle_validation.odin` | Shared CPU rectangle mesh and CPU compositor oracle are backend-neutral and could feed a WebGPU surface readback. The wxWidgets GDI reference capture, SDL_GPU renderer vertex-budget internals, and cost/repaint benchmarks are backend-specific. | Unmirrored; candidate future readback mirror. |
| `point_marker_validation.odin` | Same shape as rectangles: shared CPU marker geometry/coverage oracle is mirrorable; wx reference capture, SDL_GPU renderer internals, and performance sweep are not. | Unmirrored; candidate future readback mirror. |
| `gpu_canvas_validation.odin` | Issue #164 research-only public-vs-private custom SDL_GPU pass prototype with wx capture and cost measurements. WebGPU deliberately exposes no public GPU canvas. | Not mirrorable by design. |
| `issue248_validation.odin` / `issue248_gpu_validation` called from effects | Private research-only retained surface gradient/shadow sidecar oracle. WebGPU has cache unit coverage (`solid_test.odin`) and example 15 parity traces, but no full WebGPU gradient/shadow oracle mirror was added here. | Unmirrored; research/private sidecar. |
| Extra phases of `blend_validation.odin` beyond the 348-case matrix | Gradient readback/dense reference, shape readbacks, seeded CPU paint-reference replay (32 scenes plus fixed clip regression), motion-clip GPU regression, and stage/GPU timing benchmarks. Parts are covered by existing WebGPU `rounded_clip`/`text_specimen`/`color_reference`/solid tests, but the SDL-specific seeded replay and benchmark harnesses are not mirrored. | Partially covered; remaining phases unmirrored. |
| Extra phases of `effects_validation.odin` beyond the mirrored probes | Diagnostics PPM capture path, warm timing/cost matrix, #105 lighting prototype (NO-GO research), and multi-marker composition (already covered by example 15 fixture, not a new renderer test). | Partially covered; remaining phases unmirrored. |
| Second device-recreation cycle in `icon_validation.odin` | WebGPU device-loss/recreation lifetime is covered separately by `device_loss_test.odin`; the icon mirror runs one device lifecycle. | Covered elsewhere. |

Existing WebGPU mirrors already present before this change (and re-verified by
the runner): shared color reference, rounded clip, text specimen, device-loss
presenter lifetime. The listed remaining suite assessments are the ones still
requiring shared-module extraction or host-chrome separation before `#212`
completion.
