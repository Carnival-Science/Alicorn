# Issue #265 — ordinary-path execution cost and algorithmic scalability

## Decision summary

Two GO changes land in this pass. Both are internal and need no application
changes: no keyed regions, manual revisions, or reactive state.

1. **GO — clamp-insensitive measurement reuse (height-maximum floor).** The
   #240 depth sweep was quadratic because of cache thrash, not hashing. Each
   content child was measured twice per pass: by its fit-content parent
   against the parent's outer height maximum, and by layout against the
   parent's inner space. The two maximums never matched. Every layout level
   therefore missed the single-entry cache and remeasured its whole subtree.
   Measurement reads a bounded height maximum only to clamp. A result whose
   retained floor fits under a new maximum is exactly what a fresh measurement
   would produce, so it is reused. The floor is the natural height combined
   with every realized flow child's floor. Executed measurements at depth 32
   fall from 594 to 66, and initial description falls from 1.93 to 0.39 ms.
   Executed measurements are now linear in realized nodes for unclamped trees.
   The measurement stage as a whole is not: every measure request, hits
   included, still computes the recursive content signature (ledger item 4),
   so signature traversal remains O(nodes x depth) for deep fit-content trees.
2. **GO — zero-alternative fast path for adaptive ancestor walks.** Every
   description pass called `adaptive_node_has_alternative_ancestor` for every
   described node, at least twice. Each call is a parent-chain walk with one
   map lookup per ancestor. Ordinary trees have no adaptive alternatives. A
   retained count of alternative nodes now short-circuits the walks and the
   adaptive semantic sync loop. Semantic sync for an unchanged 1,000-row root
   falls from about 101 µs to under 1 µs.

The remaining candidates are measured and deferred, or routed to the issue
that owns them. See the bottleneck ledger.

## Method

- **Hardware:** AMD Ryzen 5 7600X, 16 GB, Windows 10 Home 19045.
- **Compiler:** Odin `dev-2026-11-nightly:08539cd`, `-o:speed`.
- **Base:** `f3065df` (`origin/master`). **Branch:** `perf/issue-265-ordinary-path`.
- **Workloads:** run by the new headless benchmark
  [`benchmarks/ordinary_path`](../../benchmarks/ordinary_path/main.odin). No
  GPU, host, or present is involved; it reports the runtime's always-on stage
  timers.
  - Scratchpad interactions: the issue #229 scene through `testui`, 300
    turns after 20 warm-up turns.
  - Rows: the #190/#230 shape, 1,000 and 3,000 realized rows, 100 turns.
  - Mixer: a new audio-tool-shaped console, 32 strips, 300 turns. Its
    `Fader_Value` arm changes one controlled fader value per turn. That is a
    controlled-value update workload, not a complete pointer-drag benchmark:
    it involves no hit testing, capture or input routing.
- **Repetitions:** base and branch binaries ran alternately five times. The
  tables report the median across runs of each run's per-turn percentile.
  Same-process noise between runs was about 10–15% before alternating.
- **Deep composition:** the existing
  [`benchmarks/layout_composition`](../../benchmarks/layout_composition/main.odin)
  sweep, 15 fresh runtimes per case, median of three alternating runs.
- **Units:** frame build means the `Description` stage (begin_frame through
  end_frame, including application description). Times are in µs unless
  marked ms. Deterministic work counters are reported separately from time.

The #240 record lists 8.75 ms for the alternating depth-32 initial
description. The `-o:speed` base measured here is 1.93 ms; the #240 figure
appears to come from an unoptimized build. The scaling problem it pointed at
is real either way: from depth 16 to depth 32, measurement work grew 3.5× and
time grew 4×.

## Results

### Deep composition (#240 sweep), ms, base → branch

| Shape | Depth / nodes | Initial p50 | Edit p50 | Width change p50 | Initial / edit / resize measures |
|---|---:|---:|---:|---:|---:|
| Alternating | 4 / 11 | 0.094 → 0.080 | 0.146 → 0.130 | 0.076 → 0.059 | 20/19/18 → 10/9/8 |
| Alternating | 8 / 19 | 0.174 → 0.114 | 0.195 → 0.147 | 0.128 → 0.102 | 54/49/50 → 18/13/14 |
| Alternating | 16 / 35 | 0.480 → 0.191 | 0.452 → 0.179 | 0.385 → 0.127 | 170/157/162 → 34/21/26 |
| Alternating | 32 / 67 | 1.926 → 0.385 | 1.839 → 0.317 | 1.748 → 0.276 | 594/565/578 → 66/37/50 |
| Row-Heavy | 4 / 11 | 0.090 → 0.079 | 0.151 → 0.129 | 0.083 → 0.060 | 21/19/18 → 11/9/8 |
| Row-Heavy | 8 / 19 | 0.174 → 0.103 | 0.203 → 0.140 | 0.135 → 0.075 | 55/49/48 → 19/13/12 |
| Row-Heavy | 16 / 35 | 0.495 → 0.185 | 0.480 → 0.174 | 0.418 → 0.113 | 171/157/156 → 35/21/20 |
| Row-Heavy | 32 / 67 | 2.070 → 0.412 | 1.990 → 0.318 | 1.916 → 1.838 | 595/565/564 → 67/37/564 |

Executed measurements are now linear in realized nodes. Total
measurement-stage work is not yet linear: the recursive content-signature walk
on every request remains (ledger item 4). One case does not improve:
Row-Heavy depth 32 after the resize to 520 units. There the nested padding
and fixed tail widths overflow the row, the content is genuinely clamped by
its height maximum, and the floor correctly falls back to exact matching.
This is a null result for an overflowing layout, not a regression.

### Representative consumers, base → branch (median of 5 runs)

| Workload | Frame build p50 | p95 | p99 | Layout p50 | Semantic sync p50 | Measures/turn |
|---|---|---|---|---|---|---|
| Scratchpad typing | 185 → 155 (−16%) | 273 → 241 (−12%) | 311 → 261 (−16%) | 0 → 0 | 10 → 0 | 1 → 1 |
| Scratchpad scroll | 298 → 226 (−24%) | 365 → 273 (−25%) | 460 → 317 (−31%) | 106 → 71 | 11 → 1 | 15 → 5 |
| Scratchpad selection | 110 → 85 (−22%) | 130 → 101 (−23%) | 163 → 125 (−23%) | 0 → 0 | 9 → 0 | 0 → 0 |
| Scratchpad resize | 609 → 490 (−20%) | 754 → 637 (−16%) | 827 → 729 (−12%) | 203 → 168 | 29 → 1 | 32 → 22 |
| Scratchpad tabs | 186 → 128 (−31%) | 229 → 155 (−32%) | 270 → 187 (−31%) | 48 → 16 | 10 → 0 | 12 → 2 |
| Scratchpad churn (negative control) | 397 → 357 (−10%) | 507 → 461 (−9%) | 571 → 563 (−1%) | 93 → 84 | 10 → 1 | 73 → 69 |
| Scratchpad idle | 0 → 0 | 0 → 0 | 0 → 0 | 0 → 0 | 0 → 0 | 0 → 0 |
| Rows 1k unchanged | 850 → 604 (−29%) | 948 → 685 (−28%) | 1060 → 804 (−24%) | 0 → 0 | 101 → 0 | 0 → 0 |
| Rows 1k main-height | 1017 → 743 (−27%) | 1146 → 820 (−28%) | 1224 → 831 (−32%) | 128 → 115 | 103 → 0 | 2 → 2 |
| Rows 1k cross-width | 984 → 736 (−25%) | 1069 → 852 (−20%) | 1244 → 1028 (−17%) | 127 → 124 | 102 → 0 | 0 → 0 |
| Rows 3k unchanged | 3643 → 2644 (−27%) | 4943 → 4220 (−15%) | 5244 → 4504 (−14%) | 1 → 0 | 397 → 0 | 0 → 0 |
| Rows 3k main-height | 4965 → 3707 (−25%) | 6075 → 5425 (−11%) | 6940 → 5757 (−17%) | 769 → 719 | 421 → 0 | 2 → 2 |
| Rows 3k cross-width | 4683 → 3560 (−24%) | 5754 → 4924 (−14%) | 6456 → 5154 (−20%) | 760 → 713 | 408 → 0 | 0 → 0 |
| Mixer unchanged | 134 → 93 (−30%) | 157 → 115 (−27%) | 179 → 143 (−20%) | 0 → 0 | 15 → 0 | 0 → 0 |
| Mixer meters (all strips, every turn) | 214 → 173 (−19%) | 255 → 207 (−19%) | 281 → 245 (−13%) | 64 → 64 | 15 → 0 | 0 → 0 |
| Mixer fader value (controlled update) | 138 → 97 (−30%) | 156 → 119 (−24%) | 181 → 136 (−24%) | 0 → 0 | 15 → 0 | 0 → 0 |

Churn changes every realized row on every turn and cannot reuse
descriptions. It improves least, as expected for a negative control. Its
remaining cost is text shaping and per-node copying. Idle performs no work
before or after.

Headless Scratchpad frame build is 0.1–0.5 ms p95, well inside #229's
4–5 ms p95 CPU target. That target covers the whole native frame build
including the host; this benchmark measures only the runtime share. The 3k
realized-row root is the one ordinary workload still near the target, and
its remaining cost is per-node description and reconciliation (ledger items
4–6).

### Native hosts: Scratchpad-shaped workload

`tools/bench_scratchpad_workload.ps1` ran the same scene through the real
hosts: SDL_GPU, WebGPU on D3D12, and WebGPU on Vulkan. Each run is one process
with 24 described frames, and values are the median of per-run p95 in ms. With
24 frames, p95 is close to each run's maximum. A first three-run pass had
single-run outliers in both directions, including churn on Vulkan at +66%.
Churn and resize were therefore re-run with seven runs each.

| Scenario (runs) | Stage | SDL_GPU | D3D12 | Vulkan |
|---|---|---|---|---|
| resize (7) | frame build | 0.490 → 0.451 (−8%) | 0.567 → 0.488 (−14%) | 0.529 → 0.472 (−11%) |
| resize (7) | semantic sync | 0.020 → 0.002 | 0.019 → 0.002 | 0.020 → 0.002 |
| churn (7) | frame build | 0.889 → 0.816 (−8%) | 0.914 → 0.812 (−11%) | 0.926 → 0.955 (+3%) |
| churn (7) | semantic sync | 0.019 → 0.002 | 0.019 → 0.003 | 0.021 → 0.003 |
| typing (3) | frame build | 0.402 → 0.307 (−24%) | 0.428 → 0.376 (−12%) | 0.372 → 0.323 (−13%) |
| selection (3) | frame build | 0.339 → 0.275 (−19%) | 0.350 → 0.276 (−21%) | 0.315 → 0.319 (+1%) |
| tabs (3) | frame build | 0.299 → 0.314 (+5%) | 0.360 → 0.326 (−9%) | 0.334 → 0.316 (−5%) |
| scroll (3) | frame build | 0.326 → 0.348 (+7%) | 0.316 → 0.309 (−2%) | 0.313 → 0.300 (−4%) |

Semantic sync falls by about 90% on every renderer and scenario, and reconcile
falls in most cells. The native scroll and tabs drivers move retained scroll
offsets and do not remeasure fit-content content the way the headless scroll
arm does, so the measurement fix has little to act on there. Their remaining
±5–7% differences are within this harness's three-run noise. These numbers
cover the runtime share of the native frame only; GPU execution and scanout
are not measured. Real Scratchpad application validation remains the consumer
gate for #265.

## Ranked bottleneck ledger

Each candidate was attributed by experiment on the same binaries: the
candidate's work was removed temporarily and the change measured. The ranking
is by measured wall-time share on the affected workload, not by visit count.

| # | Candidate | Evidence | Decision |
|---|---|---|---|
| 1 | Measurement cache thrash between content-parent and layout height maximums | 528 of 594 depth-32 misses had the reason "normalized height constraint" with only the maximum differing. The fix makes measures linear and is 5× faster at depth 32. Scratchpad tabs −31%, scroll −24%. | **GO** (this PR) |
| 2 | Adaptive alternative ancestor walks on every described node | Semantic sync was 101 µs per unchanged 1k-row pass and is now under 1 µs. Rows 1k −29%, mixer −30%. | **GO** (this PR) |
| 3 | Eager trace-string formatting on measure misses (`fmt.tprintf` with floats plus a persistent string clone per miss) | 30% of depth-32 time before #1, 7% after #1, 28% in the clamped Row-Heavy fallback. | **Small bounded follow-up**, kept out of this PR. Formatting strings nobody reads is unnecessary work. A lazy structured reason, following the existing `Trace_Layout_Reason` pattern, must preserve the inspector's text. |
| 4 | Recursive content-signature walk on every measure request (O(subtree)) | Removing the recursion (incorrect; used only for attribution) saves 15% on the initial and 26% on edits at depth 32 after #1. Scratchpad shows no measurable share. | **DEFER.** Memoizing needs invalidation at every node and measure-state mutation site. The benefit is limited to deep fit-content trees. |
| 5 | Per-described-node description record (736 bytes) copy and exact comparison | About 77 ns of exact-match work per node, and roughly 1.5 MB of description traffic per 1k-row pass. | **Route to #260**, which owns compact hot/cold node storage. Use this benchmark as the shared baseline. |
| 6 | Application-side description emission | About 0.15 µs per node (about 300 µs per 2k nodes). | **No change here.** Inherent to root description. Keyed regions remain the measured escape hatch (#231). |
| 7 | Root layout of a Column with thousands of realized children | 115–124 µs per 1k children with only 5 node visits, because the parent still iterates its child list. | **DEFER** to #230 (sparse layout propagation). The cost is O(siblings) by design; virtualization is the ordinary remedy at this scale. |
| 8 | Text shaping on each typing keystroke | About 60 µs of the 155 µs typing frame is `Measure_Text` for one field. | **Separate investigation** (text cache; see #233). It is out of scope for algorithmic scaling. |
| 9 | Per-node map deletes on the reuse path (`computed_styles`, `region_appearance_revisions`, pointer hit shapes) | Several hash-map operations per node per pass. Not isolated individually. | **DEFER** as micro-optimization; revisit with #260's storage layout. |

## Correctness

- **Height-maximum floor.** Reuse requires an identical input revision,
  content signature, dependency generations, width constraint, height
  minimum, and boundedness. Only a larger or equal bounded maximum at or above
  the floor is reused. A clamp anywhere in the measured subtree makes the
  result exact-match only. A hit retains the latest request's constraints, so
  retained remeasurement from the dirty queue and parent propagation replays
  what layout last asked for. The content signature hashes a
  clamp-insensitive child's floor instead of its most recent requester's
  maximum, so the parent and layout no longer invalidate each other.
- **Adaptive count.** `retained_adaptive_alternative_nodes` changes only
  where `node.adaptive_alternative` is assigned (`copy_node_description`) and
  where a node retires (`retire_subtree`). The fast paths return the walks'
  own answers for a tree with no alternatives.
- **New regressions:**
  - [`runtime/layout_measure_floor_test.odin`](../../runtime/layout_measure_floor_test.odin):
    - linear measurement in deep trees (red on base: 594 measures for 67 nodes);
    - a frame-height sweep through, onto, and below the floor, plus content
      growth past a fixed frame, each step compared with a fresh runtime
      including retained measure results and constraints;
    - direct floor-hit, below-floor, and boundedness-change checks;
    - deep Alternating and Row-Heavy trees after a retained text edit and
      three resizes, compared with fresh runtimes.
  - [`runtime/layout_measure_floor_nested_test.odin`](../../runtime/layout_measure_floor_nested_test.odin):
    - review follow-up for stale descendant constraints. A nested content
      parent's maximum is raised through a floor hit. A descendant then grows
      through the retained text-edit path past the maximum its ancestors last
      kept (asserted). The maximum is then lowered through another floor hit
      and the descendant grows beyond it, so the clamp must bind. Finally the
      descendant shrinks and the frame is restored. Each step is compared with
      a fresh runtime on geometry and measured results.
    - the child-floor aggregation, exercised directly with a forced
      clamp-sensitive child. Under current rules a clamped content child
      implies a clamped parent, because the child receives the parent's outer
      maximum. The aggregation guards future rules that hand a child a
      tighter maximum. A mutant that skips it passes every other test and
      fails this one.
  - [`runtime/ordinary_path_test.odin`](../../runtime/ordinary_path_test.odin):
    the adaptive count through appearance, alternative switch, owner
    retirement, and reappearance, with presentation checked at each step.
- `odin test runtime`: 600 tests pass. The pre-existing 215-byte leak in
  `test_invalidation_frontier_captures_region_and_changed_outputs` is
  unchanged; it is the same leak recorded in the #240 record.
- Settled idle performs zero work in every benchmark workload.

## Benchmark counters

All per-turn work counters are deltas measured from `Frame_Stats`. The first
revision of the rows and mixer arms printed placeholder zeros for paint visits
and text shapes, and printed the retained node count as described nodes. Those
values are now measured. The tables above use only timing and
measured-execution columns, so they are unaffected.

## Also fixed

The Scratchpad fixture's typing step wrapped `edit_line_len` to zero after
256 turns and then indexed position −1. It now wraps to one byte, matching the
existing Churn path. This only affected long benchmark runs.

## Follow-up

- Validate in the real Scratchpad application. That remains #265's consumer
  gate; keep #265 open until those measurements exist.
- See [Phase 2 signature-cost measurements and algorithmic guards](issue-265-phase2-algorithmic-scaling.md)
  for the local M1 depth/width work counters and the rejected bottom-up cache
  experiment.
- Lazy measure-trace formatting (ledger item 3) as a small, bounded follow-up.
- #260: adopt `benchmarks/ordinary_path` as the shared baseline for compact
  node storage (ledger items 5 and 9).
- Revisit ledger items 3 and 4 if a real consumer shows deep or clamped
  fit-content composition.
