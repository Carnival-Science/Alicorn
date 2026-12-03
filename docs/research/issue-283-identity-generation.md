# Issue #283 — identity generation cost in `emit_key`

[Issue #283](https://github.com/Carnival-Science/Alicorn/issues/283) follows the
#260 profile, which attributed 34% of the self time of an unchanged root
description to `emit_key`. This record attributes that cost, evaluates three
candidates separately, and keeps the two that are measurably faster and leave
node IDs and duplicate diagnostics unchanged.

All runs: Apple Silicon (arm64 macOS), Odin `dev-2026-12-nightly:709b1cf`,
`-o:speed`, headless CPU. Base is master `718de61b`. Raw captures:
[issue-283-identity-dec2026-macos-arm64.txt.gz](issue-283-identity-dec2026-macos-arm64.txt.gz).

## Decisions

| Candidate | Decision | Evidence |
| --- | --- | --- |
| A — exact source-site hash memo | **GO** | Unchanged and label descriptions 8–19% faster (identity benchmark, real checkout path). #190 at 18,004 nodes: identical write −7.1% and label change −8 to −9% on its own. Node IDs identical. |
| B — single `map_entry` probe for identity maps | **NO-GO** | No gain in any case, +1–6% slower. A+B was slower than A alone. |
| C — compact first-node record in `rt.seen` | **GO** | On its own: −6 to −12% on unchanged and label changes, −9 to −12% on #190 root writes. With A, #190 identical write is −25.6% and root label change −23.7%. Retained `seen` capacity at 18k nodes drops from ~6.0 MB to ~1.3 MB. Diagnostics unchanged. |
| Compile-time or invariant source-site hash | **NO-GO (not expressible)** | `#caller_location` reaches the runtime as a value. Precomputing a hash per call site would need a new `Source_Site` field, a public API change. A is the exact alternative. |
| Typed-key hashing | **No candidate** | Under 1% of self time. `u64` and pair keys hash two integers; string keys are short. |
| Description construction | **No candidate this round** | Already reduced by the #260 copy elimination. The remaining slot zeroing (memset ≈3%) is small and part of the description path, not identity. |

## Benchmark

[`benchmarks/diagnostics/issue283_identity.odin`](../../benchmarks/diagnostics/issue283_identity.odin)
describes 3,000 rows (9,002 nodes) through one shared description site, in
five identity flavors:

- explicit string keys
- `u64` keys
- pair keys
- a per-row `key_scope_u64` with unkeyed children
- three nested scopes per row

Each flavor runs five scenarios: initial mount, unchanged root, single label
change, keyed reorder (the first row moves last) and structural churn (one row
removed, one inserted). Every scenario's final state is compared with a fresh
runtime (order, IDs and bounds). Rows untouched by the change must keep their
node IDs: none lost for label and reorder, exactly one row's nodes for churn.
`--ids=checksum` prints per-flavor node-ID checksums for exactness checks
across builds, and `--loop=N` repeats unchanged writes for a sampling
profiler.

The benchmark exposed one property worth stating. Node identity hashes the
absolute source path of the call site. The same tree therefore has different
node IDs when built from different checkout paths, and a longer path costs
more hashing. All exactness checks compare builds from the same path, and the
tables below say which path each run used.

## Baseline and attribution

Unchanged root, real checkout path (`/Users/<user>/dev/alicorn`, ~70
characters), base build: description 2.61 ms (string keys) to 4.17 ms (three
nested scopes) for 9,002 emits, or 290–460 ns per emit. #190 at 3,000 rows
(18,004 nodes): identical write 12.40 ms total, of which 5.69 ms is
description.

A diagnostic build moved each part of `emit_key` and the scope declarations
into `#force_no_inline` procedures and was sampled over 2,500 unchanged
frames. Call overhead makes that build 25–30% slower, so the shares are
approximate. A subtractive probe confirmed the diagnostic bookkeeping cost.

| Part | String keys | Nested scopes |
| --- | ---: | ---: |
| Source file-path hashing (`hash_string(source.file)`) | 19.9% | 31.1% |
| `seen` / `identity_scopes` lookup + insert | 6.9% | 10.8% |
| Component-name hashing | 1.3% | 2.4% |
| Key-string hashing | 0.9% | 0.7% |
| `identity_declaration` construction | 0.7% | 0.9% |
| Remaining `emit_key` self time (description construction, stack reads) | 10.0% | 7.1% |

FNV-1a mixes one byte per dependent multiply. Every emission hashes the full
absolute source path, so a ~70-character path costs roughly as much as the
rest of identity generation combined.

## Candidate A — exact source-site hash memo

`Source_Hash_Memo` holds 64 slots of up to 256 bytes each, 17,424 bytes per
runtime. The string's address selects a slot, and a slot is reused only when
its stored bytes equal the requested string. The result is therefore exactly
`hash_string(value)`, even for a heap string whose address is reused with new
contents. Longer strings and a nil memo hash directly. The memo serves the
file and component of every source site in `identity_hash`,
`identity_hash_u64` and `identity_hash_key`, through the runtime's emission,
scope, select and button paths.

After A, file hashing leaves the profile. The memo's byte comparison costs
1.0–1.5% of self time.

## Candidate B — one map probe per declaration

This replaced each lookup-then-insert pair with `map_entry`. It was never
faster: the generic entry path and a by-value 168-byte declaration cost more
than the second probe saved. **NO-GO.**

## Candidate C — compact first-node record

Before this change, every successful emission built a 168-byte
`Identity_Declaration` and stored it in `rt.seen`, only for a duplicate
diagnostic to read it. Removing that bookkeeping entirely (a measurement-only
probe that breaks duplicate detection) was 11–14% faster than A alone.

A node ID hashes the identity parent, the whole source site and the key. A
duplicate therefore shares all of these, and since its identity parent is the
same scope entry, it also shares the scope depth and scope key. Only the
label and node kind can differ. `rt.seen` now stores
`Identity_First_Node{label, node_kind}` (24 bytes). When a duplicate occurs,
`identity_first_declaration` rebuilds the first declaration from the
duplicate's declaration plus those two fields. The diagnostic text is
unchanged. Key-scope declarations are unchanged.

## Matched results

Interleaved fresh processes, 5 rounds per variant, built from one checkout
path. Values are the median across processes of each process's p50 total.

Identity benchmark, real path, change vs base:

| Flavor | Scenario | A | C | A+C |
| --- | --- | ---: | ---: | ---: |
| string | unchanged / label | −15.5% / −12.4% | −9.5% / −7.7% | −24.9% / −20.4% |
| u64 | unchanged / label | −15.8% / −19.4% | −9.5% / −11.7% | −23.7% / −28.7% |
| pair | unchanged / label | −17.8% / −16.2% | −5.6% / −7.0% | −28.4% / −21.9% |
| scope | unchanged / label | −21.4% / −21.0% | −10.7% / −8.5% | −27.5% / −26.6% |
| nested | unchanged / label | −16.1% / −16.3% | −6.7% / −8.6% | −24.1% / −24.3% |
| all | reorder / churn | −4 to −11% | −2 to −9% | −4 to −14% |
| all | mount | +1 to −4% | 0 to −4% | +1 to −4% |

#190 at 3,000 rows (18,004 nodes), real path. This run's absolute times were
about 40% higher than the preceding base-vs-A run on a busier machine;
interleaving keeps the comparison fair.

| Scenario / mode | A | C | A+C |
| --- | ---: | ---: | ---: |
| Identical write — root | −16.0% | −11.8% | −25.6% |
| One label — root | −11.6% | −8.8% | −23.7% |
| One label — region / app | −2.7% / −5.0% | −1.2% / −6.1% | −10.3% / −13.0% |
| Reorder/insert/remove — root / region / app | −3.1% / −1.0% / −1.3% | +0.3% / −0.6% / −1.9% | −4.2% / −2.8% / −1.0% |
| Initial mount — root / region / app | −2.2% / −2.3% / −3.1% | −2.4% / 0.0% / −1.1% | −6.0% / −4.4% / −3.8% |

All 240 #190 correctness and idle checks passed. Every identity scenario
passed fresh-runtime parity and ID stability. Node-ID checksums are identical
for base, A, C and A+C in all five flavors.

### Consumers

Base and A+C were built from equal-length scratch paths. These paths are
longer than a typical checkout, so the hashing share is larger than with a
short path; the real-path tables above are the conservative figures.

| Consumer trace | Base p50 | A+C p50 | Change |
| --- | ---: | ---: | ---: |
| Scratchpad Settings — unchanged rebuild | 14.8 µs | 10.1 µs | −31.8% |
| Scratchpad Settings — resize / text scale / category | 150–381 µs | 150–380 µs | 0 to −2.5% |
| Scratchpad dogfood (4 scenes, p95 of 32 rebuilds) | 11.7–35.1 µs | 8.6–23.3 µs | −26 to −34% |
| `ordinary_path` typing / scroll / selection | 225 / 270 / 125 µs | 203 / 239 / 96 µs | −10 / −11 / −23% |
| `ordinary_path` resize / tabs / churn | 599 / 165 / 433 µs | 517 / 136 / 402 µs | −14 / −17 / −7% |
| `ordinary_path` rows 3,000 unchanged / main-height / cross-width | 3.44 / 4.62 / 4.58 ms | 2.07 / 3.50 / 3.43 ms | −40 / −24 / −25% |
| `ordinary_path` mixer unchanged / meters / fader | 136 / 206 / 139 µs | 78 / 147 / 82 µs | −43 / −29 / −41% |

Scratchpad `main` (`4fa0723`) passes 262 of 262 frontend tests with A+C
(263 with the inert consumer harness), with zero retained-vs-fresh snapshot
failures.

## Correctness

- `test_source_hash_memo_matches_hash_string`: exact over lengths 0–1,000,
  slot collisions and the 256-byte limit.
- `test_source_hash_memo_rehashes_reused_address_with_new_bytes`: a reused
  heap address with new bytes rehashes instead of returning the stale value.
- `test_node_ids_do_not_depend_on_source_hash_memo`: identical node IDs and
  order with and without the memo, across string, `u64` and pair keys and
  nested scopes.
- `test_repeated_node_identity_diagnostic_keeps_first_and_duplicate_declarations`:
  string, `u64` and pair duplicates and an unkeyed loop in a numeric scope.
  Each declaration keeps its own label and node kind, and the identity parent,
  scope depth, scope leaf, item key and component match. The test also passes
  unchanged on base.
- The existing `ui` key-scope diagnostic tests pass.
- `./tools/test.sh`: all packages, with 634 runtime tests and the native
  contracts.

## Observations not pursued

- `push_identity_scope` appends to six parallel stacks per container or scope.
  It is about 5% of self time with three nested scopes. Merging the stacks is
  an internal storage change outside this issue's candidate list. Revisit it
  only with consumer evidence.
- Reorder and churn spend most of their time at end of frame (15–18 ms at
  9,002 nodes), in structure diff and layout rather than identity. That
  belongs to the ordinary-path ledger (#265), not to #283.

## Next

Semantic-sync locality (#284) runs next, before the #260 CPU and memory
baseline is refreshed. Reusable consumer traces are documented in
[benchmarks/consumers/scratchpad](../../benchmarks/consumers/scratchpad/README.md).
