# Performance evidence

These are author-run, workload-specific measurements. They are intended to
be reproducible and falsifiable, not to claim that Alicorn is faster than
another GUI framework. Read the machine, compiler, build mode, workload, and
limitations before using a number.

The [benchmark index](benchmarks/README.md) lists every report. This page says what
the current ones show.

## Current results

| Question | Result | Report |
| --- | --- | --- |
| What does an unchanged rebuild cost? | 9.6 ms for 18,000 nodes and 0.48 ms for a 1,000-row scene, described from the root, on an M1 | [Ordinary-path campaign](benchmarks/ordinary-path-campaign-dec-2026-macos-arm64.md) |
| How much memory does the tree keep? | 123 MB for 18,000 nodes | Same report |
| What does an idle window do? | One frame, then no timer or application wakes for up to 34 s, on Windows D3D12. Since 2026-12-09 a focused text field also wakes to blink its caret. | [Native presentation](benchmarks/native-presentation-windows-2026-12-07.md) |
| What does a frame cost to draw? | A Scratchpad-shaped frame takes 2 Metal passes and about 0.4 ms to encode | [#168–#171](research/issue-168-native-presentation.md) |
| Do regions help? | While typing in Scratchpad, about 6% less application build time. No reliable gain for commands. | [Region pilot](benchmarks/scratchpad-region-pilot-windows-2026-11-21.md) |
| Does WebGPU do the same retained work? | Yes, and it keeps solid geometry that SDL_GPU uploads every frame | [Workload matrix](validation/webgpu-vs-sdlgpu-workload-matrix-windows-2026-11-19.md) |

Deep trees still do superlinear signature work during layout. The
[#265 record](research/issue-265-phase2-algorithmic-scaling.md) has the limits and
the guards that hold them in place.

## Reproduce

From a fresh checkout with the documented Odin toolchain:

```sh
./tools/bench.sh
./tools/bench_text_layout.sh
./tools/bench_material.sh
```

The equivalent PowerShell entry points are `tools/bench.ps1` and
`tools/bench_text_layout.ps1`; the material benchmark uses
`tools/bench_material.ps1`. The scripts accept an explicit Odin path.
Native-host measurements require a supported desktop session; commands,
environment, raw captures, and workload limitations are in the platform
reports above.

## Coverage boundary

The evidence contains Windows/macOS focused text-layout results, retained-work
results on both platforms, native-host idle/startup samples, and bounded Windows
dogfood runs for Monitor, History, and Scope. Monitor observes
the live machine; History uses a 27-commit local repository; Scope uses the
published deterministic 100,000-event fixture. Only native hello is used for
the controlled idle CPU/submission claim. The dogfood smoke captures are short
startup/load samples, not steady-state idle or long-term memory tests. These
are author-run, workload-specific baselines. Never compare results from
different machines as if they were the same experiment.
