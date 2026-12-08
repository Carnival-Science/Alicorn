# Ordinary-path campaign — cumulative report (December 2026, macOS arm64)

> Scratchpad-scene figures here predate its 2026-12-07 repair and measured a
> [collapsed editor and tree](scratchpad-scene-repair-dec-2026-macos-arm64.md).

This report closes the ordinary-path performance campaign that began with the
[#260 profile](issue260-profiling-dec-2026-macos-arm64.md). It compares the
original #260 source (`00d39e9c`) with the final campaign state, side by
side:

- same compiler (`dev-2026-12-nightly:709b1cf`, the compiler of the original
  profile);
- `-o:speed`, headless CPU;
- equal-length checkout paths and identical benchmark code;
- interleaved fresh processes in alternating order.

Raw capture:
[ordinary-path-campaign-cumulative-dec2026-macos-arm64.txt.gz](raw/ordinary-path-campaign-cumulative-dec2026-macos-arm64.txt.gz).

## What changed

| Issue | Change | Record |
| --- | --- | --- |
| #260 | Pending descriptions filled in place and iterated by reference (no per-node record copies) | [#260 follow-up](issue260-profiling-dec-2026-macos-arm64.md#follow-up-pending-copy-elimination) |
| #265 | Clamped fit-content placement fix; Phase 2 work-count guards (with request ceilings) | [Phase 2 record](../research/issue-265-phase2-algorithmic-scaling.md) |
| #283 | Exact source-site hash memo; compact, collision-verified first-node identity records | [#283 record](../research/issue-283-identity-generation.md) |
| #284 | Exact pointer entity lookups; reuse-path semantic fast path, validated against the reference sync | [#284 record](../research/issue-284-semantic-sync.md) |
| #260 | Sidecar cleanup on ownership transitions; pending-buffer retention window; sized persistent frees | [Sidecar and pending pilot](../research/issue-260-sidecar-and-pending-pilot.md) |

Public APIs are unchanged. Record sizes are unchanged: `Description` 736
bytes, `Pending_Item` 1,384 bytes, and `Node` 2,048 bytes (one flag added in
existing padding). Node IDs are unchanged.

## CPU

### #190 at 3,000 rows (18,004 nodes)

Median of 6 processes' p50; every row was faster in 6 of 6 rounds.

| Scenario / mode | #260 source | Final | Change |
| --- | ---: | ---: | ---: |
| Identical write — root | 15.78 ms | 9.57 ms | −39.3% |
| One label — root | 16.47 ms | 9.65 ms | −41.4% |
| One label — region / app | 4.82 / 4.99 ms | 3.23 / 3.26 ms | −33.1% / −34.6% |
| Reorder/insert/remove — root / region / app | 51.1 / 34.7 / 34.9 ms | 44.2 / 33.3 / 33.3 ms | −13.5% / −4.0% / −4.5% |
| Initial mount — root / region / app | 106.8 / 107.9 / 109.7 ms | 100.8 / 102.3 / 103.4 ms | −5.6% / −5.1% / −5.7% |

### `ordinary_path`

| Interaction | #260 source | Final | Change |
| --- | ---: | ---: | ---: |
| Typing / scroll / selection | 206 / 280 / 132 µs | 174 / 242 / 94 µs | −15.1% / −13.6% / −28.6% |
| Resize / tabs / churn | 588 / 172 / 397 µs | 481 / 135 / 364 µs | −18.3% / −21.8% / −8.3% |
| Rows 1k unchanged / main height / cross width | 992 / 1,167 / 1,136 µs | 483 / 656 / 628 µs | −51.3% / −43.8% / −44.7% |
| Rows 3k unchanged / main height / cross width | 3.50 / 4.61 / 4.61 ms | 1.86 / 3.01 / 2.99 ms | −46.9% / −34.8% / −35.2% |
| Mixer unchanged / meters / fader value | 149 / 218 / 153 µs | 63 / 131 / 65 µs | −57.9% / −40.1% / −57.6% |

The editor-shaped interactions run on a Scratchpad-shaped scene, and the
mixer is a 32-strip audio-tool workload.

## Real consumers

Scratchpad `main` (`4fa0723`), with the Settings sequence and its own
dogfood scenes, 6 rounds:

| Phase | #260 source | Final | Change |
| --- | ---: | ---: | ---: |
| Settings unchanged rebuild | 16.6 µs | 8.6 µs | −48.4% |
| Dogfood: appearance / editor / document status / recent workspaces | 31.3 / 36.4 / 13.7 / 15.3 µs | 17.1 / 20.7 / 7.9 / 7.5 µs | −45.2 / −43.1 / −42.6 / −51.2% |
| Settings resize / text scale / category | 155–378 µs | 148–375 µs | −0.4 to −4.7% |

All 12 runs report zero retained-vs-fresh snapshot failures. Scratchpad
passes 262 of 262 frontend tests against the final state.

Acetate's audio-editor host spike drives its real ruler through `testui`
(`host-spike/ruler_validation`) across pan, zoom, resize, edge clipping and
DPI. All checks pass. Its deterministic work counters are identical to the
#260 source, except one more allocation at initial mount (the per-runtime
source-hash memo).

## Retained memory (ground truth)

`mem.Tracking_Allocator` served as the persistent backing allocator, so these
figures cover every allocation and sidecar:

| Scenario | #260 source | Final | Change |
| --- | ---: | ---: | ---: |
| Steady 18,004-node tree | 145.9 MB | 122.9 MB | −23.1 MB (−15.8%) |
| After shrinking 3,000 → 100 rows | 84.2 MB | 34.0 MB | −50.2 MB |
| ±5% churn | 150.3 MB | 128.6 MB | −21.7 MB |
| Alternating 3,000/100 rows | 150.5 MB | 127.4 MB | −23.1 MB |
| Peak (steady) | 150.9 MB | 145.1 MB | −5.8 MB |

The reduction comes from two changes:

- **Pending-buffer retention:** a steady 18k tree retains 28.0 MB instead of
  45.4 MB.
- **#283 identity records:** 168-byte declarations became a 16-byte
  first-node record, saving about 5.75 MB of map capacity.

## Decisions ledger

| Candidate | Decision |
| --- | --- |
| Pending-copy elimination | GO (kept) |
| #265 pass-local/aggregate signatures; bounded multi-entry measurement cache | NO-GO |
| #265 deep clamped re-measurement (≈depth²) | DEFER, guarded |
| #265 stale clamped placement | GO (fixed) |
| #283 source-hash memo; compact identity records | GO (kept) |
| #283 single `map_entry` probe; compile-time site hash | NO-GO |
| #284 pointer entity lookups; reuse-path semantic fast path | GO (kept) |
| #284 fast path for text, collections, explicit parents, adaptive alternatives | NO-GO (reference path) |
| Sidecar cleanup on ownership transitions | GO (kept) |
| Pending-buffer retention window | GO (kept) |
| `Pending_Item` optional-payload compaction | NO-GO / not needed |
| Hot/cold `Node` split | Not justified on CPU grounds; not pursued |
| Typed cold `Node` storage | DEFER (a few MB at 18k nodes; no CPU evidence) |

## Limits and open items

- **Host and scope:**
  - All timings are headless CPU on one Apple Silicon machine that was busy
    during parts of the campaign; interleaved A/Bs with order rotation were
    used throughout.
  - The native Windows/Metal A/B was not run.
- **Scratchpad editor trace:** a real Scratchpad editor typing and scrolling
  trace needs Scratchpad's backend document machinery. It is represented here
  by `ordinary_path`'s Scratchpad-shaped scene. The reusable consumer harness
  is in [benchmarks/consumers/scratchpad](../../benchmarks/consumers/scratchpad/README.md).
- **Scratchpad flake:** `test_optimistic_replacements_converge_and_stale_chain_recovers`
  fails intermittently on base and candidates alike. It is tracked separately
  in [samanshaiza004/scratchpad#85](https://github.com/samanshaiza004/scratchpad/issues/85)
  and is not resolved.
- **Memory accounting:** `persistent_requested_bytes_live` still drifts under
  churn, because some frees report fewer bytes than were requested. Churn
  memory claims here use the tracking allocator instead.
- **Deep clamped layouts:** wrapped text overflowing a clamped fit-content
  chain of depth ≥ 32 remains super-linear. It is guarded, but not optimized.

## Conclusion

The ordinary root path now runs at roughly 60% of its December baseline cost
on large trees. Scratchpad's ordinary rebuilds take about half their former
time, and steady retained memory is about 16% lower. The remaining
unchanged-path cost is spread across reconciliation comparisons, description
construction and map reads. No single remaining item justifies another
runtime change without new application evidence.

This campaign is complete. Unless a real application shows a substantial
ordinary-path bottleneck, attention moves to:

- native interaction quality;
- GPU presentation locality;
- styling expressiveness;
- consumer adoption.
