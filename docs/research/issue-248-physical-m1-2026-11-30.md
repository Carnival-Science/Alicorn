# Alicorn #248 — physical M1 Metal capture (2026-11-30)

Commit: `3da05915bbdaed2feb1d50720a6dcc01d0405552`  
Machine: MacBookAir10,1; Apple M1, 8-core integrated GPU; 8 GB memory  
OS: macOS 27.2.1 (26B131)  
Backend: SDL_GPU Metal; SDL version integer `3004020`  
Compiler: Odin dev-2026-11:9a6991685  
Build/validation: `sh tools/validate_effects.sh --odin "$PWD/out/odin/odin" --driver=metal`; `tools/test.sh --odin "$PWD/out/odin/odin"` (both exited 0; local compiler wrapper selected macOS minimum 13.0 and an in-repository WGPU rpath; the xcrun wrapper placed Clang module cache under `out/`).

The effects validator executed its shadow shader on Metal. Four fixtures passed at render-target scales 1×, 1.25×, 1.5× and 2×. Shader-versus-CPU-reference readback had zero differing pixels at the configured threshold. The separate analytic point oracle had maximum channel error 1. The test also covered translucent owners, inner-only/outer-only cases, zero-strength negative controls, clipping, painter order, cache behavior, and resource retirement.

## Five fresh-process 2× observations

Values below are milliseconds in process order. The timing field is `*_encode_submit_wait_readback_ns`: CPU preparation/geometry and upload, command encode/submit, wait for completion, and pixel readback. It is an end-to-end validation timing, **not** GPU-only execution time. The reference is the CPU-per-pixel shadow mesh; relief is the existing analytic-relief fixture. Process-to-process dispersion is large in some cases, so report median and range only; five observations do not support p95/p99 claims.

| Fixture | Shader | CPU reference | Analytic relief |
| --- | --- | --- | --- |
| Floating menu | 1.027, 1.416, 1.099, 1.150, 1.025 | 23.328, 25.770, 33.850, 53.313, 24.948 | 5.442, 3.132, 8.726, 6.004, 4.998 |
| Recessed meter | 5.274, 0.860, 1.179, 2.429, 1.082 | 7.925, 7.697, 8.178, 9.291, 8.163 | 0.887, 1.237, 1.160, 1.358, 1.229 |
| Hardware control | 0.976, 0.949, 1.008, 1.047, 0.979 | 13.347, 13.809, 13.716, 14.251, 13.631 | 1.177, 1.180, 1.102, 2.226, 0.926 |

| Fixture | Shader median (range) | CPU reference median (range) | Relief median (range) |
| --- | ---: | ---: | ---: |
| Floating menu | 1.099 (1.025–1.416) | 25.770 (23.328–53.313) | 5.442 (3.132–8.726) |
| Recessed meter | 1.179 (0.860–5.274) | 8.163 (7.697–9.291) | 1.229 (0.887–1.358) |
| Hardware control | 0.979 (0.949–1.047) | 13.716 (13.347–14.251) | 1.177 (0.926–2.226) |

At 2×, the shadow-specific shader geometry was 6 vertices for the menu and meter and 12 for the two-layer hardware control. The corresponding CPU-reference shadow meshes used 315,336; 158,184; and 203,040 vertices. Shader shadow vertex payloads were 216, 216, and 432 bytes; CPU-reference shadow payloads were 11,352,096; 5,694,624; and 7,309,440 bytes. Shadow records used 80, 80, and 160 uploaded bytes. The added shadow path used zero extra render passes. These are shadow-path geometry/record figures, excluding unrelated base-surface/text geometry and GPU execution cost.

## Limits

The capture proves actual physical integrated-GPU shader execution and bounded render-target-scale correctness. It does not isolate GPU time, represent multiple physical GPUs, validate OS-driven or mixed-monitor DPI transitions, or demonstrate live operating-system accessibility-preference changes. Texture/render-target scaling is not a substitute for physical DPI testing.
