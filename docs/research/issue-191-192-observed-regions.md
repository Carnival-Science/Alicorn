# Observed-value and receipt invalidation, and keyed selection frontiers (#189, #191, #192)

Date: 2026-12-09. Status: **research record. #191 returns NO-GO for a runtime
or public API; #192 returns NO-GO for a keyed-invalidation primitive and GO for
an application recipe.** Explicit regions stay the preferred model. The
prototype is a userland package with a fresh-runtime test oracle; it adds no
runtime API and no runtime behavior.

Raw capture:
[`raw/issue-191-192-observed-regions-darwin-arm64.txt`](../benchmarks/raw/issue-191-192-observed-regions-darwin-arm64.txt).
Fixture, tests and prototype:
[`tests/fixtures/observed_regions/`](../../tests/fixtures/observed_regions/).
Runner:
[`benchmarks/diagnostics/issue191_observed_regions.odin`](../../benchmarks/diagnostics/issue191_observed_regions.odin).
Baseline this extends:
[#190 sparse-update report](../benchmarks/issue190-sparse-updates-windows-2026-11-21.md).

## Verdicts

| Question | Verdict | One-line reason |
| --- | --- | --- |
| #191 observed reads (`get`/`set`) and typed change receipts | **NO-GO** as a public API | No description work saved; the dominant stale-output mistakes survive; about 80x the per-row metadata of a revision; mount cost rises. |
| #192 keyed `old key + new key` frontier as a runtime primitive | **NO-GO** | The two-key frontier is already one `invalidate_region` per key in application code; the O(live rows) description loop is the floor and a primitive cannot remove it. |
| #192 recipe: advance two revisions, virtualize large lists | **GO** | Documented in [recipes](../recipes.md#selection-without-waking-every-row). |
| Nested-region ancestor invalidation | **Documented** | The one bookkeeping trap the ledger removed is real and silent; it is now in the reference. |

The parent #189 asks whether application-to-description precision can improve
without giving up "direct to write, retained to run". For #191 and #192 the
measured answer is: the existing explicit regions already deliver the locality;
what an optional ledger adds is a second place to be wrong.

## What was built

One keyed-row application (the #190 shape: label, button, selection, width)
described through six bookkeeping strategies that must produce identical output:

| Mode | How the application keeps the runtime informed |
| --- | --- |
| `root` | `invalidate_root` for every change. |
| `region` | One keyed region per row, one application-owned revision. |
| `hand` | Shell, label and action regions, three revisions per row, plus the manual ancestor clear a nested change needs (the #190 "app" mode). |
| `receipts` | The same three regions through a ledger. The application keeps plain values, `declare`s what a region consumed, and `publish`es a receipt after a mutation. |
| `observed` | The same regions through the ledger with `Observed(T)`: `get` declares, `set` filters equal writes and publishes. |
| `broadcast` | `observed`, but row selection is one shared `Observed(i64)` that every row reads (the #192 fan-out). |

The ledger is [`ledger.odin`](../../tests/fixtures/observed_regions/ledger.odin),
about 350 non-comment lines. It owns region revisions, a `Value_ID -> region`
edge map, and a commit step that diffs a region's reads atomically. It calls only
`region_begin`, `region_end`, `invalidate_region` and `invalidate_root`.

Every scenario's final state is compared with a **fresh runtime** (same mode,
comparable identities) and with the bookkeeping-free `root` mode (identity
removed), over the semantic snapshot, resolved paint and label text geometry.
This is the #106 idea expressed through public queries; it is not #106's
runtime-private test. All 129 measured (mode, size, scenario) cells matched
(`oracle=true`) and returned to idle (`idle=true`, 200 polls with zero
descriptions).

## Method and pins

| Pin | Value |
| --- | --- |
| Machine | Apple M1 MacBook, Darwin 27.2.0 arm64 |
| Compiler | Odin `dev-2026-11:9a6991685` (the repository docs pin `dev-2026-12`; this machine has `dev-2026-11`) |
| Base revision | `6d1bc8bd`; the fixture was uncommitted when the capture ran (comment-only edits followed) |
| Build | `-o:speed -collection:alicorn=.` |
| Viewport | 1280 x 900 logical, one registered theme |
| Samples | 12 fresh runtimes per (mode, size, scenario); sizes 100, 1,000, 3,000 live rows; 100,000-row virtual leg |

Wall values are p50 milliseconds. p95 values in the raw file contain scheduler
outliers on this laptop (single samples of 10 to 150 ms); compare p50 and the
exact stage counters. Windows and Linux were not run.

## Results

### One mutation, p50 ms (stage counters are exact)

| Scenario | n | root | region | hand | receipts | observed | broadcast |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| one label change | 1,000 | 3.06 | 0.96 | 0.97 | 1.06 | 1.24 | 1.27 |
| | 3,000 | 9.94 | 3.73 | 5.21 | 5.03 | 4.70 | 5.20 |
| two-row selection | 1,000 | 3.22 | 0.86 | 0.88 | 1.15 | 1.05 | **5.28** |
| | 3,000 | 10.10 | 3.73 | 3.66 | 4.58 | 4.30 | **18.73** |
| one-row width | 1,000 | 3.30 | 1.34 | 1.45 | 1.38 | 1.31 | 1.34 |
| | 3,000 | 11.78 | 4.55 | 4.74 | 5.24 | 5.14 | 5.27 |
| reorder + insert + remove | 3,000 | 42.84 | 31.33 | 31.00 | 31.92 | 32.25 | 42.43 |
| initial mount | 1,000 | 35.8 | 38.4 | 34.3 | 36.0 | 39.0 | 39.9 |
| | 3,000 | 121.6 | 124.9 | 126.3 | 140.9 | 139.1 | 137.2 |

Descriptions emitted for the selection at 3,000 rows: root 18,003; region 3,013;
hand 3,011; receipts and observed 3,011; broadcast 15,003. An identical-value
write costs 0.0004 to 0.0005 ms in every filtering mode (`root` has no filter and
re-describes: 3.84 ms at 1,000 rows).

What this says:

- **The ledger saves no description work over explicit regions.** Emits match
  `hand` to within a handful of nodes. It only removes the author's revision
  edges.
- **Incremental frames are indistinguishable from `hand`** (label change at
  3,000 rows: 5.21 / 5.03 / 4.70 ms). Selection with receipts is 0.9 ms slower
  than `hand` at 3,000 rows (4.58 vs 3.66). The cause was not profiled; the
  likely candidate is the root pass re-committing 3,001 sorted width edges, but
  that is a hypothesis.
- **Mount costs more** at 3,000 rows: 137 to 141 ms against 125 to 126 ms for
  `region` and `hand` (about +10%). At 1,000 rows every mode is inside the
  run-to-run spread (34 to 40 ms).
- **Broadcast is worse than invalidating the root.** One shared selected value
  read by every row invalidates 2n regions: 18.7 ms against 10.1 ms for
  `invalidate_root` at 3,000 rows, with 3.2 ms spent in the invalidation call
  alone. This is the shape #192 warns about, measured.
- Regions help `root` by 2.5x to 3.7x for a localized change at both sizes, as in
  #190, and structural churn is dominated by layout, which no bookkeeping
  strategy changes.

### Metadata and ledger cost

| | Cost |
| --- | --- |
| `hand` revisions | 3 x 8 B per live row (24 B) |
| ledger, 3 regions per row | about 1.9 to 2.0 KB per live row (1.86 MB at 1,000 rows, 6.06 MB at 3,000); about 440 to 505 B per subscription; about 17,000 allocations per 1,000 rows |
| edges | 4n + 1 for `observed`: three per row plus one root edge per row for the width read, plus the structure value |

### Virtual list: 100,000 logical rows, about 21 realized

| | select a realized row | select between unrealized rows | scroll one page and back | metadata |
| --- | --- | --- | --- | --- |
| root | 0.042 ms, 87 emits | 0.033 ms, 87 emits | 0.75 ms | 0 B |
| hand | 0.027 ms, 30 emits | 0.000 ms, 0 emits | 0.77 ms | **800,000 B** (8 B x logical rows) |
| receipts | 0.027 ms, 30 emits | 0.000 ms, 0 emits | 0.81 ms | **16,695 B** (21 realized regions) |

This is the one place receipts are better: metadata follows realized rows, not
logical rows, and a key that is not realized is a silent no-op (`hand` must
check realization first because `invalidate_region` rejects an unknown key). The
`hand` table can be avoided by other application designs, so this alone does not
justify a runtime facility.

## Authoring cost and stale-output mistakes

Lines tagged `// bk:<mode>` in `app.odin` and `virtual.odin` exist only for one
strategy's bookkeeping; reproduce with
`cat tests/fixtures/observed_regions/{app,virtual}.odin | grep -c "bk:hand"`.

| Tag | Lines | Notes |
| --- | ---: | --- |
| `bk:region` | 13 | one revision field and its bumps |
| `bk:hand` | 26 | three revisions, ancestor clear, realization check in the virtual leg |
| `bk:receipts` | 12 | `declare` and `publish` sites |
| `bk:observed` | 13 | `Observed(T)` fields, `get`, `set` |
| `bk:broadcast` | 3 | the shared read and write |
| `bk:ledger` | 4 | `ledger_init`, `ledger_destroy`, `ledger_begin_root`, `ledger_end_root` |

The ledger modes remove about a third of `hand`'s lines (26 to 16 or 17) and add
none against `region` (13 to 16 or 17). They also add a per-runtime lifecycle, a
begin/end pair around every description, and a wrapper type in the data model.

Seeded mistakes, each run through the oracle
(`test_the_oracle_catches_each_seeded_stale_value_bug`). A stale region raised
**no runtime diagnostic** in any case:

| Mistake | root | region | hand | receipts | observed |
| --- | --- | --- | --- | --- | --- |
| Wrote a value and forgot to invalidate or publish | stale | stale | stale | stale | stale |
| Read the field directly instead of `declare`/`get` | n/a | n/a | n/a | **stale** | **stale** |
| Changed a nested region without clearing its parent | n/a | n/a | **stale** | prevented by the ledger | prevented by the ledger |
| Compared before writing to skip equal writes | none: always re-describes | by hand | by hand | by hand | automatic |
| Region revision went backwards | n/a | by hand (rejected with a diagnostic) | by hand | owned by the ledger | owned by the ledger |

The ledger removes the two mistakes `hand` makes after the first week (ancestor
clear, equal-write filtering) and keeps the two that matter most: an unreported
write and an unobserved read. The second is new in kind. Odin has no private
struct fields, so `Observed.value` stays readable and a direct read compiles,
runs, and shows stale output. The fresh-runtime oracle is required either way.

## The hard cases from #191

| Hard case | Result | Evidence |
| --- | --- | --- |
| Unknown reads stay unknown | Held. A plain field read subscribes to nothing; no memory is intercepted. | Seeded raw read |
| Dynamic dependencies | Held. Reads are collected per description and committed atomically; the retired edge stops invalidating and the new one starts. | `test_conditional_reads_refresh_subscriptions_atomically` |
| Structure-changing inputs | Held with a documented fallback: a read outside every region subscribes the **root**, so its change calls `invalidate_root`. | `root_edges == 101` and the structure scenario |
| A read in `region_begin`'s own arguments (a style) | **Attributed to the enclosing scope.** One width read per row became 1,000 root edges at 1,000 rows; a width change invalidates the root (cheap here, because rows are reused, but it is not a row-local dependency). | `test_dynamic_dependencies_retire_and_dropped_regions_do_not_leak` |
| Identity, lifetime, reuse | Held. Dropped and reordered keyed regions retire with their edges and children; the edge count returns to its pre-change value; a write to a removed row's value reaches no region. | same test |
| Writes during description | Applied immediately but **invalidated after the pass**, with a bounded stabilization counter (4). A non-converging writer is rejected and counted, not spun. | `test_a_write_during_description_is_applied_after_the_pass`, `test_a_writer_that_never_converges_is_rejected_after_a_bounded_number_of_passes` |
| Thread policy | UI-thread only; a foreign thread is counted and rejected, never queued. | `test_a_foreign_thread_publish_is_rejected_not_queued` (simulated by changing the owner id, not a second OS thread) |
| Windows | One value notifies each ledger passed to `set`; revisions are independent per runtime. | `test_a_value_read_by_two_windows_notifies_each_runtime_independently` (two runtimes in one process) |
| Equal writes schedule zero work | Held. | `test_an_equal_write_schedules_no_work_in_every_filtering_mode` |
| Idle | Held. No ledger code runs while idle; all 129 cells polled zero work. | raw capture |

## API sketch (not proposed)

```odin
ledger_init(&ledger, &runtime)                        // one per runtime or window
ledger_begin_root(&ledger)                            // around every description
scope := region_begin(&ledger, ui, "row-7")           // the ledger owns the revision
if !scope.reused {
	title := get(&ledger, &row.title)                  // declare + read
}
region_end(&ledger, ui, scope)
wants_pass := ledger_end_root(&ledger)                // flushes deferred writes

set(&row.title, "new", &ledger_a, &ledger_b)          // equal writes filtered
publish(&ledger, value_id(DOMAIN_STATUS, row.id))     // receipt form, app keeps its value
```

## Adversarial counterexample

The smallest case that defeats the model without any error:

```odin
// Inside the label region. Someone refactors "get(&l, &row.title)" into a helper
// that takes the raw string, or reads row.title.value directly:
emit_label(ui, id, row.title.value)
// Later: set(&row.title, "new", &ledger) publishes, nothing is subscribed,
// the region is reused, and the old title stays on screen.
```

Every strategy has an equivalent (forgetting `row.rev += 1`). The ledger does not
shrink the set of silent mistakes; it relocates one of them from "forgot the
revision" to "bypassed the wrapper", and the second is easier to commit because
the value is readable by design.

## Decisions against the #191 criteria

- **Simpler for an ordinary Odin user?** No. Against `hand` it deletes the
  revision fields and the ancestor clear; against `region` it adds a wrapper
  type, a lifecycle and a begin/end pair.
- **Bounded incremental complexity?** Yes (edge diff per described region), but
  with an observed hazard: the broadcast shape is slower than `invalidate_root`.
- **Measurably reduces mistakes without worsening common workloads?** Partly: it
  removes two. It also raises mount cost and per-row metadata and leaves the
  dominant two mistakes.
- **Reject conditions:** it would become a second state graph for anything an
  application chooses to observe, and `Observed.value` hides stale reads. Both
  are met.

**NO-GO.** Keep explicit regions with application-owned revisions and the
fresh-runtime oracle.

## #192: keyed selection frontiers

- The two-key receipt (`old key + new key`) is expressible app-only: advance the
  two rows' revisions and call `invalidate_region` for each (`region` and `hand`
  modes, 13 to 26 tagged lines). `hand` was the fastest strategy for selection at 3,000
  rows (3.66 ms). A keyed ledger helper cost 0.9 ms more.
- **The floor is O(live rows).** Selection at 3,000 rows still emits 3,011
  descriptions, almost all `region_begin` skips of unchanged rows. Invalidating
  only two keys cannot remove them, because the parent loop that enumerates rows
  runs regardless. Virtualization, not invalidation, bounds that loop: 30 emits
  for a realized selection and 0 for an unrealized one.
- **Bulk clear** (one old key) behaved like a one-key change: 1,007 emits at
  1,000 rows.
- **Hover** was already covered by #190: retained pointer state does not
  describe, so it needs no receipt.
- **Insert, remove and reorder with an active selection** matched a fresh
  runtime in `hand`, `receipts` and `observed`
  (`test_selection_state_survives_insert_remove_reorder_in_the_keyed_modes`).
- **Invalid and unrealized keys**: a removed row's key reaches no region; an
  unrealized virtual key is a no-op for receipts and needs an explicit
  realization check for `hand`.

**GO only if** a small primitive helps at least two real keyed-control scenarios
*and* preserves ownership. No real consumer was tried (Scratchpad, Punks and
Pulse were not exercised) and the synthetic scenarios are all solved without one,
so the condition is not met. **NO-GO for a primitive; GO for the recipe**, which
also records what not to do (broadcast).

## What was not verified

- **No real application.** All numbers are one synthetic keyed-row fixture on one
  M1 Mac, headless and CPU only. No Scratchpad, Punks or Pulse trace, no native
  GPU presentation (#168), and no Windows or Linux capture.
- **No zgui or GPUI comparison.** Cross-framework timing would not be matched
  hardware or scenes (parent guardrail 6).
- **Compiler.** Odin `dev-2026-11`, while the repository pins `dev-2026-12`.
- **Threads are simulated**, not exercised with a second OS thread. Two windows
  are two runtimes in one process, not two native windows.
- **Focus and semantic-reveal behavior** for a selection change in a virtualized
  list was not tested.
- **The root cost behind the receipts selection overhead** was not profiled.
- **Sample size.** Twelve samples per cell; the p95 columns carry scheduler
  outliers and are not a latency claim.
- The fixture was uncommitted when the capture ran; later edits to it were
  comments and tests only.

## Reproduce

```sh
./tools/test.sh                                    # includes the fixture's 13 tests
sh benchmarks/diagnostics/issue191_observed_regions.sh --samples 12
```

Remaining parent work is #194 (multi-command retained paint locality), a
separate runtime paint track coordinated with #168 to #170; this record does not
address it.
