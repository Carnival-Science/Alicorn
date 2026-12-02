# Scratchpad-shaped WebGPU workload comparison (Windows, 2026-12-02)

## Result

The optimized workload-matrix executable completed five runs for each of seven
Scratchpad-shaped interactions on each of SDL_GPU, WebGPU/D3D12, and
WebGPU/Vulkan: typing, scrolling, selection, resize, tab switching, document
churn, and settled idle. All 105 scenario/backend runs produced their expected
summary records.

Median per-run p95 **CPU description time** was:

| Scenario | SDL_GPU (ms) | WebGPU D3D12 (ms) | WebGPU Vulkan (ms) |
|---|---:|---:|---:|
| Typing | 0.371 | 0.362 | 0.362 |
| Scroll | 0.318 | 0.325 | 0.301 |
| Selection | 0.305 | 0.309 | 0.316 |
| Resize | 0.521 | 0.468 | 0.462 |
| Tabs | 0.301 | 0.306 | 0.299 |
| Churn | 0.869 | 0.825 | 0.866 |
| Idle | 0.121 | 0.120 | 0.129 |

The measurements show similar CPU description costs across the three renderer
selections; differences are small and should not be treated as a statistically
established speedup. The scroll and tab runs made zero measure requests, text
shape requests, layout visits, paint visits, and composition visits in the
retained-work counters for SDL_GPU and both WebGPU backends. Typing requested
22 text shapes per run on all three paths. Resize and churn exercised the
expected remeasurement and rebuilding work.

## Reproduction

From the repository root on Windows:

```powershell
.\tools\bench_scratchpad_workload.ps1 `
  -Odin C:\odin\odin.exe `
  -Runs 5 `
  -Frames 24 `
  -OutputDir out\scratchpad-perf-2026-12-02
```

The runner built an optimized executable with the description-reuse and
invalidation-frontier paths enabled. Each run used a fresh process. The sample
contains 23 measured frames after warmup for the interactive scenarios; the
idle scenario used its one-frame settled check.

## Environment and limits

- Candidate: `67e5fa755231b05d397fa53af718274b9a50b607`.
- OS: Windows 10, build `19045.6466`.
- Odin: `dev-2026-11-nightly:08539cd`.
- GPU: NVIDIA GeForce RTX 2080 SUPER; D3D12 reported driver `32.0.15.9597`,
  Vulkan reported `595.97`.
- The fixture is a Scratchpad-shaped workload in `benchmarks/workload_matrix`,
  not the Scratchpad application process.
- These are CPU-side retained runtime and application-description timings.
  The run does not measure GPU execution, presentation/scanout, interaction-to-
  visible latency, or process working set.
- This is one Windows host and five runs per case. It does not establish
  macOS/Linux parity or replace physical Scratchpad validation.

The summary and aggregated run data are archived under
[`raw/webgpu-scratchpad-workload-2026-12-02`](raw/webgpu-scratchpad-workload-2026-12-02/).
