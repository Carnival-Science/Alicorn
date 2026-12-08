# Issue #260 profiling — December Odin, macOS arm64

> Scratchpad-scene figures here predate its 2026-12-07 repair and measured a
> [collapsed editor and tree](scratchpad-scene-repair-dec-2026-macos-arm64.md).

## Decision

**GO for measured #260 work.** The current ordinary description path has
material CPU cost, and the retained-memory profile identifies a large,
specific target: the `Pending_Item` buffer retains one 1,384-byte record for
each emitted node. This supports a bounded storage pilot after the #265 Phase
2 gate is complete or has a documented NO-GO. It does not justify an immediate
storage rewrite: the current #260 priority note explicitly sequences the pilot
after #265, and the baseline must be refreshed after that work.

No runtime implementation or public API was changed for this profile. The
changes here add diagnostic output and keep its captures. The November versus
December compiler comparison is not repeated.

## Source and environment

- Alicorn baseline: `00d39e9c6fb1cd8b6042291f65daf0a51061959d` (`master`).
- Runtime source matches the December rebaseline source `58bdfa085a569dee76d6620e06561bc54491c1b4`; `git diff` across `runtime/` is empty.
- Odin: `dev-2026-12-nightly:709b1cf` (`709b1cf510c95f4890976aae2f57e06e2efde230`).
- Host: Apple Silicon arm64 macOS.
- Benchmark build: `-o:speed`, headless CPU; no GPU presentation.

The timing run uses 24 samples per mode/size/scenario in one fresh process per
scenario. `p99` therefore represents the slowest of 24 samples. The 3,000-row
fixture retains 18,004 nodes. The authoring modes render equivalent output but
use different invalidation strategies: global root, one keyed region per row,
and the app-owned shell/label/action region path.

## Description and reconciliation cost

At 18,004 nodes, a single changed label in the global-root mode re-emits the
whole tree. The two keyed modes limit work to the affected row/subregions.

| Scenario / mode | Description p50 | End-frame p50 | Total p50 / p95 / p99 | Emitted / exact-reused |
| --- | ---: | ---: | ---: | ---: |
| One label — root | 9.55 ms | 8.97 ms | 18.67 / 25.25 / 25.59 ms | 18,004 / 18,003 |
| One label — region | 2.63 ms | 3.10 ms | 5.93 / 7.98 / 8.43 ms | 3,009 / 3,008 |
| One label — app | 2.71 ms | 3.30 ms | 6.24 / 7.88 / 8.27 ms | 3,008 / 3,007 |
| Identical write — root | 9.88 ms | 8.60 ms | 18.69 / 27.98 / 34.61 ms | 18,004 / 18,004 |
| Identical write — region | 0 | 0 | 0 / 0.003 / 0.003 ms | 0 / 0 |
| Identical write — app | 0 | 0 | 0 / 0.001 / 0.001 ms | 0 / 0 |

For the root no-op, measurement, layout, paint, and composition all report zero
work, while reconcile visits all 18,004 entries and exact-matches every one.
The description/reconcile round still costs 18.69 ms p50. The root mode made
five persistent allocation calls with a 2,085-byte live delta. Region and app
modes did not build a frame at all for the identical write.

Initial 3,000-row mount has similar p50 totals across the three equivalent
authoring modes: 134.01 ms root, 136.93 ms region, and 135.77 ms app. The root
p95/p99 were 214.51/221.20 ms, region 200.98/207.03 ms, and app
314.45/587.96 ms. The high tail, especially for app mode, is noisy and is not a
stable comparative claim.

The existing December 10k-node capture is consistent with this result: the
unchanged root emits and reuses 10,001 descriptions, takes about 6.4 ms in
description and 3.2 ms in end-frame processing, and performs no measurement,
layout, or paint work. That raw capture is a six-sample repeatability check, not
a source A/B.

## Record and memory profile

The December compiler reports these inline record sizes on this target:

| Record | Size | Fields | Role |
| --- | ---: | ---: | --- |
| `Description` | 736 B | 95 | Application-authored values for one described node |
| `Pending_Item` | 1,384 B | 13 | Description plus semantic/style/accessibility and optional layout metadata |
| `Node` | 2,048 B | 168 | Retained node state; currently exactly at its 2,048-byte tripwire |

`Pending_Item` embeds the complete 736-byte `Description` and another 648 bytes
of metadata. On initial mount, `pending` contains all 18,004 entries after
settling and has capacity 32,768, so its retained buffer requests 45,350,912
bytes. This is not just transient append traffic: the populated pending slice
and its full capacity remain in the runtime snapshot.

The 3,000-row root-mode memory snapshot records 163,051,096 bytes of persistent
requested memory added by the mounted tree (163,254,916 bytes total live after
the runtime/font/theme setup). The largest directly attributed categories are:

| Retained category | Requested bytes |
| --- | ---: |
| Fixed `Node` records | 36,872,192 |
| `Pending_Item` buffer capacity | 45,350,912 |
| Dynamic arrays owned by nodes | 35,945,472 |
| Node-owned string contents by length | 2,862,505 |
| Other tracked runtime allocations (residual) | 42,223,835 |

Node-owned dynamic arrays include 16.71 MB of text glyph/line products and
18.44 MB of node-local paint commands in this fixture. The `other` category is
not fully attributed; it includes runtime maps and other retained products.
Array bytes use capacity times element size, and strings use content length.
These are requested live bytes from Alicorn's allocator, not allocator
overhead, OS RSS, font/driver residency, or GPU memory. Cumulative allocation
traffic is not substituted for live memory.

The record inventory also shows 456 inline bytes per `Node` for `Text_Run`,
`composition_run`, and `Text_Composition`, plus four 40-byte GPU-surface array
descriptors on every node. Their dynamic payload capacity is zero in this
fixture. These are cold-storage candidates to measure, not changes to make
without a prototype.

## Scratchpad consumer check

The local Scratchpad headless dogfood harness ran its four actual UI scenes
against the current Alicorn candidate: Settings/Appearance, Settings/Editor,
document status, and the start screen with recent workspaces. Each performs 32
warm root-invalidated rebuilds and eight idle checks.

| Scene | Persistent live delta | Allocation calls | Layout visits | Local p95 |
| --- | ---: | ---: | ---: | ---: |
| Settings / Appearance | 14 B | 160 | 0 | 113.0 µs |
| Settings / Editor | 14 B | 160 | 0 | 128.0 µs |
| Document status | 14 B | 416 | 0 | 91.7 µs |
| Start / recent workspaces | 14 B | 160 | 0 | 49.8 µs |

Those scenes ran, but the full Scratchpad frontend test suite ended with 3
failures among 262 tests: Settings scroll/focus behavior, Settings fit and
wrapped-text geometry, and a Workbench/editor warm-palette inspector assertion.
The Alicorn changes in this profile do not touch runtime behavior; these are
consumer compatibility failures to resolve or baseline separately before
using the suite as a green acceptance gate. The dogfood scenes are small; this
is not an editor typing, scrolling, or resize trace.

The prescribed Alicorn `tools/test.sh` run, with its Clang module cache moved
to `/private/tmp`, passed the AccessKit ABI check, foundation tests, all 626
runtime tests, and the component test packages. It stopped at the final native
SDL menu-rebind contract because SDL reported that the video driver added no
displays. The full script therefore did not finish its later restoration
checks.

## Limitations and next step

- Runtime requested-live bytes and retained array capacity are measured. OS
  process RSS was unavailable: `/usr/bin/time -l` failed on a restricted
  `kern.clockrate` query, and `ps` process inspection is denied by the sandbox.
- The 3,000-row issue190 fixture is synthetic. Scratchpad's existing ordinary
  path capture is Scratchpad-shaped, while the headless app dogfood above only
  covers small real UI scenes.
- The timing capture has 24 within-process samples, not repeated fresh-process
  distributions. Initial-mount tails are noisy.
- Allocation call counts are captured; `Runtime_Allocation_Stats` does not
  provide cumulative allocated bytes by call site. Per-call-site byte
  attribution and process RSS remain outstanding.
- Record sizes, emitted/reused-node counts, and stage timings are measured, but
  machine bytes actually initialized, copied, and read by the compiler are not
  yet counted separately. The 736-byte `Description` and 1,384-byte
  `Pending_Item` sizes are object-representation bounds, not a claim that each
  field byte is touched on every path.
- No compact-storage or description-path implementation was tested, so there
  is no speedup or memory reduction claim.

After #265 Phase 2 completes or is documented NO-GO, refresh this baseline and
run a bounded `Pending_Item`/cold-state pilot separately from any
description-path optimization. Preserve exact retained/fresh parity and
compare p50/p95/p99, node and pending capacity, live requested bytes, and
consumer behavior before keeping either change.

## Follow-up: pending-copy elimination

This change only affects the description path, not storage. It removes value
copies of `Pending_Item` and `Description` and changes no record layout or
public API:

- Every `for item in rt.pending` loop now iterates by reference (`for &item`),
  and reconciliation aliases `d := &item.description` instead of copying
  736 bytes per item. None of these loops appends to `rt.pending`, so the
  reference cannot be invalidated by growth.
- `emit` and `emit_key` reserve the pending slot with `append_nothing` and
  fill the `Description`, semantic defaults, and accessibility fields in place,
  instead of building a local `Description` and appending a composed
  1,384-byte `Pending_Item`.

The interleaved A/B used five rounds of fresh processes per binary, 24 samples
each, at 3,000 rows (18,004 nodes), with `-o:speed` and Odin `dev-2026-11` on
Apple Silicon. Medians are taken across processes of each process's p50:

| Scenario / mode | Before | After | Change |
| --- | ---: | ---: | ---: |
| Identical write — root | 14.79 ms | 13.37 ms | −9.6% |
| One label — root | 14.73 ms | 13.14 ms | −10.8% |
| One label — region | 4.48 ms | 4.03 ms | −10.0% |
| One label — app | 4.64 ms | 4.11 ms | −11.4% |

All 90 correctness and idle checks passed. Absolute times differ from the tables
above because the compiler differs; compare only within this A/B.

Copying is therefore a real but minor share of the ordinary path. A sampling
profile of a loop of 1,500 identical root writes (self time, after this change)
attributes 34% to `emit_key` (identity hashing, `seen` insertion, and
description construction are inlined there), 15% to `reconcile`, 14% to
`semantic_sync_node` plus `semantic_node_set` for nodes that already passed
the exact reuse gate, 7.5% to `string_eq`, and about 9% to memset/memmove.
`hash_string` mixes one byte per multiply over the source file path, component,
and key on every emit; its share is not yet isolated. A faster hash changes
identity values and needs its own collision and stability review. These hot
spots, not hot/cold node storage, are the next candidates for the ordinary
path.

## Refresh after #265 Phase 2, #283 and #284 (2026-12-03)

This refresh re-measures the original #260 source (`00d39e9c`) and current
master (`b2a61e98`) side by side: same compiler (`dev-2026-12-nightly:709b1cf`),
`-o:speed`, equal-length clone paths, and master's copy of the #190 benchmark
for both. The machine was busier than during the original profile, so compare
within this section only. Master includes:

- the #260 pending-copy elimination;
- the #265 clamped-placement fix and guards;
- the #283 source-hash memo and compact identity records;
- the #284 semantic reuse fast path.

### CPU at 18,004 nodes

Medians of 6 interleaved fresh processes, alternating order:

| Scenario / mode | Description | End of frame | Total p50 | Change | Total p95 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Identical write — root | 8.82 → 3.08 ms | 7.61 → 6.89 ms | 16.56 → 10.11 ms | −38.9% | 21.13 → 13.45 ms |
| One label — root | 8.90 → 3.09 ms | 7.64 → 7.07 ms | 16.76 → 10.38 ms | −38.1% | 19.79 → 12.14 ms |
| One label — region | 2.32 → 1.31 ms | 2.67 → 2.12 ms | 4.98 → 3.44 ms | −31.1% | 6.25 → 4.75 ms |
| One label — app | 2.36 → 1.41 ms | 2.89 → 2.19 ms | 5.18 → 3.59 ms | −30.7% | 7.56 → 4.61 ms |
| Initial mount — root / region / app | 15.1 → 9.6 ms | 94–98 → 94–96 ms | 109–113 → 105–106 ms | −4 to −7% | noisy (+10%) |

All 108 correctness and idle checks passed. Work counters for the identical
root write are unchanged: 18,004 emitted and reused, no measurement, layout or
paint, 5 allocation calls, and a 2,085-byte live delta.

### Scratchpad

Scratchpad `main`, Settings sequence and dogfood scenes, 6 rounds:

| Phase | #260 source | Master | Change |
| --- | ---: | ---: | ---: |
| Settings unchanged rebuild | 17.3 µs | 8.7 µs | −49.8% |
| Dogfood (4 scenes) | 15.4–39.3 µs | 8.5–23.0 µs | −41 to −47% |
| Settings resize / text scale / category | 162–393 µs | 150–382 µs | −3 to −7% |

All 12 runs report zero parity failures.

### Retained memory (3,000-row root mount)

| Category | #260 source | Master |
| --- | ---: | ---: |
| Persistent live bytes | 163,956,994 | 158,206,930 (−5.75 MB) |
| `Pending_Item` buffer (18,004 of 32,768 capacity) | 45,350,912 | 45,350,912 |
| Fixed `Node` records | 36,872,192 | 36,872,192 |
| Node-owned dynamic arrays (text 16.7 MB, paint 18.4 MB) | 35,945,472 | 35,945,472 |
| Node-owned strings | 3,564,583 | 3,564,583 |
| Other tracked allocations | 42,223,835 | 36,473,771 (−5.75 MB) |

The reduction comes from the per-pass identity map (#283: 168-byte
declarations replaced by a 16-byte first-node record). Record sizes are
unchanged: `Description` 736 bytes, `Pending_Item` 1,384 bytes, and `Node`
2,048 bytes (169 fields, including the #284 flag in existing padding).

### What remains

Unchanged-root self time on master (2,000-frame loop, 18,004 nodes):

| Symbol | Self |
| --- | ---: |
| `reconcile` (reuse-gate field comparison, per-node map lookups) | 30.9% |
| `emit_key` (description construction, remaining identity work) | 13.4% |
| `string_eq` (label/text comparisons) | 9.6% |
| `layout_node_finalized_geometry` | 7.0% |
| `delete_key` on `computed_styles` / `region_appearance_revisions` for reused nodes | 6.4% / 1.4% |
| memmove / memset | 5.1% / 3.4% |
| semantic entity / semantic surface map reads | 3.4% / 1.7% |

### Decisions for storage work

- **CPU:** no evidence that node-record size or header locality dominates.
  The remaining unchanged-path cost is map operations (including deletes of
  keys that are usually absent), field comparisons and description
  construction. A hot/cold `Node` split is **not justified on CPU grounds**
  by this evidence.
- **Pending-buffer compaction:** **GO for a bounded memory pilot.** The
  buffer is the largest single retained category (45.35 MB, 29% of the
  158 MB tree) and holds its full capacity after the frame settles. A pilot
  should measure retained bytes, allocation traffic and CPU parity, for
  example by right-sizing retained capacity or moving the 648 bytes of
  non-`Description` metadata out of line. There is no CPU target.
- **Typed cold `Node` storage:** **DEFER** until after the pending pilot. The
  fixed records hold 36.9 MB, including 456 inline bytes of text-composition
  state and four GPU-surface array headers per node with zero payload in this
  fixture. That is a memory candidate of roughly a few MB at 18k nodes with
  no measured CPU benefit.
- **Next CPU candidate (not storage):** avoidable per-node map deletes for
  absent keys (about 8% of unchanged-root self time). This is a small,
  equivalence-checkable change, worth trying before any storage pilot.

No broad storage rewrite is warranted by this baseline.

## Raw captures

- [Initial mount, 24 samples](raw/issue260-dec2026-initial-mount-macos-arm64.txt)
- [One label change, 24 samples](raw/issue260-dec2026-one-label-change-macos-arm64.txt)
- [Identical write, 24 samples](raw/issue260-dec2026-identical-write-macos-arm64.txt)
- [Initial-mount memory categories](raw/issue260-dec2026-storage-profile-macos-arm64.txt)
- [Description, pending-item, and node field offsets](raw/issue260-record-layout-dec2026-macos-arm64.txt)
- [Scratchpad dogfood metrics and consumer-suite outcome](raw/issue260-scratchpad-dogfood-dec2026-macos-arm64.txt)
- [Pending-copy elimination A/B, 5 fresh processes per binary](raw/issue260-dec2026-pending-copy-ab-macos-arm64.txt)
- [Refresh after #265 Phase 2, #283 and #284: full runs, interleaved A/B, storage, record layout, Scratchpad and profile](raw/issue260-dec2026-refresh-after-283-284-macos-arm64.txt)

The raw files contain the complete p50/p95/p99 timings, deterministic work
counters, and correctness/idle results for every mode and size.
