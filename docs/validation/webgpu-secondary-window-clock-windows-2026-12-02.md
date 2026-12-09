# WebGPU secondary-window first-step clock regression — Windows

Validated candidate commit `20c09ae` on `codex/webgpu-migration-continue`,
based on `ab31f89325a01c7c1823405282760a5ffa92871a`.

## Environment

- Windows 10 x64, build 19045.
- Odin `dev-2026-11-nightly:08539cd` at `C:\odin\odin.exe`.
- NVIDIA GeForce RTX 2080 SUPER.
- Native WebGPU backends: D3D12 and Vulkan.

## Finding and fix

The first refreshed multiwindow matrix run failed when the secondary hosted
runtime returned `Time_Rewound`. The host sampled `now_ns` at the beginning of
its main-loop turn, then created the SDL window and WebGPU surface. Initializing
the child `Hosted_Runtime` sampled SDL's current monotonic clock after that
setup. The parent then stepped the new child with the earlier timestamp.

`sdl3_webgpu_run` now detects successful child creation and resamples
`SDL_GetTicksNS` before stepping either runtime. It advances the current turn's
timestamp and host `last_now_ns` only when the new sample is later. This keeps
both windows in the same monotonic time domain and does not change runtime or
application APIs. The failure capture now includes the child's exact step
status.

## Validation

| Check | Result | Evidence and limit |
| --- | --- | --- |
| `tools/test.ps1 -Odin C:\odin\odin.exe` | PASS | Full configured Windows suite; 626 runtime tests passed, along with the frontend, ABI, build and package checks. Existing compiler stack-size and test allocator warnings were reported. |
| Matched workload matrix | Completed | 120 process runs: eight scenarios, three renderer paths, five runs each. The scenarios cover identical, transform, color, layout, 1,000-row scroll, 10,000-row scroll, multiwindow, and settled idle. |
| Matrix assertions | 129 PASS, 2 FAIL | Both failures are the documented SDL_GPU reference behavior: solid geometry is re-uploaded for identical frames and transform-only motion. All WebGPU D3D12/Vulkan expectations passed. |
| Multiwindow, WebGPU D3D12 | PASS, 5/5 | Primary and auxiliary each described once; one scheduled primary wake, zero auxiliary wakes; 36–37 primary presentations per run. |
| Multiwindow, WebGPU Vulkan | PASS, 5/5 | Primary and auxiliary each described once; one scheduled primary wake, zero auxiliary wakes; 37 primary presentations per run. |
| Settled idle, WebGPU D3D12/Vulkan | PASS, 5/5 each | One initial presentation, no application wake, and no repeated presentation during the observation window. |

The focused reproducer is `tools/validate_webgpu_multiwindow.ps1`. It builds
the retained workload fixture, requests a specific native backend, and fails
unless the auxiliary runtime describes once, the primary handles its scheduled
close wake, and the WebGPU host presents multiple frames. Its local D3D12 run
passed with 37 frames; Vulkan passed with 36. The Windows foundation workflow
now runs the D3D12 check and uploads its output. That hosted workflow has not
run for this unpushed branch yet. The local focused D3D12 and Vulkan runs each
presented 36 frames. Captures from both runs are:

- [`webgpu-multiwindow-d3d12-windows-2026-12-02.txt`](raw/webgpu-multiwindow-d3d12-windows-2026-12-02.txt)
- [`webgpu-multiwindow-vulkan-windows-2026-12-02.txt`](raw/webgpu-multiwindow-vulkan-windows-2026-12-02.txt)

The exact per-run metrics, assertion details, and generated summary are checked
in at:

- [`webgpu-vs-sdlgpu-matrix-windows-2026-12-02.csv`](raw/webgpu-vs-sdlgpu-matrix-windows-2026-12-02.csv)
- [`webgpu-vs-sdlgpu-matrix-expectations-windows-2026-12-02.csv`](raw/webgpu-vs-sdlgpu-matrix-expectations-windows-2026-12-02.csv)
- [`webgpu-vs-sdlgpu-matrix-summary-windows-2026-12-02.md`](raw/webgpu-vs-sdlgpu-matrix-summary-windows-2026-12-02.md)

Matrix timing values are CPU wall-clock stages, not GPU execution, scanout, or
input-to-visible latency. This Windows result does not establish physical
macOS/Linux behavior, real OS/driver-initiated device-loss recovery, or
production Scratchpad/Punks performance parity. Those remain Phase 4 acceptance
gates.
