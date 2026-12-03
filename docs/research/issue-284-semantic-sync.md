# Issue #284 — semantic synchronization locality for exactly reused descriptions

[Issue #284](https://github.com/Carnival-Science/Alicorn/issues/284) asked why a
node whose visual description is reused exactly still pays for full semantic
synchronization, and whether a narrow, provably equivalent fast path can skip
it. This record refreshes the profile after #283, attributes the semantic
cost, and keeps two candidates that are independently faster and
indistinguishable from the reference path.

All runs: Apple Silicon (arm64 macOS), Odin `dev-2026-12-nightly:709b1cf`,
`-o:speed`, headless CPU. Every variant was built from the same checkout path
(node identity hashes it). Base is master `01009201`. The machine was busy
during these runs (load average 4–13), so absolute times vary between tables.
Raw captures: [issue-284-semantic-sync-dec2026-macos-arm64.txt.gz](issue-284-semantic-sync-dec2026-macos-arm64.txt.gz).

## Decisions

| Candidate | Decision | Evidence |
| --- | --- | --- |
| S1 — pointer entity lookups and in-place update of unchanged entities | **GO** | Exact: no change to what is computed. Identity benchmark −2 to −6% on unchanged and label changes; #190 identical write −7.2% on its own. |
| S2 — reuse-path fast path for unchanged ordinary controls | **GO** | Identical semantic snapshots and update streams against the reference path on every frame, including adversarial semantic-only changes. Parent-walk steps 9,000 → 0 per unchanged frame. Mixer −13%, #190 identical write −7.5% on its own. |
| S1 + S2 | **GO (kept)** | Identity −5 to −9%. #190 identical write −7.8%, label −5 to −6%. Mixer unchanged/fader −13 to −14%. Scratchpad unchanged Settings rebuild −15%, dogfood scenes −3 to −16%. |
| Fast path for text owners/runs, collections and their items, explicit parents, adaptive alternatives | **NO-GO (kept on reference path)** | No independent equivalence argument. Their inputs include collection generations, text selection and adaptive rebinding. |
| A new per-node semantic cache | **Not introduced** | S2 reuses the retained entity, the existing finalized geometry, and one runtime-wide publication generation. Its only per-node state is a 1-byte flag in existing `Node` padding (`Node` stays at its 2,048-byte limit). |

## Profile after #283

Unchanged root on #190 (3,000 rows, 18,004 nodes): `semantic_sync_node`
accounts for 11.8% of self time and `semantic_node_set` for 8.1%. Semantics
also accounts for part of `string_eq` (9.0%, label comparisons),
`layout_node_finalized_geometry` (3.3%) and `memmove`. In total semantic
sync is roughly a quarter of the unchanged frame. The pre-#283 figure of 14%
no longer applies: with identity cheaper, semantics is a larger share. The
identity benchmark (9,002 nodes) shows 18.2% plus 4.7% for geometry.

A diagnostic build moved each part into a `#force_no_inline` procedure (#190
identical root):

| Part | Self time |
| --- | ---: |
| Entity map lookups (each returned a large `Semantic_Entity` by value) | 7.6% (plus part of `memmove` at 8.1%) |
| Parent resolution (ancestor walk, two map lookups per level) | 5.4% |
| `semantic_node_set` validation and bookkeeping | 5.2% |
| Finalized geometry lookup | 2.5% |
| Entity comparison (`semantic_node_equal`) | 0.8% (plus label `string_eq`) |
| Descriptor construction; tree-order lookup | 0.5% each |
| Collection bookkeeping; text-field synchronization | not reached in this workload (no collections or fields) |

Each reused semantic node made about nine map lookups: text-field cleanup,
tree order, the set itself, and three ancestor steps with two lookups each.
It also built a full description, compared it, and stored the entity back
even when nothing had changed.

## Why exact visual reuse still synchronized semantics

The semantic descriptor is not part of the retained visual description, so
`description_matches_retained` cannot prove semantic equality. The
semantic-only helpers (`semantic_description`, `semantic_augment`,
`semantic_live_region`) change the descriptor without changing the visual
description. A node's resolved semantic parent also depends on its ancestors'
entities, which change independently. Geometry is published separately by
`semantic_sync_bounds` after layout.

## Candidate S1 — exact lookups

`semantic_node_set` compares the retained entity through a pointer, and on
equality updates only `collection_generation` in place. It no longer copies
the entity out and stores it back. `semantic_sync_node` uses pointer lookups
for its text-field, ancestor and tree-order checks. The changed path still
copies the old entity, because it compares old and new after the store.

## Candidate S2 — reuse-path fast path

In the reuse tail, `semantic_reuse_unchanged` decides whether
`semantic_sync_node` would change nothing. It applies to ordinary controls
only. The node must:

- have a non-text role, with no collection or collection item;
- have no explicit semantic parent;
- have had its parent resolved implicitly at its last full sync (the new
  `Node.semantic_parent_implicit` flag);
- keep the same semantic ID.

Adaptive alternatives are already excluded by the caller. The node's bound
entity must then equal the descriptor in every field the reference path
would write:

- role, label, description and value;
- states and actions;
- numeric value and range;
- live politeness and atomic flag;
- selection fields, counts and position;
- visibility;
- finalized bounds;
- a zero collection generation.

The parent is the only field not recomputed. An implicit parent is the first
visual ancestor with a bound entity, so it can change only if the visual
parent chain changes, or if an entity is added, removed or bound to a
different visual node. `semantic_publication_generation` advances on exactly
those events, inside `semantic_node_set` and `semantic_node_remove`. A pass
may skip only if three things hold:

- its structure matches the previous pass, so no parent chain changed;
- it starts at the generation recorded by the last pass that changed no
  publication, so every parent was then resolved under the current state;
- no publication has changed earlier in the same pass.

After any publication change, the next pass takes the reference path in full.
The fast path resumes from the pass after that.

`Runtime.semantic_reuse_fast_path_disabled` forces the reference path; tests
use it as the oracle. New counters:

- `semantic_reuse_sync_attempts`
- `semantic_reuse_sync_skipped`
- `semantic_parent_walk_steps`

## Correctness

`test_semantic_reuse_fast_path_matches_reference_sync` describes 25 frames
into two runtimes, fast and reference, and requires after every frame
identical semantic snapshots, identical incremental update streams (changed
and removed IDs, revisions, `requires_snapshot`) and identical keyboard
focus. The frames cover:

- **Unchanged frames:** the fast path must actually skip on them.
- **Semantic-only changes** with identical visual descriptions: an augmented
  description, and live politeness Polite → Assertive.
- **An ancestor gaining and later losing a semantic role**, which changes its
  children's parent.
- **Ordinary changes:** a label change, a slider value change, a disabled
  toggle, a keyboard focus move, a geometry-only shift from a sibling's width,
  a collection selection change, and a text-field edit.
- **Structure changes:** a keyed reorder, removal and re-add of a control, and
  a viewport resize.

Two negative controls confirm the oracle can fail:

- ignoring the publication generation fails on the ancestor role change;
- ignoring the description field fails on the semantic-only augment.

The deterministic counters (`--semantic-stats`) agree. On unchanged and label
frames, all five key flavors skip all 3,000 reuse attempts, and parent-walk
steps drop from 9,000 to 0. Entity changes, allocation calls and retained
bytes are identical between the fast and reference paths. Reorder and churn
take the reference path (0 skips). Mount has no reuse attempts.

`./tools/test.sh` passes with 636 runtime tests. Scratchpad `main`'s
`test_optimistic_replacements_converge_and_stale_chain_recovers` failed once
during the S1+S2 suite run. Reruns showed it is intermittent on unmodified
base as well (base failed one of three runs; S1+S2 passed three of three), so
it is a pre-existing asynchronous-timing flake, not a semantic regression.

## Matched results

The first four-way run used a fixed variant order each round. Its mount
controls, which neither candidate touches, moved by +20%, so it was
discarded as order-biased. The table below is the rerun with the variant
order rotated each round (8 rounds). Mount controls stay within ±4%.

| Workload | S1 | S2 | S1+S2 | S1+S2 faster in |
| --- | ---: | ---: | ---: | ---: |
| Identity unchanged — string / nested | −2.4% / −5.8% | −4.7% / −4.6% | −8.3% / −7.1% | 8/8, 7/8 |
| Identity label — string / nested | −3.6% / −5.4% | −1.7% / −6.1% | −4.9% / −9.2% | 7/8, 7/8 |
| #190 identical write — root | −7.2% | −7.5% | −7.8% | 5/8 |
| #190 one label — root / region / app | −3.5 / −5.9 / −7.8% | −6.1 / −7.6 / −10.7% | −4.8 / −6.1 / −5.0% | 5/8, 7/8, 3/8 |
| Mixer unchanged / meters / fader | −6.0 / −3.0 / −5.6% | −13.3 / −7.5 / −13.3% | −14.0 / −7.2 / −13.1% | 7/8 each |
| Editor-shaped typing / scroll / selection / resize / tabs / churn | ±8% | ±2% | −1.5 to +0.4% | 3–7/8 |
| Rows 1k/3k (no semantic roles on rows) | 0 to +2% | +1 to +2% | +0.2 to +9.6% | 1–5/8 |
| Initial mount (control) | −1 to +4% | −4 to −2% | −0.5 to +2% | — |

The rows workload describes plain rows without semantic roles, so it
measures overhead only. Its spread includes one +9.6% cell that S1+S2 won in
four of eight rounds, consistent with noise on the busy machine.

Scratchpad `main` against base and S1+S2, from equal-length clones, 8 rounds
with alternating order. Medians of each process's p50:

| Phase | Base | S1+S2 | Change |
| --- | ---: | ---: | ---: |
| Settings — unchanged rebuild | 9.9 µs | 8.4 µs | −15.0% |
| Settings — resize / text scale / category | 151–383 µs | 148–379 µs | −1.1 to −2.4% |
| Dogfood — settings appearance / editor / document status / recent | 19.3 / 24.0 / 9.0 / 9.2 µs | 17.1 / 20.8 / 8.7 / 7.8 µs | −11.3 / −13.2 / −3.3 / −15.8% |

All 16 runs report zero retained-vs-fresh snapshot failures.

## #283 follow-up: identity hash collisions

The #283 compact record rebuilt the first declaration of a repeated identity
from the duplicate's own declaration. That is exact for genuine duplicates,
but under a true 64-bit collision the "first declaration" would have shown
the second declaration's site, key and identity parent. `rt.seen` now
records the first node's identity parent and pending index (16 bytes, down
from 24). The pending description still holds the site, label, kind and key,
so a repeated identity is checked against the real first declaration:

- **Equal inputs:** the duplicate is reported exactly as before.
- **Different inputs:** an identity hash collision is reported, with each
  declaration's own site, key, label and identity parent, and the first
  declaration's scope state marked unknown.

`test_identity_hash_collision_reports_both_real_declarations` plants a
collision. A rotated A/B against the previous record measured −2.7% to +4.5%
(noise).

## Next

Refresh the #260 CPU and retained-memory baseline on this master before any
storage decision.
