# Issue #265 Phase 2 — signature cost and algorithmic guards

Phase 2 investigation for [issue #265](https://github.com/Carnival-Science/Alicorn/issues/265), based on master `2d4c2940`. Phase 1's corrected timing comparison and application workloads remain in [issue-265-ordinary-path.md](issue-265-ordinary-path.md). This report records local signature-work baselines, an evaluated bottom-up cache experiment, and the algorithmic guards retained in code.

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
depth-32 clamped resize counts. A 4k width sweep, ordered per-node request
trace/replay, broader typography/font/structure mutation matrix, and a real
Scratchpad A/B were not completed in this pass; they are not implied by these
deterministic guards.

## Remaining research questions

1. Capture the full ordered per-node measure-request trace if future profiling
   needs to distinguish constraint alternation from signature hashing.
   Aggregate work counters do not reveal distinct-key reuse distance or
   repeated equivalent misses.
2. Do not add a multi-entry cache unless such a trace demonstrates
   repeat-equivalent misses. If that evidence appears, replay exact cache/floor
   rules first and price per-entry memory, lookup, and eviction.
3. Revisit aggregate signatures only if a Scratchpad or other consumer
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
| Row-heavy depth-32 clamped resize | Measured in the controlled benchmark: 564 executions and 13,090 signature-node visits on the local M1 run. No CI timing threshold is set. |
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
- `odin build benchmarks/layout_composition -collection:alicorn=. -o:speed`
  and its 15-sample depth/wide workloads passed.
- The Phase 2 cache candidate was removed; the committed Runtime retains the
  recursive signature implementation.
- The full `./tools/check.sh` foundation suite and native Windows/Metal A/B
  were not run in this environment.

#265 remains open for the real Scratchpad A/B and, if that workload points to
signatures, the deferred ordered-request trace and a better-evidenced cache
experiment.
