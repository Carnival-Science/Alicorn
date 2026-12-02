# Issue #265 Phase 2 — signature cost, request tracing, and algorithmic guards

Phase 2 investigation for [issue #265](https://github.com/Carnival-Science/Alicorn/issues/265), started from master `2d4c2940` and extended on `b7ec3882`. Phase 1's corrected timing comparison and application workloads remain in [issue-265-ordinary-path.md](issue-265-ordinary-path.md). This report records local signature-work baselines, an evaluated bottom-up cache experiment, an ordered measurement-request diagnostic, and the algorithmic guards retained in code.

## Findings

The historical `8.752 ms` depth-32 result in the #240 census is not the comparable current baseline: that earlier run used a different build configuration. The matched `-o:speed` #267 comparison measured the Alternating 67-node initial description at `1.926 ms` before the fix and `0.385 ms` after it. The post-fix executed-measurement count is 66, but that does not establish linear total measurement work. [Phase 1 report](https://github.com/Carnival-Science/Alicorn/blob/2d4c29400eb2986bf97270d8add6f7976614bca4/docs/research/issue-265-ordinary-path.md#L60-L64), [#240 census](https://github.com/Carnival-Science/Alicorn/blob/2d4c29400eb2986bf97270d8add6f7976614bca4/docs/research/issue-240-layout-composition.md#L66-L104), [PR #267 merge](https://github.com/Carnival-Science/Alicorn/commit/d21f546263b88cb0103ef4376904cc7e6c696a5f).

The remaining signature cost is algorithmic. `layout_measure_node` computes a content signature before testing the one-entry cache. A miss measures content and computes the signature again to retain the settled child state; a hit still pays the first walk. Each walk hashes active realized flow descendants, skips positioned children, and recurses into nested content-height children. Across nested boundaries this repeats work over overlapping subtrees, giving a deep tree work proportional to the sum of subtree sizes (worst case `O(nodes × depth)`). Phase 2 adds counters for signature nodes, child entries examined, and content-scope ancestor checks. [Baseline signature walk](https://github.com/Carnival-Science/Alicorn/blob/2d4c29400eb2986bf97270d8add6f7976614bca4/runtime/layout_measure.odin#L228-L293), [baseline request path](https://github.com/Carnival-Science/Alicorn/blob/2d4c29400eb2986bf97270d8add6f7976614bca4/runtime/layout_measure.odin#L716-L839), [current `Frame_Stats`](../../runtime/runtime.odin).

Phase 1's attribution-only removal of recursive signatures saved 15% on depth-32 initial description and 26% on edits after the cache-floor fix; Scratchpad showed no measurable signature share. That experiment deliberately removed correctness work and is evidence of opportunity, not a valid optimization. Phase 2 adds signature-node, sibling-entry, and content-scope counters. Their results do not support accepting a persistent aggregate cache without real-consumer evidence. [Phase 1 bottleneck ledger](https://github.com/Carnival-Science/Alicorn/blob/2d4c29400eb2986bf97270d8add6f7976614bca4/docs/research/issue-265-ordinary-path.md#L152-L165).

## Cache equivalence to preserve

The retained key comprises normalized constraints, local `input_revision`, realized-child `content_signature`, and metric, typography, and font dependency generations. The signature is not just authored structure: it covers child identity/order, layout hash, input revision, current result size, current constraints (using a valid height floor for clamp-insensitive children), dependency generations, and axis-dependency bits. It excludes positioned children and does not walk unrealized rows of a declared-extent scroll region. [Key types](https://github.com/Carnival-Science/Alicorn/blob/2d4c29400eb2986bf97270d8add6f7976614bca4/runtime/runtime.odin#L330-L370), [signature fields and boundaries](https://github.com/Carnival-Science/Alicorn/blob/2d4c29400eb2986bf97270d8add6f7976614bca4/runtime/layout_measure.odin#L233-L293).

Equivalence requires a valid retained key and equal input revision, content signature, and dependency generations. Constraints match exactly except for the height-maximum floor rule: width, height minimum, and boundedness remain equal; a bounded maximum may reuse the result only when the retained floor is valid and the requested maximum is at least that floor. A clamp-sensitive result therefore remains exact-match only. A floor hit updates the stored request constraints. [Key comparison and floor eligibility](https://github.com/Carnival-Science/Alicorn/blob/2d4c29400eb2986bf97270d8add6f7976614bca4/runtime/layout_measure.odin#L518-L566).

The child result and key are mutable during one description/stabilization pass. The implementation recomputes the parent signature after measuring children for this reason. Any bottom-up or pass-local aggregation experiment must preserve the current signature meaning and ordering, and show exactly when an aggregate becomes valid or is invalidated by child result, constraint, or dependency changes. Do not assume a frame-wide signature is stable. Also record `force_unbounded_text_shape` as a request mode: it affects miss-side shaping at unbounded width, although it is not currently a `Measure_Cache_Key` field. Establish whether it changes observable equivalence before proposing a key change. [Pre/post update and mode parameter](https://github.com/Carnival-Science/Alicorn/blob/2d4c29400eb2986bf97270d8add6f7976614bca4/runtime/layout_measure.odin#L716-L839), [mode call sites](https://github.com/Carnival-Science/Alicorn/blob/2d4c29400eb2986bf97270d8add6f7976614bca4/runtime/layout_grid.odin#L425-L451).

## Phase 2 measurements and decision

The Runtime now counts content-signature node visits, child entries examined,
and recursive content-scope checks separately from executed measurements. The
layout-composition benchmark reports those counts for initial description,
retained text edit, width resize, and a flat fit-content workload. These
counters expose algorithmic work; they are not timing instrumentation that
proves a particular user-facing latency.

Local run on a MacBook Air M1, Odin `dev-2026-11:9a6991685`, optimized with
`-o:speed`. Each layout-composition case used 15 fresh runtimes. Values below
are p50 CPU time; the host and GPU are not involved.

| Workload | p50 | Signature nodes | Child entries | Scope checks | Executed measures |
| --- | ---: | ---: | ---: | ---: | ---: |
| Alternating, depth 16 / 35 nodes, initial | 0.235 ms | 442 | 882 | 1,326 | 34 |
| Alternating, depth 32 / 67 nodes, initial | 0.538 ms | 1,650 | 3,298 | 4,686 | 66 |
| Row-heavy, depth 16 / 35 nodes, initial | 0.221 ms | 442 | 882 | 1,325 | 35 |
| Row-heavy, depth 32 / 67 nodes, initial | 0.504 ms | 1,650 | 3,298 | 4,685 | 67 |
| Row-heavy, depth 32, width resize to 520 | 3.106 ms | 13,090 | 26,178 | 52,463 | 564 |
| Flat fit-content, 256 / 512 / 1,024 realized children | 0.747 / 1.499 / 3.158 ms | 2 each | 512 / 1,024 / 2,048 | 1,030 / 2,054 / 4,102 | 257 / 513 / 1,025 |

Deep signature and scope counts grow about 3.5–3.7× when depth doubles. This
confirms the remaining nested-work cost rather than establishing a linear
signature path. Flat child scans scale linearly: the signature examines each
realized child twice, once before and once after measurement. The clamped
row-heavy resize is a separate high-work case; it executes 564 measurements
and should not be judged by the unclamped-tree limit.

A bottom-up per-node digest cache was prototyped and then removed. The
prototype required explicit invalidation through content-height ancestors and
more retained state. Its exploratory depth-32 initial timings were about
1.13–1.14 ms, versus about 0.50 ms for the recursive implementation. The runs
used 15 samples but did not have perfectly identical diagnostic counters, so
the difference is a rejection signal rather than a publishable performance
claim. The implementation also made cache ownership and invalidation harder
to reason about without evidence that real consumers benefit. **Decision:
NO-GO for this cache design.** Keep the recursive signature oracle until a
consumer workload demonstrates a meaningful bottleneck and a replacement
passes fresh-Runtime parity.

An early local run tripped the nested floor test's text-growth threshold on
both the experimental code and an untouched `2d4c2940` source archive. The
final full Runtime run passed the test. That transient failure did not
establish a cache defect; cross-host stability of the fixture remains worth
watching.

## Phase 2A — ordered request trace and bounded-cache replay

The earlier Phase 2 report deferred the ordered request trace. This section
completes that diagnostic without changing production measurement behavior or
adding a production cache. The trace recorder is compiled only with
`ALICORN_MEASURE_REQUEST_TRACE=true`; the ordinary optimized benchmark and the
diagnostic executable were built and run separately.

The trace records each request's sequence and phase, node ID and depth,
`force_unbounded_text_shape`, cache hit/miss, miss reason, pre-measure lookup
key, post-measure stored key, and height-floor state. Keys include constraints,
input revision, content signature, and metric, typography, and font generations.
The compressed artifacts contain the full ordered events and per-node/cache
summaries:

- [Complete ordered request trace](issue-265-phase2a-measure-request-trace.txt.gz)
- [Per-node reuse distances and capacity replay](issue-265-phase2a-measure-request-summary.txt.gz)

### Method

Local optimized run on a MacBook Air M1 with Odin
`dev-2026-11:9a6991685`. Timings use 15 samples per case and fresh runtimes;
the tracing executable reports no timings. Row-heavy cases start at width 720,
edit the retained text field, then resize to 520. The depth curve uses the same
sequence at depths 8, 16, 24, 32, 40, and 48. The threshold test repeats the
520/720 widths seven times after the retained text edit. The settings fixture
models a nested settings surface with modal shell, category controls, scroll
region, grouped wrapped settings, preference filter, and footer; it uses
1.5× text scale and resizes from 720 to 520 to 440. It is a benchmark fixture,
not an execution of Scratchpad itself.

Reproduction from the repository root:

```sh
odin build benchmarks/layout_composition -collection:alicorn=. -o:speed -out:out/layout_composition
out/layout_composition
odin build benchmarks/layout_composition -collection:alicorn=. -o:speed -define:ALICORN_MEASURE_REQUEST_TRACE=true -out:out/layout_composition_trace
out/layout_composition_trace
```

Run the normal binary for timing and the diagnostic binary for traces. Do not
compare latency from a trace-enabled build.

### Clamped depth curve

The resize timing and trace-work counts come from separate runs. Times are CPU
description p50/p95; trace counts are deterministic for this fixture.

| Row-heavy depth / nodes | Resize p50 / p95 | Requests | Executed measures | Signature nodes | Scope checks |
| --- | ---: | ---: | ---: | ---: | ---: |
| 8 / 19 | 0.141 / 0.177 ms | 34 | 12 | 126 | 399 |
| 16 / 35 | 0.217 / 0.281 ms | 66 | 20 | 442 | 1,295 |
| 24 / 51 | 0.318 / 0.416 ms | 98 | 28 | 950 | 2,703 |
| 32 / 67 | 3.072 / 4.214 ms | 1,682 | 564 | 13,090 | 52,463 |
| 40 / 83 | 5.542 / 6.714 ms | 2,582 | 864 | 24,682 | 98,855 |
| 48 / 99 | 8.482 / 8.782 ms | 3,674 | 1,227 | 41,650 | 166,749 |

The discontinuity is between depths 24 and 32: resize work rises from 28 to
564 executed measurements. At depth 32, 26,178 child entries were examined.
The current rerun's p50 is close to the earlier 3.106 ms result, but this is
not a controlled before/after comparison.

### Depth-32 miss classification and per-node reuse

The known 520-width resize produced 1,682 requests: 1,118 existing-cache hits
and 564 executed measurements. Of the misses, 531 changed constraints only;
33 changed constraints plus at least one other key input. There were no
input-only, content-only, dependency-only, or initial misses in this resize.

The trace covered 66 requesting nodes. Across those nodes there were 595
distinct exact lookup keys in total, with 33 nodes seeing more than one key;
the largest per-node set contained 33 keys. Repeated exact-key reuse had a
maximum reuse distance of zero (no distinct key intervened). Of the 1,118
actual hits, 1,087 were exact-key repeats and 31 used height-floor equivalence
for constraint variants. None of the 564 actual misses had an earlier
floor-compatible cached key available for reuse in this scenario.

### Capacity replay

An offline per-node LRU replay applies the current exact constraint,
dependency, and height-floor matching rules at capacities 1, 2, 3, 4, and 8.
Capacity 1 reproduces the observed hit/miss totals exactly for every captured
phase. The other columns are potential misses rescued on the fixed observed
request sequence:

| Workload | Capacity 1 | 2 | 3 | 4 | 8 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Depth-32 resize 720 → 520 after text edit | 0 | 0 | 0 | 0 | 0 |
| Seven-phase 520/720 threshold sequence | 0 | 6 | 6 | 18 | 18 |
| Two settings resizes, 720 → 520 → 440 | 0 | 20 | 20 | 20 | 20 |

Every cell is a rescued-miss count; capacity 1 is the observed one-entry
baseline and rescues no misses.

The first row is the target diagnostic: a larger per-node cache does not save
any of the 564 measurements. In the threshold sequence, the first resize has
no rescued misses. Across the six subsequent alternating phases, capacities
2/3 save one miss per phase and capacities 4/8 save three: 6 or 18 of 1,800
actual misses in those six phases.

The settings fixture has 72 requests and 54 actual misses per resize. It
contains 62 distinct exact keys across 42 requesting nodes; 20 nodes have two
keys. A capacity-2 replay finds 10 compatible prior entries per resize, each
at reuse distance one; capacities 3, 4, and 8 find no additional opportunities.
This is a small but repeatable opportunity in this synthetic fixture, not
evidence of a production-wide speedup.

The replay is deliberately a fixed-sequence diagnostic. If a simulated cache
hit skipped measurement, real child results could change and later request
keys or traversal could differ. Thus rescued-miss counts are potential reuse,
not a measured reduction in runtime or proof of fresh-runtime equivalence. A
production candidate would need a dynamic execution replay, correctness oracle,
memory accounting, and end-to-end timing.

### Repeated resize timing

The separate optimized timing run repeated 520/720 widths seven times after
the text edit. Each 520 phase executed 564 measures; each 720 phase executed
36. The four clamped phases had p50s of 3.011–3.058 ms and p95s of
3.662–6.595 ms. The three wider phases had p50s of 0.440–0.451 ms. Counts and
latency show no warm-up reduction in the clamped work. The measurement counts
are stable; p95 timing varies with host load.

The settings fixture's separate timing run measured 0.584 / 0.624 ms p50/p95
at width 520 and 0.544 / 0.610 ms at width 440, with 54 executed measures and
35 signature-node visits in each resize.

### Phase 2A decision

- **NO-GO for a multi-entry cache as a fix for the depth-32 clamped hotspot.**
  Capacities up to eight rescue none of its 564 executed measurements.
- **NO-GO for adding a production Runtime cache from this evidence.** The
  settings fixture has a capacity-2 opportunity, but it is synthetic and the
  fixed-sequence replay does not establish dynamic correctness or latency gain.
- A capacity-2 prototype is worth reconsidering only if profiling a real
  settings/dialog consumer confirms the same repeated-key pattern. It should
  remain a bounded experiment with fresh-Runtime parity and measured memory
  and end-to-end latency gates.

The bottom-up retained signature-cache prototype remains **NO-GO**. No
signature index, multi-entry cache, or measurement storage redesign was added.

## Implemented algorithmic guards

1. Deep alternating and row-heavy layouts retain the Phase 1 executed
   measurement ceilings and cap the 16-to-32-depth signature-node,
   child-entry, and scope-check work growth at 4×. This is a regression ceiling
   around today's roughly quadratic signature behavior, not a claim of linear
   scaling.
2. Flat fit-content trees at 256, 512, and 1,024 realized children guard the
   signature child scan against superlinear growth and verify that fixed-height
   children are not recursively traversed.
3. A fixed-height Button description asserts zero signature visits, and the
   next settled `begin_frame` asserts zero additional measurement or signature
   work.

The existing floor-threshold and retained text-edit tests continue to compare
the Runtime against fresh instances. The benchmark additionally reports the
depth-32 clamped resize counts. A 4k width sweep, broader
typography/font/structure mutation matrix, and a real Scratchpad A/B remain
outstanding; they are not implied by these deterministic guards or the
fixed-sequence cache replay.

## Phase 2 completion — slopes, consumer acceptance, and guards (2026-12-02)

This section completes the remaining Phase 2A sweeps, the real-consumer gate
(2D), and the deferred guard rows, and records a correctness regression the
new guards found. Local run on Apple Silicon (arm64 macOS), Odin
`dev-2026-12-nightly:709b1cf`, `-o:speed`, headless CPU. Absolute timings are
not comparable with the M1 / `dev-2026-11` tables above; compare within a
table only.

Raw captures:

- [Slope and transition sweeps](issue-265-phase2-sweeps-dec2026-macos-arm64.txt)
  (`out/layout_composition --phase2-sweeps`, 9 fresh runtimes per case)
- [Scratchpad consumer A/Bs and request trace](issue-265-phase2-scratchpad-consumer-dec2026-macos-arm64.txt)

### Slopes by shape

`--phase2-sweeps` reuses the benchmark composition with `breadth`
fixed-height leaves inside each level's tail. The resize is 720 → 520 after a
retained text edit (the clamping sequence). Counts are deterministic.

| Family | Mode | Depth / breadth | Nodes | Initial p50 | Resize p50 | Resize executions | Resize signature nodes |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Breadth at depth 16 | Row-heavy | 16 / 0 → 256 | 35 → 4,131 | 0.14 → 11.15 ms | 0.14 → 5.23 ms | 20 (all) | 442 (all) |
| Depth at ~1,024 nodes | Row-heavy | 4 / 254 | 1,027 | 1.73 ms | 0.76 ms | 8 | 40 |
| | | 16 / 62 | 1,027 | 1.90 ms | 0.86 ms | 20 | 442 |
| | | 32 / 30 | 1,027 | 2.26 ms | 2.83 ms | 564 | 13,090 |
| | | 64 / 14 | 1,027 | 3.42 ms | 13.87 ms | 2,147 | 95,810 |
| Depth at ~1,024 nodes | Alternating | 32 / 30 | 1,027 | 2.29 ms | 1.14 ms | 50 | 1,650 |
| | | 64 / 14 | 1,027 | 3.44 ms | 13.74 ms | 2,178 | 95,810 |
| Proportional | Row-heavy | 6/9 → 30/32 → 62/64 | 69 → 1,023 → 4,095 | 0.15 → 2.11 → 12.17 ms | 0.12 → 2.52 → 18.02 ms | 10 → 499 → 2,018 | 77 → 10,912 → 87,360 |

- **Breadth is not the problem.** At fixed depth, measurement and signature
  work are independent of breadth; time grows linearly with realized nodes
  (description and layout), as the flat guard already asserts.
- **Depth is.** Once the wrapped text overflows the clamped height, executed
  measurements grow roughly with depth² at a fixed node count. The alternating
  composition, which never clamps at depth 32, does at depth 64. Edits behave
  the same (depth 64: 1,414–2,149 executions, 9.5–13.3 ms).

### Transitions

- **Drag across the threshold.** Row-heavy depth 32 switches regime between
  640 and 620 units in both directions. Every clamped step costs 563–564
  executions (1.89–2.02 ms p50), and every unclamped step costs 36 (≈0.27 ms).
  There is no hysteresis and no warm-up gain. Alternating depth 32 stays at
  50 executions (≈0.29 ms) across 720 → 440 → 720.
- **Entry.** A cold first description already at 520 with the short initial
  text is not clamped (67 executions, 0.31 ms). An unchanged re-description of
  a settled clamped tree does no measurement work. A text edit that makes the
  text overflow while narrow costs 565 executions (2.06 ms). The trigger is
  overflowing wrapped content at a narrow width, not narrowness alone.
- **Text scale at fixed extent** (1.35 → 1.6): 66–67 executions at 720. At the
  clamped width 520 it now costs 595 executions; see the correctness
  regression below for why the previous 66 was wrong.

### Real Scratchpad settings surface

A local harness, not committed to Scratchpad, drove Scratchpad `main`
(`4fa0723`) through its real Settings surface. It ran on one retained runtime
per run and 15 runs per process, at text scale 1.5: initial 900×650, unchanged
rebuild, resizes to 720×420, 480×360, 720×420 and 900×650, then text scale
1.25 and a category switch. After the sequence it compares the retained
runtime with a fresh one using Scratchpad's own node, style, bounds, semantics
and paint snapshot.

- **No signature work.** Every phase records zero content-signature visits
  and at most 26 executed measurements (17 per resize).
- **Miss classes.** Resize misses are constraint changes (15) plus a few
  multi-input changes (2). The text-scale phase is dominated by multi-input
  misses (17), as expected.
- **Capacity replay.** Capacity 1 reproduces the runtime exactly in every
  phase. Capacity 2 rescues 10 of 17 misses only when returning to a width
  seen before (720 after 480); capacity 8 rescues 15 of 17 on both revisits.
  No other phase has any rescues. This confirms the synthetic settings
  fixture's pattern on the real consumer. Each resize costs only 0.16–0.29 ms
  in total, so the rescuable share is well under 0.15 ms.
- **Parity.** Retained and fresh snapshots matched in every run.

Consumer before/after, as 7 interleaved fresh-process rounds per A/B, median
across processes of each process's p50 (µs):

| Phase | Lock `437203a5` | Pre-copy `b69c2b0b` | Master `5c4a683e` | Master + fix |
| --- | ---: | ---: | ---: | ---: |
| Initial 900×650 | 430.0 | 429.9 | 417.9–433.2 | 432.0 |
| Unchanged rebuild | 20.2 | 17.2 | 14.8–15.4 | 15.4 |
| Resize 720 | 286.5 | 290.2 | 285.2–295.3 | 289.5 |
| Resize 480 | 209.7 | 209.5 | 205.5–213.5 | 211.9 |
| Text scale 1.25 | 387.0 | 395.5 | 381.9–397.2 | 393.9 |
| Category switch | 386.0 | 392.3 | 372.5–391.0 | 388.9 |

The lock predates #267 and all Phase 2 work. The master column shows the range
across its three A/Bs; each A/B is only comparable within itself. Unchanged
rebuilds are 27% faster than the lock, and the #260 pending-copy elimination
alone accounts for 13.5% of that (pre-copy vs master). Measurement-bound
interactions move by 1–3%, consistent with this surface doing no signature
work. Scratchpad's dogfood scenes' single-process p95 varied by up to ±18%
between two builds whose warm-rebuild code path is identical, so they are not
used as a performance claim here.

Scratchpad's full suite (`go run ./cmd/alicorn-dev test`) passes all 262
frontend tests against the lock, against master, and against master + fix.
The three failures recorded for #260 came from a separate Scratchpad branch
(`codex/scratchpad-expressiveness-stress-test`), not from `main`.

### Correctness regression found by the guards

The new text-scale guard compares the retained runtime with a fresh runtime.
On the row-heavy depth-32 composition at width 520 with overflowing wrapped
text, a text-scale change left the text field at its pre-scale height
(3,911.1 against 4,667.2 fresh). A further root description did not correct
it; only an unrelated width change did. Bisection between the Scratchpad lock
and master identifies
[`b0624f0a`](https://github.com/Carnival-Science/Alicorn/commit/b0624f0a) (fix(layout): compose nested fit-content heights) as
the first bad commit. Before it, nested fit-content heights did not compose,
so the scenario never clamped. The #260 pending-copy change is not involved:
the divergence is identical before and after `5c4a683e`.

Cause: the text-scale change marks the field's measurement dirty but not its
layout. The retained measurement queue drains ancestors first. Measuring the
clamped ancestors re-measures the field inside their content walk, so they
see the larger content but still clamp to the same size. When the queue
reaches the field it is no longer dirty and was skipped, along with the
parent-placement invalidation that a changed result normally raises. Since
no ancestor size changed, nothing re-placed the field.

Fix: `Measure_Queue_Entry` records the node's retained size when queued. A
queued node that was already re-measured by an ancestor in the same drain now
compares that size with its current result and applies the same placement
invalidation as the ordinary path. Unchanged nodes cost one size comparison.
The clamped text-scale change now costs 595 executions instead of 66, because
the clamped layout is actually redone. All other guarded counts, the
Scratchpad request trace and the Scratchpad timings are unchanged (±2%).

### Dispositions

| Candidate | Decision | Evidence |
| --- | --- | --- |
| 2A diagnosis (traces, replay, slopes, transitions, consumer trace) | **Complete** | Tables above and in Phase 2A. |
| 2B pass-local or aggregate signature reuse | **NO-GO** | The real consumer does no signature work. The synthetic hotspot is dominated by executions with distinct keys, and the earlier bottom-up prototype was slower. |
| 2C bounded multi-entry measurement cache | **NO-GO** | Real Scratchpad confirms the capacity-2 width-revisit pattern (10 of 17 misses), but the whole resize is 0.16–0.29 ms. The memory, lifetime and invalidation cost is not justified. |
| Algorithmic fix for deep clamped re-measurement (≈depth²) | **DEFER** | Real hazard at depth ≥ 32 with overflowing wrapped text (depth 64: ~2.1k executions, 13–18 ms). Not observed in the representative consumer. Guarded by ceilings; reopen when a consumer reaches it. |
| Stale clamped placement after a measurement-only change | **GO (fixed)** | Regression from `b0624f0a`, fixed with fresh-runtime parity and a guard. |
| Real-consumer acceptance (2D) | **Met for Settings** | 262 of 262 Scratchpad tests pass, zero parity failures, unchanged rebuilds 27% faster than the lock, interactions 0.16–0.43 ms p50 and below 0.9 ms p95, far inside #229's 4–5 ms CPU frame-build target. |

## Acceptance matrix

| Case | Guard |
| --- | --- |
| Shallow fixed controls + settled idle | Zero signature visits for fixed-height controls; zero settled measurement and signature work. |
| Wide fit-content tree | 256/512/1,024 children with a per-doubling ceiling and a flat-child recursion check. The 4k breadth sweep is in the slope capture. |
| Alternating and row-heavy depth 16/32 initial | Executed-measurement ceilings and a 4× depth-doubling ceiling on signature and scope work. |
| Row-heavy depth-32 clamped resize | `test_phase2_clamped_row_resize_work_stays_within_measured_ceiling`: ≤600 executions (564 measured), plus signature, child and scope ceilings, settle and fresh parity. |
| Threshold oscillation 520/720 ×7 | `test_phase2_threshold_oscillation_work_does_not_accumulate`: no repeated crossing exceeds its first crossing; fresh parity. |
| Wrapped text edit, alternating depth 32 | `test_phase2_wrapped_text_edit_work_stays_within_measured_ceiling`: ≤40 executions (37 measured) and signature ceilings; fresh parity. |
| Text-scale change at fixed extent | `test_phase2_text_scale_change_at_fixed_extent_stays_within_measured_ceiling`: wide and clamped ceilings, settle and fresh parity. Also guards the stale-placement fix. |
| Structural churn (reorder, insert, remove) | `test_phase2_structural_churn_work_stays_local`: ≤4 executions and child-scan ceilings for a 256-child keyed list; fresh parity. |
| Floor threshold and nested text edit | Existing fresh-runtime oracle tests. |
| Ordered request trace and capacity replay | Synthetic fixtures (Phase 2A) and the real Scratchpad Settings surface (this section). |

Ceilings carry about 5% headroom over today's measured work. They freeze
current behavior so that a regression fails; they are not optimization
targets. Timing stays in controlled benchmark runs.

## Remaining research questions

1. Deep clamped composition: executions grow with depth² once wrapped content
   overflows a clamped fit-content chain. Revisit only when a consumer reaches
   this regime; any change must keep the guards' fresh-runtime parity.
2. The real-consumer gate covers the Settings surface and Scratchpad's dogfood
   scenes. An editor typing, scroll and resize trace and an audio-tool-shaped
   workload remain open under #265's overall acceptance.
3. Independent ordinary-path follow-ups from the #260 profile: identity
   generation (#283) and semantic-sync locality (#284).

## Validation and status

- `./tools/test.sh` (Odin `dev-2026-11`): all packages pass, including 630
  runtime tests (625 plus the five Phase 2 guards), the native SDL menu-rebind
  contract, and the host contracts.
- `odin test runtime` with Odin `dev-2026-12-nightly`: 630 pass, with and
  without `-define:ALICORN_MEASURE_REQUEST_TRACE=true`.
- Scratchpad `main` full suite: 262 of 262 frontend tests pass against the
  lock, master, and master + fix.
- Not run here: the native Windows/Metal A/B.

Phase 2 is complete with the dispositions above. #265 stays open for its
remaining overall acceptance (editor and audio-tool traces).
