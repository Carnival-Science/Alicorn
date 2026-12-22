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

### Automatic capture

Pass `--slow-frame-ms=16 --slow-frame-dir=PATH` to a native Alicorn app.
The first primary-window presented host step at or above the threshold triggers
one capture. The host keeps up to eight further recorder samples, or waits up
to 250 ms, whichever comes first. Shutdown exports a pending capture early.
The measured host step excludes idle event waiting and is not GPU or display
latency. The threshold accepts 1–60,000 ms. With no threshold, capture is off.

The worker writes `timeline.json` and `manifest.json` from a bounded snapshot.
It omits pointer events, screenshots, and editable text. The UI thread copies
the recorder once; file writing and JSON formatting happen on the worker.
The host joins the worker at shutdown. Export failures are logged and are not
retried. Manual diagnostic captures remain separate and can include sensitive
screenshots and inspection data. Without a directory override, the host uses
its normal diagnostics location.

Windows captures include a paired SDL monotonic timestamp and performance
counter with a sampling uncertainty. Other platforms currently report the
platform clock as unavailable. To put recorder and PresentMon tracks on one
timeline, generate correlated scroll JSON using the matcher, then run

```sh
python tools/timeline_to_perfetto.py timeline.json trace.json --scroll-matches correlated.json
```

Use captures from the same Windows machine and boot. Clock alignment excludes
drift and PresentMon rounding. Aligning separate runs does not establish input
causality. Recorder sequence numbers identify samples within a recorder;
runtime cause IDs are a separate namespace.

### Collection cost

The optimized `benchmarks/recorder_overhead` fixture ran three times on
Windows with the pinned Odin compiler. Across runs, median record cost was
8.25–8.93 ns per synthetic sample, and record plus an untriggered slow check
was 8.56–8.89 ns. Median snapshot copy cost was 2.44–2.83 µs for a
159,792-byte recorder. Formatting a full timeline took 1.49–1.58 ms median.
These are microbenchmarks, not end-to-end frame costs. Run-to-run variation
and loop overhead are included.

Native D3D12 smoke runs produced valid bounded captures on SDL_GPU and WebGPU.
A 60,000 ms threshold produced no capture in the WebGPU control run.
The sample timelines contained zero pointer events. Linux and macOS native
automatic export have not been physically validated in this Windows run.

## Checks

The presentation tests passed 8/8 and the SDL3 host tests passed 13/13.
The Python converter, matcher and comparison tests passed. The standard
Windows runner stopped at the known AccessKit UIA “Accessible Button missing”
failure. The full suite passed using the previously validated window-class
selection workaround. SDL3 diagnostic-paint tests still reported three
allocator leak warnings.
