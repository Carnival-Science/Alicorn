# CPU display finalization for #228

The [original #190 measurements and first two milestones](issue190-sparse-updates-windows-2026-11-21.md#addendum-sparse-display-finalization-milestone-issue-228)
record the change from 7,003 composition visits for a hover at 1,000 rows to two.
The baseline below already includes same-count replacement and bounded count
changes. This final step extends locality to additional dependencies. It
changes no public authoring calls. GPU damage and submission remain under #168.

## Which ranges change

- Retained motion queues changed owners. At presentation, each highest
  changed subtree inherits the current translation, opacity and stationary
  and moving clips along its ancestor chain. Composition updates both the
  logical and pixel-snapped command ranges. A sampled parent and its
  independently animated child run once together.
- Backdrop boundaries are ordered commands. The renderer derives capture
  keys from the current prefix (see
  [prefix tests](../../renderer/cpu/effects_prefix_test.odin)). Replacing
  earlier paint therefore changes the capture input without requiring a
  CPU display rebuild simply because a blur exists.
- A pure sibling reorder moves the affected contiguous runs in both
  mirrors and repairs owner indices before layout refreshes changed bounds.
  The changed interval must fit within 256 nodes and 256 commands.
  Unpainted wrappers contribute no extra commands. Semantic order still
  rebuilds on structural changes. A leaf label can move its own text clip
  without changing any inherited clipping.
- The ownerless tooltip tail is detached before paint and restored at the
  current anchor while visible. Dismissal retires both mirrors before the
  text resource is released.

Full composition remains intentional for membership changes (including
modal and menu insertion or retirement), long permutations or expensive
count-changing tails, drag previews that duplicate source content, lighting
markers inserted outside ordinary paint, and bulk repaints. A scroll owner's
chrome follows its descendants, so moving the whole scroll subtree also
takes the conservative path. Unverifiable ancestry, hidden parts, invalid
ranges, and changed inherited clips or transforms during a repaint can
also require a rebuild. Device-scale changes re-finalize the entire grid.
An ordinary local change inside a stable clip retains unrelated siblings.

## Correctness checks

Run `odin test runtime -collection:alicorn=.`. The sparse display suite
replays four deterministic seeds of 120 operations each, three with a
backdrop. It mixes paint, focus and count changes, translations, swaps,
theme changes and forced passes. Each step snapshots the incremental
result, rebuilds from the same retained tree, compares both command arrays
byte for byte and checks every display index, then restores the incremental
state. Stopping at the first divergence gives the shortest failing prefix
for that seed. Separate checks cover clipping, retirement, tooltip lifetime,
and overlapping motion roots. For application A/B runs,
`-define:ALICORN_FORCE_FULL_DISPLAY=true` forces full composition on paint
updates. Tests asserting sparse work should use the default build.

## Matched #190 replay

Apple M1, macOS, Odin `dev-2026-12:709b1cf51`. Run from the repository root.

```sh
odin run benchmarks/diagnostics/issue190_sparse_updates.odin -file -o:speed -collection:alicorn=. -- --samples=5
```

[Base 79afeeef](raw/issue-228-base-m1.txt) and
[updated runtime](raw/issue-228-after-m1.txt) use the same corrected fixture.
The old benchmark rejected theme invalidation for cached regions. Those
regions can read theme values during description, so the fixture now
requires and times that description while continuing to require zero
layout. Root mode still requires a presentation-only theme update.

Root mode below. Timings are total CPU update p50 / p95 in milliseconds,
including work outside composition. Five samples on a shared development
machine give noisy tails. Some updates were slower, including 3,000-row
hover. These runs establish work counts and correctness only. The raw
captures also include region and app modes, fresh comparisons and idle checks.

| Scenario | Rows | Compose visits before → after | Commands finalized after | Full passes after | Before ms | After ms |
|---|---:|---:|---:|---:|---:|---:|
| hover_move | 100 | 2 → 2 | 4 | 0 | 0.115 / 0.118 | 0.120 / 0.149 |
| hover_move | 1000 | 2 → 2 | 4 | 0 | 2.124 / 2.267 | 2.048 / 2.307 |
| hover_move | 3000 | 2 → 2 | 4 | 0 | 6.687 / 7.849 | 8.907 / 10.217 |
| two_row_selection | 100 | 4 → 4 | 6 | 0 | 0.184 / 0.203 | 0.233 / 0.348 |
| two_row_selection | 1000 | 4 → 4 | 6 | 0 | 2.863 / 3.126 | 3.233 / 3.808 |
| two_row_selection | 3000 | 4 → 4 | 6 | 0 | 10.292 / 11.380 | 10.522 / 13.512 |
| broad_theme_change | 100 | 703 → 703 | 703 | 1 | 0.372 / 0.413 | 0.352 / 0.378 |
| broad_theme_change | 1000 | 7003 → 7003 | 7003 | 1 | 6.013 / 6.725 | 5.816 / 6.272 |
| broad_theme_change | 3000 | 21003 → 21003 | 21003 | 1 | 21.340 / 22.858 | 21.750 / 23.748 |
| reorder_insert_remove | 100 | 703 → 703 | 703 | 1 | 0.825 / 0.954 | 0.937 / 2.025 |
| reorder_insert_remove | 1000 | 7003 → 7003 | 7003 | 1 | 13.171 / 14.611 | 15.635 / 16.615 |
| reorder_insert_remove | 3000 | 21003 → 21003 | 21003 | 1 | 57.898 / 185.808 | 48.863 / 52.697 |
| virtual_scroll_100k | 100000 | 148 → 148 | 150 | 1 | 1.084 / 1.165 | 1.000 / 1.143 |

At all three sizes, hover finalizes four commands and selection six.
The broad theme changes the whole painted population. The reorder workload
also inserts and retires rows, so it cannot use a pure permutation.
The virtual scroll retains 129 nodes for 100,000 logical items and finalizes
150 commands including chrome. All applicable 200-frame idle checks passed
with zero stage work and zero tracked persistent or scratch allocations.

## Local validation

The macOS `./tools/test.sh` run exited successfully. The runtime suite
also passed all 733 tests after adding swaps and translations to the
randomized replay. That replay passed separately with forced full display
enabled. The memory tracker still reported the [previously recorded
allocations](../decisions/overflow-properties.md) in SDL diagnostics
(320 KiB), capture JSON (73 bytes) and the invalidation test (215 bytes).
