# Odin dev-2026-12 performance rebaseline — macOS arm64

> Scratchpad-scene figures here predate its 2026-12-07 repair and measured a
> [collapsed editor and tree](scratchpad-scene-repair-dec-2026-macos-arm64.md).

## Decision

This establishes a compiler-version baseline for the current source. It does
not show a consistent runtime regression or a strong enough performance win to
attribute to Odin December. Ordinary interaction timings are mostly close;
deep layout work is effectively flat; the 10k-node probe trends faster with
December but has substantial November run-to-run spread. Deterministic work
counters are unchanged.

**Disposition:** keep this as the #265 and #260 December baseline and proceed
with the measured #260 profiling/prototype. Do not credit subsequent runtime
changes with compiler improvements from this comparison. The results are
directional, not a compiler release performance claim.

## Matched source and environment

- Alicorn: `58bdfa085a569dee76d6620e06561bc54491c1b4` (master). This includes
  the December migration and CI record; runtime source is the same for both
  builds.
- Scratchpad: `3ed4b260eabe677990e48c4c1b7ad26fd22e4171`.
- Caliber: `197cd964cc7265bc60df599a6b8562eac7c75f3a`.
- November Odin: `dev-2026-11:9a6991685`.
- December Odin: `dev-2026-12-nightly:709b1cf` (source commit
  `709b1cf510c95f4890976aae2f57e06e2efde230`).
- Host: Apple Silicon T8103 MacBook Air, macOS 27.2.1, Go 1.27.2. Both
  benchmark builds used `-o:speed`, the same checked-out source and the same
  pinned native dependencies.

No Alicorn or Scratchpad implementation changes were made for this comparison.
The direct Odin build harness used the same collection and linker arguments
for both compilers. Each benchmark binary ran in a separate process; ordinary
path and layout comparisons alternated compiler order across three process
runs.

## Compilation and artifacts

Odin's installed command set has no `clean` command or documented cache reset,
so a verified cold compiler-cache measurement was not available. “First” below
means the first observed compile invocation in this run, not a proven cold
cache. Warm values are repeated invocations with the same source and command.
They are small samples and show noticeable timing and RSS variation.

| Optimized build | November | December | Reading |
| --- | ---: | ---: | --- |
| `benchmarks/ordinary_path`, repeated wall time | 43.1 s, 33.6 s | 27.5 s, 26.9 s | Repeat medians: 38.4 s vs 27.2 s (−29%) |
| Ordinary-path compiler child peak RSS, repeated | 678, 763 MiB | 875, 866 MiB | Repeat medians: 720 MiB vs 870 MiB (+21%) |
| Ordinary-path executable | 4,106,680 B | 4,116,296 B | +9,616 B (+0.23%) |
| `benchmarks/layout_composition`, first observed build | 28.4 s | 27.7 s | One run each |
| Layout compiler child peak RSS | 383 MiB | 410 MiB | One run each |
| Full Scratchpad release build, matched warm run | 130.70 s | 124.05 s | One run each (−5.1%) |
| Full Scratchpad executable | 9,361,488 B | 9,466,592 B | +105,104 B (+1.12%) |

The initial full-app builds are not comparable: the November run took 289.89 s
while it populated Go/Rust build caches; December's first app build used those
already-warm caches and took 107.84 s. The matched warm rebuilds above used the
same `GOCACHE`, temporary directory policy, Scratchpad revision, Alicorn
revision, Caliber revision, and release flags. They still have only one sample
per compiler.

Compiler RSS is the maximum resident set reported for the directly launched
Odin child via `RUSAGE_CHILDREN`; it is not process-stage attribution. The
host's `/usr/bin/time -l` could not read `kern.clockrate` and omitted its memory
summary, so it was not used for RSS. Raw direct-build logs are linked below.

## Scratchpad-shaped ordinary path and #265

This is the headless `benchmarks/ordinary_path` scene, not a live native UI
trace. It drives typing, scrolling, selection, resizing, tabs, churn and idle
for 300 turns after 20 warm-up turns. Table values are the median across three
fresh-process runs of each binary's per-turn p50/p95/p99 wall time, in µs.
Rows are realized rather than virtualized: 1,000 rows produce 2,001 retained
nodes; 3,000 rows produce 6,001.

| Scenario | November p50 / p95 / p99 | December p50 / p95 / p99 |
| --- | ---: | ---: |
| Typing | 361 / 574 / 680 | 353 / 590 / 693 |
| Scroll | 461 / 570 / 620 | 456 / 598 / 771 |
| Selection | 206 / 231 / 256 | 204 / 240 / 295 |
| Resize | 990 / 1,245 / 1,455 | 1,007 / 1,407 / 2,859 |
| Tabs | 278 / 381 / 462 | 271 / 325 / 371 |
| Churn | 691 / 917 / 1,114 | 731 / 1,049 / 1,499 |
| Idle | 0.17 / 0.17 / 0.17 | 0.17 / 0.17 / 0.25 |

| Realized-row workload | November p50 / p95 / p99 | December p50 / p95 / p99 |
| --- | ---: | ---: |
| 1k unchanged | 1,525 / 1,821 / 1,868 | 1,602 / 1,952 / 2,114 |
| 3k unchanged | 5,228 / 6,333 / 7,032 | 5,508 / 7,866 / 8,576 |
| 3k wrapped height change | 10,359 / 22,463 / 35,882 | 8,319 / 13,065 / 17,673 |
| 3k cross-width change | 9,096 / 18,122 / 30,189 | 7,932 / 12,526 / 14,720 |

The unmodified work counters match between compilers: descriptions, reconcile
visits, measure executions, layout visits and paint visits are the same for
each corresponding workload. The timing differences do not form a consistent
pattern: idle and selection are unchanged; typing, scroll, resize and churn
are close or noisy; tabs and the two changing 3k-row cases trend faster with
December, while unchanged rows trend modestly slower.

## Deep constrained layout and #265

`benchmarks/layout_composition` ran 15 fresh runtimes per case, with three
alternating process runs per compiler. Values below are the median of those
process-level p50s, in ms. Node counts and measurement/layout work counters
matched across compiler versions.

| Shape | Stage | November p50 | December p50 |
| --- | --- | ---: | ---: |
| Alternating, depth 32 | Initial | 0.501 | 0.501 |
|  | Text edit | 0.544 | 0.543 |
|  | Resize | 0.474 | 0.492 |
| Row-heavy, depth 32 | Initial | 0.537 | 0.532 |
|  | Text edit | 0.555 | 0.556 |
|  | Constrained resize | 3.165 | 3.260 |
| Row-heavy, depth 48 | Initial | 1.004 | 0.977 |
|  | Text edit | 9.081 | 9.325 |
|  | Resize | 8.854 | 9.079 |
| Wide fit-content, 1,024 children | Initial | 3.591 | 3.367 |

These values are near-flat at the depth-32 cases and mixed at depth 48. The
wide case trends faster in December, but the small run count does not establish
a compiler-wide effect.

## 10,000 realized nodes and #260

`tools/bench_retained_locality.py` built the same `58bdfa0` source twice per
compiler (the “baseline” and “fixed” refs were deliberately identical) and
ran three alternating samples per ref. Thus the following medians use six
fresh-process samples per compiler; this is a repeatability check, not a
source A/B comparison.

| Work | November median (range) | December median (range) |
| --- | ---: | ---: |
| Initial 10k-node tree | 93.14 ms (54.03–127.42) | 51.54 ms (50.50–56.09) |
| Unchanged 10k-node root | 12.05 ms (10.70–24.42) | 9.55 ms (9.24–10.41) |
| Reuse update beside 10k descendants | 62.5 µs (41–86) | 38.5 µs (35–49) |

Work counters were identical: the unrelated sibling update examined/executed
zero measurement nodes, finalized one display command, performed no full
display pass, examined no semantic order, and used no global fallback. The
December medians are lower, but the November initial/unchanged ranges contain
large outliers. Treat the direction as promising rather than causal evidence.

## Scratchpad artifact and startup

Both full release artifacts were built successfully with manifests naming the
same Alicorn and Caliber commits. The December executable is 1.12% larger.
Native GUI startup was not measured: this environment has no available SDL
video display, so there is no valid interactive startup timing to compare.
The build duration is not a substitute for process startup latency.

## Raw captures

- [Build times, compiler RSS, binary sizes and build-cache notes](raw/odin-dev-2026-12-build-metrics-macos-arm64.json)
- [Ordinary path runs](raw/odin-dev-2026-12-ordinary-path-macos-arm64.txt)
- [Layout composition runs](raw/odin-dev-2026-12-layout-composition-macos-arm64.txt)
- [November 10k locality runs](raw/odin-dev-2026-12-retained-locality-nov-macos-arm64.txt)
- [December 10k locality runs](raw/odin-dev-2026-12-retained-locality-dec-macos-arm64.txt)
- [November direct build logs](raw/odin-dev-2026-12-ordinary-build-nov-run1-macos-arm64.log), [repeat](raw/odin-dev-2026-12-ordinary-build-nov-run2-macos-arm64.log)
- [December direct build logs](raw/odin-dev-2026-12-ordinary-build-dec-run1-macos-arm64.log), [repeat 1](raw/odin-dev-2026-12-ordinary-build-dec-run2-macos-arm64.log), [repeat 2](raw/odin-dev-2026-12-ordinary-build-dec-run3-macos-arm64.log)

The migration CI update remains in
[`docs/validation/odin-dev-2026-12.md`](../validation/odin-dev-2026-12.md).
