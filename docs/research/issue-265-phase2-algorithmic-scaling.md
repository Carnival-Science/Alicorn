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

## Remaining research questions

1. Profile a real Scratchpad settings surface and compare its request trace
   with the synthetic settings fixture before considering a bounded capacity-2
   prototype. Validate a candidate dynamically against fresh runtimes and
   measure its per-entry memory, lookup cost, and end-to-end latency.
2. Revisit aggregate signatures only if a Scratchpad or other consumer
   attributes material time to recursive signature work. Any candidate must
   preserve fresh-Runtime results across edits, constraints, dependency
   generations, and correction passes, and improve end-to-end latency rather
   than only visit counts.

## Deferred acceptance matrix

The implemented subset is intentionally small and deterministic. Keep larger
size sweeps and timing percentiles in controlled performance runs. These rows
still need dedicated work-count assertions before broader coverage is claimed:

| Case | Sequence and guard |
| --- | --- |
| Shallow fixed controls + settled idle | Implemented: zero signature visits for fixed-height controls; zero settled measurement/signature work. |
| Wide fit-content tree | Implemented: 256/512/1,024 children with a per-doubling ceiling and a flat-child recursion check. A 4k timing sweep remains deferred. |
| Alternating depth 16/32 | Implemented for initial measurement counts and signature/scope work. Separate edit/resize work-count ceilings are not frozen. |
| Row-heavy depth-32 clamped resize | Measured and traced: 564 executions, 13,090 signature-node visits, and 52,463 scope checks; capacities 2–8 rescue zero misses on the captured resize. No CI timing threshold is set. |
| Ordered request trace and capacity replay | Complete for the depth-32 resize, depth curve, threshold oscillation, and enlarged-text settings fixture. Fixed-sequence replay only; no production cache. |
| Floor-threshold and nested text edit | Existing fresh-runtime oracle tests cover floor reuse and retained edits; no independent visit-count guard yet. |
| Text-scale/font dependency change at fixed extent | No new Phase 2 guard added. Existing measure-key tests remain authoritative. |
| Structural churn/reorder/retire | No new Phase 2 guard added. Existing reconciliation and layout tests remain authoritative. |

The local measurements justify the implemented bounded work ceilings but do
not make the full matrix a per-commit timing gate. The real Scratchpad consumer
gate remains open until measured. [Issue #265 acceptance and guard
requirements](https://github.com/Carnival-Science/Alicorn/issues/265).

## Validation and status

- `odin test runtime`: 603 tests passed. The existing 215-byte leak warning in
  `test_invalidation_frontier_captures_region_and_changed_outputs` remains.
- `odin test runtime -define:ALICORN_MEASURE_REQUEST_TRACE=true`: 603 tests
  passed with diagnostic instrumentation enabled.
- Optimized normal and trace benchmark builds passed. The 15-sample timing
  workload and separate trace run completed; capacity-1 replay matched Runtime
  results across captured phases.
- The Phase 2 cache candidate was removed; the committed Runtime retains the
  recursive signature implementation.
- The full `./tools/check.sh` foundation suite and native Windows/Metal A/B
  were not run in this environment.

#265 remains open for the real Scratchpad A/B. Phase 2A does not justify a
production measurement cache; the synthetic settings opportunity is a reason
to profile the actual consumer before revisiting that decision.
