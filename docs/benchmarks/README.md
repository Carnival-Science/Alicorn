# Benchmark reports

Each report names its machine, compiler, workload and limits. Compare numbers only
within one report. [Performance evidence](../performance.md) summarizes what they
show. Raw captures are in [`raw/`](raw/).

**Before 2026-12-07 the shared Scratchpad-shaped scene drew one editor row and one
tree row.** Do not compare its older numbers with newer ones; the
[repair record](scratchpad-scene-repair-dec-2026-macos-arm64.md) explains.

## Current: December 2026

| Report | What it measures |
| --- | --- |
| [Ordinary-path campaign](ordinary-path-campaign-dec-2026-macos-arm64.md) | Cumulative CPU and memory for #260, #265, #283 and #284, on an M1 |
| [#260 profiling](issue260-profiling-dec-2026-macos-arm64.md) | Description and reconciliation cost, record sizes, memory categories |
| [Native presentation, Windows](native-presentation-windows-2026-12-07.md) | SDL_GPU on D3D12 for #168: encode cost, idle, pixel parity |
| [Native presentation, Metal](../research/issue-168-native-presentation.md) | Render passes, batching and GPU time for #168 to #171 |
| [Odin `dev-2026-12` rebaseline](odin-dev-2026-12-rebaseline-macos-arm64.md) | The compiler change alone |
| [Observed regions](../research/issue-191-192-observed-regions.md) | Receipts and keyed selection against explicit regions |
| [Scene repair](scratchpad-scene-repair-dec-2026-macos-arm64.md) | The corrected Scratchpad-shaped scene, old and new |

## Update cost and regions: November 2026

| Report | What it measures |
| --- | --- |
| [Performance ledger](v030-performance-ledger.md) | One row per result for the November locality work |
| [#190 sparse updates](issue190-sparse-updates-windows-2026-11-21.md) | Root invalidation, regions and hand-kept revisions |
| [#229 baseline](../validation/issue-229-phase1-baseline-2026-11-21.md) and [description reuse](../validation/issue-229-phase2-description-reuse-2026-11-21.md) | Scratchpad-shaped interactions on three backends |
| Scratchpad: [region pilot](scratchpad-region-pilot-windows-2026-11-21.md), [region adoption](scratchpad-region-adoption-windows-2026-11-21.md), [description reuse](scratchpad-ab-phase2-windows-2026-11-21.md), [indexed work](scratchpad-ab-windows-2026-11-21.md) | Matched runs of the real application |
| [#104 material stream](../validation/issue-104-phase-a-2026-11-22.md) | Flat, rounded and relief surfaces |

## Startup and footprint

| Report | What it measures |
| --- | --- |
| [#172 startup attribution](native-startup-attribution-windows-2026-11-21.md) | Time and memory for Hello, Scratchpad and Punks |
| [#172 deferred fallback fonts](native-startup-deferred-fallback-windows-2026-11-22.md) | NO-GO as a default: saves about 118 ms, then stalls on first use |
| [#233 per-need fallback fonts](font-fallback-per-need-2026-12-14.md) | Adopted: one face at the text that needs it; CJK and Arabic on macOS and Linux |
| [Font registry budget](font-registry-budget-2026-12-14.md) | Investigation: eager load drops Korean and emoji on Windows; map system fonts |
| [Mapped system fonts](font-mapped-storage-2026-12-14.md) | Adopted: system fonts mapped; 2–3 MiB private for four scripts |
| [Per-need fonts acceptance](font-acceptance-2026-12-14.md) | #233: warm first use p95 under 13 ms; cold Linux 118 ms |
| [Native hello, macOS](native-hello-macos.md) | Idle, memory and binary size |
| [Native and dogfood apps, Windows](native-dogfood-windows.md) | Idle, startup and short application runs |

## WebGPU

| Report | What it measures |
| --- | --- |
| [Workload matrix](../validation/webgpu-vs-sdlgpu-workload-matrix-windows-2026-11-19.md) | The same scene through both renderers, with 131 checks |
| [Application performance](../validation/webgpu-vs-sdlgpu-perf-windows-2026-11-19.md) | One application scene through both renderers |
| [Live-resize latency](../validation/issue-211-live-resize-performance-windows-2026-11-20.md) | Frame and message latency while dragging |
| [Presenter timings](../validation/webgpu-timings-windows-2026-11-17.md) | Host CPU stages only |

## Earlier baselines

- [v0.2.1 scorecard](performance-scorecard-v0.2.1-windows-2026-11-04.md),
  [Scratchpad A/B](scratchpad-ab-windows-2026-11-04.md) and
  [#157 construction](issue-157-construction-cpu-macos-2026-11-04.md) (2026-11-04)
- Windows audits from [2026-10-27](performance-audit-windows-2026-10-27.md) and
  [2026-10-28](performance-audit-windows-2026-10-28.md), the
  [final refresh](performance-final-windows-2026-10-28.md) and the
  [locality rerun](performance-locality-windows-2026-10-28.md)
- Retained work on [Windows](retained-work-windows.md) and
  [macOS](retained-work-macos.md), and the
  [locality regression](retained-locality.md)
- [Text layout](text-layout.md) and [native materials](native-material-windows.md)
