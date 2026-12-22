# Scratchpad font picker acceptance (#158)

Keep definite-parent percentage width opt-in. The actual picker has one dependent.
The paired trace shows no material additional frame cost. There is no evidence
here for sibling batching or expanding the sizing API.

## Native release capture

Apple M1, macOS arm64, SDL 3.4.20, Metal, 2×, Odin dev-2026-12 709b1cf51.
Scratchpad 0ab87edbf5635bdefe858b9eb83ff413c2b801b3 with its validation
lock pinned to Alicorn 65d5a54ecff2845487820b47c614ca78c5b00456 and Caliber
197cd964cc7265bc60df599a6b8562eac7c75f3a. The two patches here are temporary
instrumentation. Both paths use the same optimized executable, Settings,
system font catalog, virtual list and native host. Only the width expression
changes between percent(1) and clamp(viewport.w - 48, 1, 900).

| 208 measured frames per mode | Percentage | Manual |
| --- | ---: | ---: |
| Active frame p95 (ms) | 16.340 | 17.638 |
| Inclusive description p95 (ms) | 1.222 | 1.236 |
| Layout p95 (ms) | 0.742 | 0.758 |
| Runtime persistent allocation calls | 88,764 | 88,738 |
| Highest sampled live requested bytes | 5,907,258 | 5,906,042 |
| Measure hits / misses | 8,138 / 10,478 | 8,138 / 10,478 |

Four fresh processes in percentage/manual/manual/percentage order. Exclude
the first 16 of 120 presented steps per process from timing. Pool the remaining
13 cycles per process and take nearest-rank p95. Active wall time starts before
event pumping and runs through submission, excluding host sleep, the harness
resize request and trace output. It includes driver waits but does not measure
scanout or GPU completion. Description includes reconcile and layout. Allocation
counts exclude non-runtime storage. Treat timing differences as observations
from two runs per mode, insufficient to claim a speedup.

All 480 steps matched the capped inner width with stable panel identity and
filter focus. Selection moved from index 0 to 1 at step 3 and stayed there.
The probe requests Cool Light at step 7 and raises root text scale to 1.5 at
steps 10–13. This checks retention through the theme request, without a pixel
assertion. Physical cross-monitor DPI changes, Windows and Linux native traces
remain untested. The display stayed at 2× throughout.

The trace forces active redraw. Idle is measured separately in fixture.txt
using benchmarks/diagnostics/issue158_percent_width_benchmark.odin with
-o:speed. Both modes had zero allocations, layout updates and descriptions in
2,000 settled polls. The clean tools/test.sh suite passed, including
[reused-region and zero-dependency tests](../../../ui/ui_percent_validation_test.odin)
for parent changes, wrapped constraints, fresh geometry, identity and no idle
sidecar. See the [earlier Windows record](../issue-158-percentage-width-windows-2026-11-21.md).

## Replay

Use disposable checkouts at the revisions above with native dependencies
installed. Set REPORT to this directory's absolute path. Apply host.patch
in Alicorn and scratchpad.patch in Scratchpad with git apply --unidiff-zero.
In Scratchpad link .deps/alicorn to that Alicorn checkout and provide the locked
.deps/caliber. Run on a visible macOS desktop at 2× with an empty workspace.

```sh
go run ./cmd/alicorn-dev build --release --alicorn-root .deps/alicorn
python3 "$REPORT/capture.py"
cp "$REPORT/summarize.py" .
python3 summarize.py
```

To check the committed data alone run python3 summarize.py here. Each P158 row
contains step, logical width, panel width, panel ID, query focus, selection,
dependency count, active frame ns, inclusive description ns, layout ns,
allocation calls, measure hits, measure misses, pixel width, root text scale
and live requested bytes. The selection check assumes the first two catalog
entries are selectable on the replay machine.
