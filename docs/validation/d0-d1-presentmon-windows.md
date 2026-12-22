# D0 and D1: Windows scroll capture

The native WebGPU scroll fixture produced 44 unambiguous PresentMon matches
from 46 recorded wheel batches. Estimated input-to-display latency was
20.71 ms median, 30.82 ms p95 and 38.26 ms p99 (nearest-rank percentiles).
The range was 3.52–38.26 ms. Two batches had no matching present and were
excluded. [Per-match results](scroll-presentmon-windows.csv) are included.

## What was measured

Windows 10 build 19045, NVIDIA GeForce RTX 2080 SUPER, driver 32.0.15.9597,
D3D12, Odin dev-2026-12-nightly:709b1cf, PresentMon 2.6.1. The fixture
used a 600 × 430 window with 80 scroll rows. The capture included injected
wheel events. All matched presents had sync interval 1. There were 23 composed
flips and 21 hardware-composed independent flips. The largest recorded
present-wrapper interval among matches was 0.435 ms.

The host records SDL event age against the Windows performance counter and
brackets the WebGPU present call. The matcher reconstructs the PresentMon
present time from CPU start plus CPU busy time, then requires exactly one
present in that interval for the same process. It adds `MsUntilDisplayed`
to that time and subtracts the input timestamp. See the
[PresentMon column definitions](https://github.com/GameTechDev/PresentMon/blob/main/README-ConsoleApplication.md).

This is a software estimate. SDL and the performance counter are sampled
separately, and PresentMon rounds its CSV timestamps. The wrapper interval
also limits the precision of the match. The capture does not measure physical
input, scanout or photons. An input batch and a changed revision establish a
candidate association, and cannot prove that every pixel change was caused by
that input. Several injected events can share a timestamp. The capture was
not an isolated hardware-input or overload benchmark. Its percentiles describe
this run only.

## Reproduce

Build `tests/fixtures/scroll_latency` with the Alicorn collection and stage
SDL3 and wgpu-native beside the executable. Launch with `--timings
--backend=d3d12` and redirect standard output to a log. Start PresentMon
with `--process_id PID --qpc_time_ms --write_display_metadata` and an output
CSV. Scroll the panel, close the fixture, and stop the capture. Then run

```sh
python tools/correlate_scroll_present.py app.log present.csv --pid PID --trace trace.json
```

The matcher expects the default PresentMon CSV format. Missing clocks,
coalesced inputs, ambiguous matches and undisplayed frames are excluded.
The trace contains only the matched QPC time domain and labels display timing
as estimated. Open it in Perfetto. Preserve the original logs locally for
further investigation.

## D1 capture tools

Export a recorder bundle with `tools/timeline_to_perfetto.py timeline.json
trace.json`. Compare two captures with
`tools/compare_diagnostic_timelines.py before.json after.json`. The comparison
reports sample counts, work totals and timing percentiles. Different sample
counts make work totals unsuitable for direct per-frame comparison. Zero
timings can mean that a stage was not measured.

The Windows fixture's diagnostic sequence produced a real timeline with two
samples. Conversion produced two trace events, and comparing the capture to
itself produced zero nonzero work deltas. Automated tests also exercise
different captures and unknown schemas.

Remaining D1 work includes opt-in automatic slow-frame capture, clock
calibration across recorder and platform tracks, and collection-overhead
measurement. The recorder and QPC traces currently remain separate.

## Checks

The presentation tests passed 8/8 and the SDL3 host tests passed 13/13.
The Python converter, matcher and comparison tests passed. The standard
Windows runner stopped at the known AccessKit UIA “Accessible Button missing”
failure. The full suite passed using the previously validated window-class
selection workaround. SDL3 diagnostic-paint tests still reported three
allocator leak warnings.
