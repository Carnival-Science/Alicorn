# Issue #240: ordinary layout composition

## Decision

GO for bounded natural-height propagation inside an explicit fit-content
boundary. When a fit-content Row or Column contains an ordinary auto-height
Container, that Container now derives height from its own flow children. The
rule composes down the retained tree and stops at fixed dimensions or at the
tree edge. Row text is measured at its allocated width with its natural height
available to the Row measurement.

This is a tree-shaped measurement dependency, not a constraint solver. It adds
no repeated convergence pass, implicit width sizing, or CSS-style layout
policy. Outside an explicit fit-content subtree, ordinary `-1` sizing and Row
cross-axis stretch retain their existing behavior. Explicit min/max constraints
and parent constraints still cap the measured result.

## Sizing rules exercised

1. A fit-content Row or Column measures direct flow children, gaps, and padding.
2. Auto-height Row/Column descendants inherit natural-height measurement only
   under that explicit fit-content boundary.
3. A Row first resolves its main-axis widths, then measures wrapped text at the
   assigned width; natural text height contributes to the Row's cross axis.
4. Min/max and parent constraints apply to each measured result. If content is
   larger than the available height, the container reports the constrained
   extent; applications choose clipping or scrolling for overflow.
5. Positioned children are excluded from flow size and are placed after the
   owner resolves. They cannot create a circular size dependency.
6. Scroll viewports and logical content extents remain separate. Nested scroll
   regions retain independent bounds and input ownership.
7. Text scale and width changes are measurement inputs; shrinking, growing, and
   resizing must match a fresh runtime for the same final tree.

Content-sized width was out of scope for this issue's original decision. The
[#276 follow-up](#follow-up-276) below later added bounded content width on Row
and Column Containers; general constraint solving remains out of scope. Leaf
`Custom_Surface` products do not contain layout children; `surface_begin` is a
semantic surface over an ordinary Container and participates in these rules.

## Conformance matrix

| Scenario | Evidence |
| --- | --- |
| Fit-content surface inside a fit-content Column, with auto-height Column/Row descendants | `test_fit_content_surface_composes_through_auto_column_and_wrapped_row` in `runtime/layout_composition_test.odin` |
| Wrapped Row text grows and shrinks naturally | Same test; `test_content_height_row_uses_allocated_width_for_wrapped_children_and_tracks_resize` in `runtime/layout_measure_test.odin` |
| Dialog-like panel grows/shrinks with content and keeps actions after it | `test_fit_content_surface_composes_through_auto_column_and_wrapped_row` |
| Nested scroll viewport geometry and independent wheel chaining | `test_fit_content_column_allocates_a_bounded_scroll_region_child` in `runtime/layout_composition_test.odin`; `test_scroll_wheel_chains_from_nested_edges` in `runtime/scroll_focus_test.odin` |
| Nested auto-scroll extent grows/shrinks across resize | `test_auto_scroll_region_measures_nested_fit_content_children_across_growth_and_resize` in `runtime/auto_scroll_fit_content_test.odin` |
| Minimum and maximum constraints | `test_content_height_measures_column_children_and_clamps_min_max` and `test_content_height_measures_empty_row_and_keeps_ordinary_row_stretch` in `runtime/layout_measure_test.odin` |
| Enlarged text in a compact window, then wider reflow | `test_fit_content_surface_composes_through_auto_column_and_wrapped_row` (210 logical-unit viewport, 1.5 text scale, resize to 320) |
| Positioned child excluded from auto-sized surface flow | `test_positioned_child_does_not_contribute_to_fit_content_surface_height` in `runtime/layout_composition_test.odin` |
| Retained boundary changes between fit-content and fixed height | `test_fit_content_policy_transitions_restore_ordinary_row_stretch_and_match_fresh_runtime` in `runtime/layout_composition_test.odin` |
| Deep alternating and Row-heavy fit-content composition | `test_nested_fit_content_measurement_work_does_not_grow_exponentially`; benchmark in `benchmarks/layout_composition/main.odin` |
| Public helper dialog with local text growth/shrink, bounded list, scaling, resize, and positioned decoration | `test_public_ui_fit_content_dialog_reflows_after_retained_text_edit` in `ui/ui_fit_content_panel_test.odin`; hosted Windows foundation validation passes after correcting the fixture's expected buffer and shrinkage measurement |

The composition fixture also verifies stable keyed identities and equality with
a fresh runtime after reflow. Existing runtime coverage verifies min/max
normalization, wrapped-text dependency tracking, nested scroll input chaining,
and ordinary Row stretch outside fit-content subtrees. The retained transition
test changes the same keyed subtree from fit-content to fixed height and back,
checks the fixed-mode Row stretch behavior, and compares both final states with
fresh runtimes. Local text edits use the retained text-edit path and do not
manually invalidate the root; the public UI fixture additionally checks that
only the changed field is reshaped and that unrelated text geometry remains
stable.

## Deep-composition performance census

The benchmark builds alternating Row/Column trees and Row-heavy trees at
depths 4, 8, 16, and 32. Each case contains a wrapped text field, one following
flow sibling per level, an explicit fit-content boundary, and a fixed viewport.
It measures initial description, a committed retained text edit followed by
ordinary app description, a width change, and settled-frame work. Each of the
15 samples uses a fresh Runtime in the same process. Timings are process-local
preparation and reconciliation, not GPU or end-to-end presentation
measurements.

Times below are p50 / maximum observed milliseconds. With 15 samples the
benchmark's nearest-rank p95 and p99 both select the maximum; treat these as
small-sample tail observations, not stable percentile estimates. `measure /`
`layout` are executed measurement nodes and visited layout nodes for the last
sample. Settled work is zero for both counters in every case.

| Shape | Depth / nodes | Initial p50 / max | Edit p50 / max | Width change p50 / max | Initial measure/layout | Edit measure/layout | Resize measure/layout |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Alternating | 4 / 11 | 0.318 / 30.826 | 0.992 / 1.173 | 0.449 / 0.546 | 20 / 21 | 19 / 21 | 18 / 21 |
| Alternating | 8 / 19 | 0.627 / 0.707 | 1.200 / 1.293 | 0.745 / 0.800 | 54 / 37 | 49 / 37 | 50 / 37 |
| Alternating | 16 / 35 | 1.989 / 2.129 | 2.477 / 2.652 | 2.005 / 2.190 | 170 / 69 | 157 / 69 | 162 / 69 |
| Alternating | 32 / 67 | 8.752 / 9.042 | 8.949 / 9.398 | 8.481 / 9.313 | 594 / 133 | 565 / 133 | 578 / 133 |
| Row-heavy | 4 / 11 | 0.281 / 0.315 | 0.865 / 0.926 | 0.413 / 0.492 | 21 / 21 | 19 / 21 | 18 / 21 |
| Row-heavy | 8 / 19 | 0.641 / 0.727 | 1.181 / 1.239 | 0.732 / 0.801 | 55 / 37 | 49 / 37 | 48 / 37 |
| Row-heavy | 16 / 35 | 2.143 / 2.226 | 2.587 / 2.654 | 2.119 / 2.257 | 171 / 69 | 157 / 69 | 156 / 69 |
| Row-heavy | 32 / 67 | 9.458 / 10.377 | 9.621 / 10.139 | 9.239 / 10.004 | 595 / 133 | 565 / 133 | 564 / 133 |

The first census showed a substantial gap between measurement-node counts and
elapsed time. Temporary traversal counters identified repeated ancestor
policy checks inside recursive content-signature walks. Passing the active
content-height boundary down the signature walk avoids repeating that search
for every descendant. At depth 32, this reduced p50 initial time from 29.954
to 8.752 ms for alternating trees and from 32.584 to 9.458 ms for Row-heavy
trees in matched 15-sample benchmark runs (about 3.4x faster). Layout and
measurement visit counts are unchanged, and the counters were removed after
the diagnosis. A separate optimization skips an uncompressed grow child's
preliminary full-subtree measurement in a definite-width content Row because
that measurement cannot influence the allocation; assigned-width measurement
still determines its final natural height.

The remaining depth-32 cost is about 8.5–9.6 ms per initial description,
local edit, or width change in this small synthetic tree. The depth-4
alternating initial p50 was 0.318 ms but had one 30.8 ms outlier, showing why
these same-process measurements are not product-level latency claims. The
benchmark is useful for detecting algorithmic work and regressions; run
fresh-process distributions on representative consumer trees before making
broader performance claims.

A pre-optimization probe with the redundant intrinsic pass enabled measured
one corrected alternating depth-32 sample at 127.841 ms initial, 71.9 ms for
the text edit, and 90.5 ms for resize, with 2,174/1,655/2,143 measurement
misses. This is a single observation rather than a matched distribution and is
retained only as diagnostic evidence for skipping work that cannot affect
allocation.

## Validation

- The new regression was run red on the base: nested auto-height Row measured
  as a generic one-line box, and later content shrink did not reduce the panel.
- `odin test runtime` passes: 580 tests, including the retained fit/fixed
  transition and deep-composition work-count regressions.
- PR #263's public UI fixture initially failed on Windows and macOS because
  its expected edited buffer omitted the original prefix and its shrinkage
  assertion compared the retained action node's Y coordinate to itself. The
  fixture now expects `fmt.tprintf("%s%s", "Brief note", long_note)`, selects
  the complete current buffer, and captures the grown action Y coordinate
  before the shrink edit. Its geometry, identity, text-shaping locality, and
  sizing assertions remain intact.
- Hosted foundation validation passes on the corrected PR head: [Windows
  headless](https://github.com/Carnival-Science/Alicorn/actions/runs/46566520002/job/142366738710)
  and [macOS headless](https://github.com/Carnival-Science/Alicorn/actions/runs/46566514002/job/142366720589).
- Local `odin test ui` and `./tools/test.sh` still cannot compile or prepare
  the UI package because the checkout does not have the pinned `odin-accesskit`
  collection and this environment cannot resolve `github.com` to fetch it. No
  dependency pin was changed.
- Browser WebGPU remains failed on the previously observed baseline
  composition/gradient readback discrepancy; no new layout-specific browser
  failure has been identified.
- The runtime test `test_invalidation_frontier_captures_region_and_changed_outputs`
  reports a 215-byte allocation leak. Running the same test from the unchanged
  base commit reproduces the same 215-byte leak, 83.03 KiB total, and allocation
  origin at `builder.odin:163`; it predates this branch.
- Punks and its pinned Alicorn dependency were left unchanged.

## Follow-up: #276

The Control Gallery (#270) became the consumer this record asked for. It
estimated knob-caption widths from string length, and gave its Oscillator and
Output panels one explicit height because a fit-content Row could not stretch a
child to its sibling. #276 adds two bounded rules in the same tree-shaped style:

- Inside a fit-content Row with `.Stretch` alignment, an auto-height (`-1`)
  Container child is placed at the Row's resolved height. This is a placement
  rule: the Row still measures its height from its children, so there is no new
  measurement dependency.
- `LAYOUT_SIZE_FIT_CONTENT` width on a Row or Column Container measures natural
  width from direct flow children. Auto-width Row/Column descendants inherit the
  rule inside the boundary, mirroring natural height. Child width changes
  propagate through the existing `Width_To_Width` parent-size dependency.
  Retained dirty measurement replays a leaf under a content-width container at
  its authored width, so narrower content shrinks the container as reliably as
  wider content grows it.

General constraint solving remains out of scope.

## Follow-up (original)

This was the requested next step before #276. The bounded width behavior and
fit-content Row stretch were added in that follow-up; the remaining consumer
validation and general constraint-solving work stay separate.

Restore access to the pinned AccessKit dependency, then run the public UI
helper fixture and full `./tools/test.sh` suite. Exercise the same rules in
AliKit and Punks and remove any now-unneeded manual height workarounds. Keep
content-sized width and general constraint solving out of scope unless a real
consumer establishes the need for them.
