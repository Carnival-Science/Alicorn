# Issue #292 P1: native binary size and startup distributions

Measured on 2026-12-22 on the `perf/issue-292-footprint-metrics` branch from
`master` `30cecb7` (the merged #292 P1 backend-restriction and descriptor-limit
work), on the same physical Windows host for both deliverables. This record
delivers the measurement portion of M1 (binary/on-disk cost) and the startup
portion of M3. It does not change product optimization policy, does not edit
`CHANGELOG.md`, and makes no optimization claims beyond the measured baseline.

## Environment and toolchain

- Windows 10 build 19045, AMD Ryzen 5 7600X (6 cores / 12 logical), 15.2 GiB
  visible RAM.
- NVIDIA GeForce RTX 2080 SUPER (D3D12 driver 32.0.15.9597, Vulkan 595.97) and
  AMD Radeon(TM) Graphics integrated GPU (D3D12 driver 31.0.24002.92, Vulkan
  23.40.02), both present and exposed to wgpu for every run.
- Odin `C:\odin\odin.exe`, `dev-2026-11-nightly:08539cd`.
- SDL3 3.4.20 (`SDL3.dll` 2,848,768 B), wgpu-native v29.0.1.1
  (`wgpu_native.dll` 9,117,696 B, source `6aed5095`), AccessKit C 0.23.1
  (static `accesskit.lib` 9,258,382 B; shared `accesskit.dll` 358,912 B).
- Source base `30cecb7`; the measurement branch adds the opt-in
  `[alicorn-webgpu-startup]` line under `--timings` and the harness scripts.
  Raw summary JSON/CSV are archived under
  `docs/validation/raw/issue-292-footprint-startup-2026-12-08/`; the startup
  summary records `alicorn_commit=30cecb7` because the instrumentation was
  uncommitted at capture time. The `sdl-gpu` rows in `startup-samples.csv` were
  captured before the SDL PASS-parser correction, so the SDL_GPU reference
  values in this record are computed from the archived
  `sdl-gpu-reference-logs/` PASS lines.

## Deliverable 1: binary size and dependency breakdown

### Reproduce

```powershell
# Builds the debug/minimal/size/speed matrix plus shared-AccessKit variants,
# writes PE audits, link maps, package zips, and summary.json under out/.
.\tools\measure_binary_size.ps1 -Odin C:\odin\odin.exe `
    -OutputDirectory out\issue-292\binary-size -IncludeStaticWgpu

# Standalone PE audit (sections, debug/PDB metadata, imports and functions).
python tools\audit_pe_imports.py <image.exe> [--functions] [--json audit.json]

# Link-map attribution (symbol gaps, embedded assets, library/object totals).
python tools\analyze_link_map.py speed.map --image speed.exe --large-gap 4096 `
    --asset name=path ... --json map.json
```

The link map is produced by the ordinary Odin lld-link invocation with
`-extra-linker-flags:"... /MAP:<file>"`. Static contributors are inferred from
the map's public and static symbol tables: each symbol's byte span runs to the
next symbol in its section; unnamed `.rdata` gaps above 4 KiB that are not an
embedded asset are reported separately as `unnamed data/literal gap` rather
than blamed on the previous symbol. Known embedded assets are located by exact
bytes in the PE image and attributed their exact file sizes. This is a linked-
byte attribution, not a link-time COMDAT audit.

### Executable and staged dependency sizes

Bytes are exact file lengths; `MiB` uses 1,048,576 bytes. All three apps use the
shared `SDL3.dll` import; the WebGPU example also stages `wgpu_native.dll`.
`debug` is `-debug` (Odin default `-o:none`); `minimal` is default `-o:minimal`;
`speed` is `-o:speed`; every configuration except `debug` is release/stripped
(no PDB, no COFF symbol table, no PE debug directory in the executable).

| App (build) | Config | EXE bytes | MiB | PDB bytes | Staged DLL bytes | Total |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 01_hello (SDL_GPU) | debug | 10,176,512 | 9.71 | 12,754,944 | 2,848,768 | 25,780,224 |
| 01_hello (SDL_GPU) | minimal | 9,747,968 | 9.30 | 0 | 2,848,768 | 12,596,736 |
| 01_hello (SDL_GPU) | size | 7,279,616 | 6.94 | 0 | 2,848,768 | 10,128,384 |
| 01_hello (SDL_GPU) | speed | 7,865,856 | 7.50 | 0 | 2,848,768 | 10,714,624 |
| 09_retained_motion (SDL_GPU) | debug | 10,220,032 | 9.75 | 12,722,176 | 2,848,768 | 25,790,976 |
| 09_retained_motion (SDL_GPU) | minimal | 9,793,024 | 9.34 | 0 | 2,848,768 | 12,641,792 |
| 09_retained_motion (SDL_GPU) | size | 7,301,632 | 6.96 | 0 | 2,848,768 | 10,150,400 |
| 09_retained_motion (SDL_GPU) | speed | 7,893,504 | 7.53 | 0 | 2,848,768 | 10,742,272 |
| 16_native_webgpu_ui (WebGPU) | debug | 10,971,648 | 10.46 | 13,561,856 | 11,966,464 | 36,499,968 |
| 16_native_webgpu_ui (WebGPU) | minimal | 10,481,664 | 10.00 | 0 | 11,966,464 | 22,448,128 |
| 16_native_webgpu_ui (WebGPU) | size | 7,688,192 | 7.33 | 0 | 11,966,464 | 19,654,656 |
| 16_native_webgpu_ui (WebGPU) | speed | 8,366,592 | 7.98 | 0 | 11,966,464 | 20,333,056 |

- Debug builds emit a sibling PDB of 1.25–1.29× the executable; release builds
  emit no PDB, have `coff_symbols=0`, and the PE has no debug directory. Odin
  `dev-2026-11-nightly:08539cd` has no `-strip` flag; a release build is the
  stripped distribution for Windows PE. The bundled DLLs still carry CodeView
  debug-directory references to their build-time PDB names (`SDL3.pdb`,
  `wgpu_native.pdb`), but no PDB is shipped and no external strip tool was
  needed to remove executable symbols.
- `-o:size` beats `-o:speed` by 586,240 B (7.45%) on 01_hello, 591,872 B
  (7.50%) on 09_retained_motion, and 678,400 B (8.11%) on 16_native_webgpu_ui.
  `-o:minimal` (the Odin default) is larger than `-o:speed` by 0.7–2.1 MB.
- AccessKit shared linkage: `-o:speed -define:ACCESSKIT_SHARED=true` shrinks
  01_hello from 7,865,856 to 7,617,024 B and 16_native_webgpu_ui from 8,366,592
  to 8,117,248 B, but adds `accesskit.dll` (358,912 B) and changes the import
  count. Static AccessKit is smaller on disk (total payload 10,714,624 vs
  10,824,704 B for 01_hello) and does not require a second bundled DLL.
- Static wgpu-native (`WgpuLinkage Static`, `AccessKitLinkage Shared`): the
  WebGPU executable grows from 8,366,592 to 16,871,424 B, `wgpu_native.dll`
  (9,117,696 B) is removed, and `accesskit.dll` (358,912 B) is added. Package
  directory is 20,116,307 vs 20,370,159 B; zip is 6,806,084 vs 6,856,768 B.
  Static wgpu-native therefore saves only ~0.25 MB uncompressed and ~51 KB
  compressed on this package while adding the shared-AccessKit dependency.

### Packaged release distributions (build_native_release.ps1 / package_app.ps1)

Package builds use the packagers' verified shared-SDL path and the pinned
`wgpu_native.dll`; the zip is `System.IO.Compression.CompressionLevel.Optimal`
over the complete package directory. Sizes include notices, manifest and all
resources.

| Package | Directory bytes | MiB | Zip bytes | MiB | Main contributors (uncompressed) |
| --- | ---: | ---: | ---: | ---: | --- |
| 01_hello shared-SDL | 10,738,226 | 10.24 | 3,401,814 | 3.24 | EXE 7,865,856; SDL3.dll 2,848,768; notices/manifest 23,602 |
| 16_native_webgpu_ui shared-SDL, shared wgpu | 20,370,159 | 19.43 | 6,856,768 | 6.54 | wgpu_native.dll 9,117,696; EXE 8,366,592; SDL3.dll 2,848,768; notices/manifest 37,103 |
| 16_native_webgpu_ui shared-SDL, static wgpu | 20,116,307 | 19.18 | 6,806,084 | 6.49 | EXE 16,871,424; SDL3.dll 2,848,768; accesskit.dll 358,912; notices/manifest 37,203 |

Compressed zip entry sizes show where the download goes for the WebGPU
package: `wgpu_native.dll` 3,252,291 B (47.4% of zip), WebGPU EXE 2,424,643 B
(35.4%), `SDL3.dll` 1,164,451 B (17.0%); all notices/manifest are under 12 KB
combined. For 01_hello zip: EXE 2,226,912 B (65.5%), SDL3.dll 1,164,451 B
(34.2%).

Shared-SDL release packaging was measured here. Static-SDL packaging was not
available in this checkout in this pass: `tools/build_native_release.ps1`
invokes the pinned SDL 3.4.20 CMake build; the first attempt failed in the
Visual Studio FileTracker on the long local checkout path (`FTK1011` under
`out/native-link/staging/<hash>/...`), and a short-path retry reached the
toolchain probe where this Windows PowerShell 5.1 host promotes a CMake
`unused-cli` warning on stderr to a terminating `NativeCommandError` under
`native_link.psm1`'s `$ErrorActionPreference='Stop'`. No static-SDL size is
claimed here.

### Embedded assets

Every normal Alicorn executable embeds its default fonts and full icon atlas
through Odin `#load`; the WebGPU example additionally embeds WGSL, and both
renderers embed the shader binaries compiled from the same tree. Assets are
located by exact bytes in the PE image; sizes below are the retained file bytes.

| Embedded asset set | Bytes | Where |
| --- | ---: | --- |
| Atkinson Hyperlegible UI/italic + Mono/italic fonts | 348,792 | every exe (runtime/default_fonts.odin) |
| Icon atlas pages `atlas_0.r8` + `atlas_1.r8` | 1,835,008 | every exe (runtime/icon_atlas_generated.odin) |
| SDL_GPU DXIL/SPIR-V/MSL shader files (18 files) | 64,484 | SDL_GPU exes; WebGPU exe also carries the SDL_GPU fallback |
| WebGPU WGSL sources (9 files) | 15,253 | WebGPU exe only |
| **Total embedded assets, SDL_GPU exe** | **2,248,284** | 28.6% of 01_hello speed exe |
| **Total embedded assets, WebGPU exe** | **2,263,537** | 27.1% of 16_native_webgpu_ui speed exe |

The bundled package adds only the small license/manifest files listed above;
no icon/font resources are shipped as loose package files for these examples.
The optional 2,695,116-byte Twemoji font is not embedded by these examples.

### PE import-table audit (release speed builds)

`tools/audit_pe_imports.py` parses the PE import table and records each DLL and
function name (the complete function lists are in the raw audit JSON). Counts:

| Image | Imported DLLs | Imported functions | Bundled/private dependencies | Notes |
| --- | ---: | ---: | --- | --- |
| 01_hello exe (speed) | 17 | 316 | SDL3.dll (2,848,768 B) | 110 SDL functions, 120 kernel32, 39 user32, 7 uiautomationcore |
| 16_native_webgpu_ui exe (speed) | 18 | 382 | SDL3.dll, wgpu_native.dll | 114 SDL functions, 60 wgpu functions, 120 kernel32, 40 user32 |
| SDL3.dll | 11 | 360 | system only | GDI32/USER32/WINMM/SETUPAPI/IMM32/KERNEL32 etc. |
| wgpu_native.dll | 15 | 142 | system + VCRUNTIME140.dll prerequisite | includes UCRT api-set forwarders, ole32/user32/gdi32/opengl32/setupapi |

- The WebGPU executable adds one imported DLL (`wgpu_native.dll`) and 60 wgpu
  entry points over the SDL_GPU-only executable; both executables carry the
  same SDL3/Windows/UIA/DirectWrite/ComCtl/dwmapi import family.
  `wgpu_native.dll` imports `VCRUNTIME140.dll` (declared runtime prerequisite
  in the WebGPU package metadata); the 01_hello package declares no extra
  runtime prerequisite.
- The packaged 16_native_webgpu_ui manifest records 27 Windows inbox/import
  dependencies and two bundled private DLLs (`SDL3.dll`, `wgpu_native.dll`);
  the 01_hello manifest records 21 system imports and one bundled DLL.

### Link-map attribution (speed builds)

Section totals (map sections) are 7,838,406 B (01_hello), 7,865,994 B
(09_retained_motion) and 8,336,200 B (16_native_webgpu_ui); the PE file adds
head/alignment and the `.reloc` section. `unnamed data/literal gap` is the
honest residual: `lld-link`'s map gives symbol starts, not sizes, and large
compiler-emitted `.rdata` tables/literals between named symbols are not named
per package. Known embedded assets are split out exactly; the largest remaining
gaps follow unicode/simple_fold, compress_deflate and runtime map tables.

| Linked-byte group | 01_hello | 09_retained_motion | 16_native_webgpu_ui |
| --- | ---: | ---: | ---: |
| Embedded assets (exact) | 2,248,284 | 2,248,284 | 2,263,537 |
| Unnamed data/literal gap (residual) | 2,820,487 | 2,824,511 | 2,908,027 |
| Odin app/object code+data (all packages) | 2,133,536 | 2,156,720 | 2,501,248 |
| &nbsp;&nbsp;`alicorn` runtime/UI group | 869,638 | 873,094 | 935,922 |
| &nbsp;&nbsp;`alicorn_sdl_gpu` host/renderer | 364,843 | 365,355 | 272,011 |
| &nbsp;&nbsp;`parse`, `fmt`, `png`, `runa`, `cpu_renderer`, `os`, ... | rest | rest | rest |
| &nbsp;&nbsp;`sdl3_host` + `webgpu_renderer` + `main` | — | — | 107,938 + 99,224 + 63,888 |
| Static AccessKit Rust library | 236,918 | 236,918 | 236,922 |
| MSVC CRT (`libucrt`+`libcmt`+`libvcruntime`) | 181,425 | 181,721 | 189,181 |
| PE import directory/import stubs | 13,495 | 13,495 | 16,733 |
| Attributed total | 7,634,270 | 7,661,774 | 8,120,252 |

Largest named symbol spans in 01_hello include
`alicorn_sdl_gpu::run_application_loop` (89,344 B),
`alicorn::update_paint` (53,552 B), `alicorn::reconcile` (53,536 B),
`alicorn_sdl_gpu::pump_events` (43,776 B), `alicorn::inspector_overlay_build`
(37,056 B), `alicorn::inspect` (35,184 B),
`cpu_renderer::Append_Surface_Mesh` (26,464 B), `runa::layout_paragraph`
(25,152 B), `shape::shape_run` (22,480 B) and `png::load_from_context`
(25,248 B). In the WebGPU executable the WebGPU-specific delta is visible in
maps and sizes: `webgpu_renderer` group 99,224 B, `sdl3_host` group 107,938 B,
`main` 63,888 B, while the executable delta against 09_retained_motion is
+473,088 B (5.99%); SDL3.dll is unchanged and wgpu_native.dll adds 9,117,696 B.

### Where the bytes go (baseline and easy wins, not applied)

- **Executable:** `.rdata` dominates (5.23 MB of 7.87 MB in 01_hello, 5.35 MB of
  8.37 MB in 16_native_webgpu_ui; 63–66% of the file), with `.text` 2.37–2.73
  MB and `.odinti` 0.18–0.19 MB. In the linked-byte attribution the always-
  embedded assets (icon atlas + fonts) are ~2.25 MB (28.6% of Hello), and the
  Odin core/runtime lookup-data residual is ~2.82 MB; both are larger than any
  individual package or AccessKit (~0.24 MB).
- **WebGPU package:** `wgpu_native.dll` dominates uncompressed (9.12 MB, 44.8% of
  20.37 MB) and compressed (3.25 MB, 47.4% of zip); executable is 8.37 MB
  installed / 2.42 MB compressed; SDL3 is 2.85 / 1.16 MB. Packaged static
  wgpu-native barely changes zip size (~51 KB saved) and trades the DLL for a
  much larger executable.
- **Baseline for future budgets (this machine/toolchain, unsigned release):**
  01_hello shared-SDL package 10.24 MiB installed / 3.24 MiB zip; 16_webgpu
  shared-SDL+shared-wgpu package 19.43 MiB installed / 6.54 MiB zip; `-o:size`
  release executable 6.94/7.33 MiB (vs 7.50/7.98 MiB speed). These are the
  first release baselines for #292 M1 and are not pass/fail targets.
- **Easy wins identified without optimizing:** choose `-o:size` for
  size-sensitive release packages (~8% executable); avoid shipping debug PDBs
  (already absent in release); consider whether the full 1.835 MB icon atlas
  must be embedded in apps that use few icons; and reduce/eliminate the
  ~2.82 MB compiler-emitted data/literal residual if per-package dead-code or
  smaller lookup tables are worth the trade. `-o:size`/stripping alone does not
  touch the 9.12 MB wgpu-native DLL; that remains the largest WebGPU on-disk
  component.

## Deliverable 2: D3D12 vs Vulkan startup distributions

### Measurement protocol

The measured executable is the release `-o:speed` build of
`examples/16_native_webgpu_ui` with the pinned shared `SDL3.dll` and
`wgpu_native.dll` staged beside it, matching the packaged WebGPU executable
(8,366,592 B). The harness is
`tools/measure_startup_distribution.ps1`; raw samples and summary are archived
under `docs/validation/raw/issue-292-footprint-startup-2026-12-08/`.

- Host startup attribution is printed only when `--timings` is passed. The
  origin is the first statement of `sdl3_webgpu_run`; values are monotonic
  nanoseconds from that origin. OS process load / Odin entry time is reported
  separately as `pre_origin_ms` (external process `StartTime` vs
  `startup_origin_unix_ns`, ~1 ms clock resolution).
- **First visible frame (`first_present_ns`):** first host loop turn whose
  primary hosted step returned presentation `Ok`, i.e. the WebGPU present call
  for the first application frame returned after acquire, encode, queue submit
  and surface present. This is a first-present marker, **not** display
  scan-out/photon visibility or GPU completion; DWM composition may add latency
  not observed here.
- **First interactive frame (`first_interactive_ns`):** first host turn in
  which that primary present has returned *and* the primary SDL event-pump loop
  has completed; the host has entered its input loop and drained OS messages
  once. `first_input_ready_ns` is that pump completion. It is not an
  input-to-display latency.
- **Adapter enumeration vs device creation:** `adapter_request_ns` is sampled
  immediately before `wgpu.InstanceRequestAdapter`; `adapter_ready_ns` is
  sampled in the wgpu adapter callback on success, before
  `SurfaceGetCapabilities`. `adapter_enumeration_ns` is their delta, covering
  wgpu instance adapter enumeration/probing (including any D3D12 device
  probing on every DXGI adapter) and callback delivery.
  `device_request_ns` is sampled immediately before
  `wgpu.AdapterRequestDevice`; `device_ready_ns` is sampled in the device
  callback on success; `device_creation_ns` is their delta.
- **Backends/cases:** `d3d12` is the post-limits default policy (no explicit
  `--backend`, `enabled_backends={DX12}`, RTX 2080 SUPER DiscreteGPU);
  `vulkan` is `--backend=vulkan` (RTX 2080 SUPER DiscreteGPU);
  `d3d12-igpu` and `vulkan-igpu` force the integrated AMD adapter with
  `--wgpu-power-pref=low`. `sdl-gpu` is the native SDL_GPU reference
  (`--backend=sdl-gpu`) using the existing `SDL application PASS` markers
  (`first_application_submit_ns` and `first_input_ready_ns`); it does not have
  WebGPU adapter-enumeration phases. All runs are fresh processes; both GPUs
  were enabled together for every run.
- **Warm-order:** one warmup per case, then 12 interleaved measured rounds
  (fresh process each) with the normal user profile; OS file cache and driver
  shader caches are warm.
- **Cold-cache proxy:** 10 interleaved rounds per WebGPU case. Each launch uses
  a unique unbuffered (`COPY_FILE_NO_BUFFERING`) copy of the executable and
  staged DLLs plus fresh `APPDATA`/`LOCALAPPDATA` directories, removing app-file
  and per-user cache reuse. OS system DLLs and GPU driver kernel caches remain
  warm; this is a controlled cold-cache proxy, **not** a reboot-cold claim.
- **Idle sample:** one separate `--interactive --timings` run per case; after
  the adapter appears the process settles 1.5 s, then private bytes, working
  set, `\GPU Process Memory` dedicated/shared counters and CPU time are sampled
  before and after a 5 s idle window in a visible, event-driven window; the
  window is closed with `WM_CLOSE` and exited 0. CPU resolution is Windows
  process-time accounting; 0.00 ms over 5 s means below the resolver's
  reporting step.
- **Sustained-render sample:** one `--removal-motion-probe --timings` run per
  WebGPU case, which re-arms a retained motion for 120 ticks, presents ~150
  changed frames, settles, and exits by itself. Values are host CPU wall time
  (not GPU execution or scan-out).
- **Module audit:** the same interactive process is polled with
  Toolhelp32 snapshots every ~2 ms during startup and settling; module names
  are recorded with first-seen elapsed ms. Polling overhead is in the harness
  supervisor, not the measured process.

### Warm-order startup (N=12, median / p95 / worst, ms)

Percentiles use linear interpolation over sorted samples; `worst` is the
maximum. Times are milliseconds from the host origin unless noted. The
`SDL_GPU ref` row uses the existing native host PASS markers: first
application GPU submit (not a present call) and first input pump completion;
its process wall includes the native host's fixed 3 s smoke hold.

| Metric | D3D12 (RTX) | Vulkan (RTX) | D3D12 iGPU-forced | Vulkan iGPU-forced | SDL_GPU ref (D3D12) |
| --- | ---: | ---: | ---: | ---: | ---: |
| First visible/present (p50 / p95 / max) | 286.1 / 317.1 / 328.4 | 278.5 / 563.7 / 572.0 | 359.1 / 475.2 / 595.4 | 274.1 / 288.5 / 289.5 | 324.7 / 383.3 / 406.3* |
| First interactive (p50 / p95 / max) | 291.5 / 322.3 / 333.7 | 292.7 / 577.7 / 586.4 | 386.1 / 508.3 / 636.8 | 1,103.9 / 1,579.9 / 1,622.5 | 321.2 / 380.4 / 403.4* |
| Adapter enumeration (p50 / p95 / max) | 183.1 / 218.8 / 231.5 | 3.3 / 4.0 / 4.1 | 177.3 / 216.7 / 240.2 | 3.5 / 4.3 / 4.6 | — |
| Device creation (p50 / p95 / max) | 50.7 / 57.7 / 60.0 | 34.9 / 39.5 / 42.7 | 36.7 / 38.1 / 38.4 | 28.1 / 30.3 / 30.5 | — |
| Application init after adapter (p50) | 22.0 | 134.0 | 115.3 | 133.1 | — |
| Window shown (p50) | 278.5 | 272.8 | 350.4 | 264.0 | 320.9* |
| Pre-origin OS/process load (p50 / p95) | 14.19 / 14.82 | 14.40 / 25.82 | 14.47 / 21.67 | 14.28 / 16.41 | — |
| Surface configure total (p50 / max) | 6.4 / 8.0 | 140.3 / 415.2 | 121.7 / 270.3 | 951.7 / 1,463.0 | — |
| Process wall to exit (p50) | 430.9 | 485.2 | 545.3 | 1,278.5 | 3,462.6 |

\*SDL_GPU reference rows: first visible is first GPU submission, first
interactive is first input pump; `SDL application PASS` also gives GPU device
create p50 277.9 ms (p95 338.8, max 357.4) and window shown p50 320.9 ms.

Init-phase p50 order (ms from origin): SDL init 5.2/5.3/5.4/5.3; window create
13.1/12.9/12.8/12.6; instance create 14.8/93.9/14.5/93.2; adapter ready
198.1/97.1/192.2/96.7; device ready 251.1/133.8/227.6/124.5; app init
273.6/267.8/345.7/259.0; window shown 278.5/272.8/350.4/264.0; first present
286.1/278.5/359.1/274.1; first interactive 291.5/292.7/386.1/1,103.9 (D3D12,
Vulkan, D3D12 iGPU, Vulkan iGPU). The Vulkan warm p95 tail is two runs at
~557–572 ms whose SDL init/instance load took ~309/392 ms instead of the
5/94 ms median; D3D12's variance is concentrated in adapter enumeration
(worst 231.5 ms warm, 306.9 ms cold). Vulkan iGPU-forced presents at ~274 ms
but its first interactive is ~1.10 s because subsequent surface configuration
work during the first event pump brings total surface-configure time to
~0.95 s median / ~1.46 s worst.

### Cold-cache proxy startup (N=10, median / p95 / worst, ms)

| Metric | D3D12 (RTX) | Vulkan (RTX) | D3D12 iGPU-forced | Vulkan iGPU-forced |
| --- | ---: | ---: | ---: | ---: |
| First visible/present (p50 / p95 / max) | 271.7 / 388.1 / 413.7 | 288.8 / 545.0 / 721.1 | 392.5 / 839.7 / 1,089.2 | 371.9 / 546.3 / 547.4 |
| First interactive (p50 / p95 / max) | 276.9 / 393.5 / 419.1 | 302.4 / 578.1 / 737.4 | 420.8 / 871.1 / 1,124.2 | 1,178.3 / 1,599.5 / 1,677.5 |
| Adapter enumeration (p50 / p95 / max) | 169.1 / 283.5 / 306.9 | 3.8 / 6.1 / 7.0 | 194.1 / 450.4 / 536.8 | 3.5 / 5.0 / 5.3 |
| Device creation (p50 / p95 / max) | 48.4 / 54.3 / 55.0 | 36.5 / 46.9 / 53.8 | 37.7 / 63.1 / 82.3 | 74.5 / 238.2 / 249.2 |
| Application init after adapter (p50 / p95) | 23.3 / 24.3 | 142.5 / 260.9 | 118.5 / 281.8 | 180.3 / 198.9 |
| Window shown (p50 / p95) | 263.1 / 379.0 | 282.1 / 504.1 | 382.2 / 816.3 | 361.2 / 535.1 |
| Pre-origin OS/process load (p50 / p95 / max) | 69.8 / 106.0 / 114.1 | 44.7 / 80.7 / 98.8 | 57.3 / 95.2 / 96.9 | 47.0 / 73.4 / 85.5 |
| Surface configure total (p50 / max) | 6.4 / 7.0 | 147.7 / 304.1 | 123.7 / 268.7 | 885.5 / 1,458.6 |
| Process wall to exit (p50 / p95 / max) | 508.5 / 795.3 / 923.9 | 576.7 / 1,066.8 / 1,272.3 | 661.6 / 1,461.7 / 1,749.7 | 1,483.2 / 1,908.4 / 2,045.6 |

The cold proxy's `pre_origin_ms` is larger (~45–70 ms p50 vs ~14 ms warm)
because the process loader reads the uncached executable/DLL copy. Adding
`pre_origin_ms` to host-origin markers gives an approximate process-start to
first-present p50 of ~341 ms (D3D12), ~334 ms (Vulkan), ~450 ms (D3D12 iGPU)
and ~419 ms (Vulkan iGPU); the worst case is D3D12 iGPU-forced ~1.19 s. This
proxy does not flush OS system DLLs or GPU kernel caches, so a true reboot-cold
run may be slower.

### Idle memory and CPU after startup

| Case | Private MiB | Working set MiB | GPU dedicated / shared MiB | Idle CPU over 5 s (ms) | CPU % of one core |
| --- | ---: | ---: | ---: | ---: | ---: |
| D3D12 (RTX) | 297.8 | 157.7 | 148.8 / 89.6 | 0.00 | 0.00 |
| Vulkan (RTX) | 347.2 | 147.1 | 221.1 / 38.9 | 0.00 | 0.00 |
| D3D12 iGPU-forced | 325.2 | 182.4 | 142.6 / 84.1 | 0.00 | 0.00 |
| Vulkan iGPU-forced | 349.1 | 162.6 | 207.6 / 72.4 | 0.00 | 0.00 |
| SDL_GPU ref (D3D12) | 137.8 | 97.8 | 37.7 / 34.2 | 0.00 | 0.00 |

Private bytes are the largest D3D12 reduction on the iGPU/dGPU pair; GPU
dedicated/shared are driver residency counters sampled at idle, not allocator
requests. These are single idle samples per case (post-startup settled, no
input), not long-term leak tests. SDL_GPU reference was a separate interactive
run of the same fixture.

### One sustained-render sample

Each run re-armed retained motion through 120 ticks and exited after settling.
CPU wall times in microseconds; `step-to-present` includes acquire, encode,
queue submit and surface present call.

| Metric | D3D12 (RTX) | Vulkan (RTX) | D3D12 iGPU-forced | Vulkan iGPU-forced |
| --- | ---: | ---: | ---: | ---: |
| First present (ms) | 288.3 | 282.7 | 341.8 | 262.0 |
| Frames presented | 155 | 149 | 152 | 156 |
| Process wall (ms) | 5,021 | 4,875 | 4,453 | 4,740 |
| Runtime step p50 / p95 (µs) | 14.4 / 24.7 | 22.3 / 50.0 | 16.3 / 30.2 | 17.1 / 30.8 |
| Renderer encode p50 / p95 (µs) | 149.8 / 226.0 | 118.4 / 198.3 | 145.1 / 209.2 | 120.3 / 173.1 |
| Queue submit call p50 (µs) | 70.2 | 72.6 | 52.0 | 59.7 |
| Surface present call p50 (µs) | 102.2 | 36.1 | 73.9 | 102.7 |
| Step-to-present p50 / p95 (µs) | 360.3 / 552.5 | 302.1 / 618.6 | 308.0 / 459.3 | 1,311.7 / 1,571.5 |

D3D12 and discrete Vulkan sustained CPU costs are close in this motion sample;
the forced Vulkan iGPU shows a much larger step-to-present tail (~1.3 ms p50,
~1.57 ms p95) consistent with its slow surface configure/present path.

### iGPU enumeration stall and module verdict

Module polling during startup on this dual-GPU machine (first-seen elapsed ms
from process launch):

| Selected backend | Notable modules first seen |
| --- | --- |
| D3D12 default (RTX) | dxgi 19.3, d3d12/nvldumdx 34.9, nvwgf2umx 112.7, **amdxc64 143.3**, amdihk64 158.9, amdenc64 174.5 |
| Vulkan default (RTX) | dxgi 19.5, vulkan-1/amdvlk64 35.3, amdihk64 99.2, nvapi64/nvrtum64 115.2, d3d12/nvldumdx 161.7, nvwgf2umx 225.8 |
| D3D12 iGPU-forced | dxgi 18.4, d3d12/nvldumdx 33.6, **amdxc64 142.7**, amdihk64 158.9, amdenc64 174.3, nvwgf2umx 127.2 |
| Vulkan iGPU-forced | dxgi/vulkan-1/amdvlk64 32.6, amdihk64 96.6, **amdxc64/amdenc64 190.6**, nvldumdx 190.6, nvwgf2umx 238.5 |

- **Does D3D12 startup still touch amdxc64/the iGPU under backend restriction?**
  **Yes.** The default D3D12 policy (`enabled_backends={DX12}`, selected
  adapter RTX 2080 SUPER) loads `amdxc64.dll` at ~143 ms and `amdenc64.dll` /
  `amdihk64.dll` shortly after, even though the AMD iGPU is not selected. This
  confirms the P1 source finding on the real dual-GPU host: restricting
  `InstanceExtras.backends` prevents initializing Vulkan/GL, but wgpu's D3D12
  adapter request still probes the unused AMD adapter (and the adapter
  enumeration phase is ~183 ms median / 232 ms max warm, ~169 / 307 ms cold on
  D3D12 versus ~3.3–3.8 ms on Vulkan). Vulkan default also loads AMD's Vulkan
  ICD modules (`amdvlk64.dll`, `amdihk64.dll`) through the Vulkan loader, but
  does not initialize the D3D12 `amdxc64.dll` device path in the selected
  discrete configuration (Vulkan iGPU-forced does load `amdxc64.dll` as well).
- **Stall behavior on master:** no 4–12 s startup stall occurred in the 12
  warm + 10 cold-proxy runs per WebGPU case on this machine without induced
  disk saturation. Worst D3D12 first-present was 328.4 ms warm / 413.7 ms cold
  on the discrete GPU and 595.4 ms warm / 1,089.2 ms cold when forcing the iGPU
  (cold round 1 was the outlier; other cold iGPU rounds were 342–535 ms).
  D3D12 adapter enumeration remains the largest D3D12 phase and still probes
  the unused iGPU, so the founder's disk-saturation stall path is structurally
  unchanged; it was not reproduced here, and disk saturation was not induced in
  this pass. Avoiding it requires a wgpu-native/core adapter filter or lazy
  capability probing, not a stock C-API setting.

### Verification

| Check | Result |
| --- | --- |
| `tools/test.ps1 -Odin C:\odin\odin.exe` (full native/foundation suite) | PASS, exit 0; host/sdl3 19, renderer/webgpu 14 (with `-WebGPU`), host/presentation 8; native menu rebind contract N/A on this platform |
| `tools/measure_binary_size.ps1` matrix + packages | completed; PE audits, link maps and zips recorded above |
| `tools/measure_startup_distribution.ps1` warm/cold/idle/sustained/module | completed; 4 WebGPU cases + SDL_GPU reference, 12 warm + 10 cold runs per WebGPU case |
| Python measurement helpers | `py_compile` clean; PowerShell harnesses parse cleanly |

This is a measurement-and-docs change plus the opt-in `--timings` startup line;
no native renderer, runtime, packaging, or test behavior changed, and
`CHANGELOG.md` was not edited.

### Budget assessment (provisional founder targets, not pass/fail)

- **Minimal WebGPU app private memory <150 MiB (excellent <100):** not met by
  this multi-feature example16 release idle sample (298–349 MiB private;
  145–182 MiB working set; GPU dedicated 143–221 MiB). The smallest SDL_GPU
  Hello-class fixture is 137.8 MiB private / 97.8 MiB working set / 37.7 MiB GPU
  dedicated, showing the target is plausible for a minimal app, but a minimal
  public WebGPU fixture still needs its own measurement. D3D12 is the lower
  memory backend here (297.8 vs 347.2 MiB private; 148.8 vs 221.1 MiB GPU
  dedicated), consistent with the P1 backend/descriptor-limit wins.
- **Warm startup <500 ms (excellent <200):** median first-visible is 286 ms
  (D3D12) and 279 ms (Vulkan) on the discrete GPU — inside <500, above <200.
  D3D12 p95/worst stays 317/328 ms; discrete Vulkan has a two-run tail at
  564/572 ms (p95 over 500). Forced iGPU D3D12 is 359 ms median, 595 ms worst;
  forced Vulkan first-interactive median is ~1.10 s (and ~1.58 s p95) because
  of surface configuration, though its first-visible median is 274 ms. The
  existing SDL_GPU reference first submit is ~325 ms median.
- **Cold startup <1.5 s (excellent <750 ms):** cold-cache proxy host-origin
  first-present p95/worst is 388/414 ms (D3D12), 545/721 ms (Vulkan),
  840/1,089 ms (D3D12 iGPU) and 546/547 ms (Vulkan iGPU); including
  pre-origin, worst is ~1.19 s. All are under 1.5 s, while D3D12 iGPU-forced
  and Vulkan p95 are above <750 ms. First-interactive worst is 737 ms (discrete
  Vulkan), 1.12 s (D3D12 iGPU) and 1.68 s (Vulkan iGPU, >1.5 s). Because this
  is a cold-cache proxy rather than reboot-cold, treat these as lower bounds.
- **Binary size:** first M1 baselines are recorded above; no founder size
  budget existed. The WebGPU package is ~6.5 MiB zipped, dominated by the
  pinned wgpu-native DLL; SDL_GPU Hello is ~3.2 MiB zipped with a 7.5 MiB
  executable (the executable is mostly Odin/embedded assets, not SDL).
