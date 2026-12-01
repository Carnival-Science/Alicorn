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

Content-sized width remains out of scope. Leaf `Custom_Surface` products do not
contain layout children; `surface_begin` is a semantic surface over an ordinary
Container and participates in these rules.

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

The composition fixture also verifies stable keyed identities and equality with
a fresh runtime after reflow. Existing runtime coverage verifies min/max
normalization, wrapped-text dependency tracking, nested scroll input chaining,
and ordinary Row stretch outside fit-content subtrees.

## Validation

- The new regression was run red on the base: nested auto-height Row measured
  as a generic one-line box, and later content shrink did not reduce the panel.
- After the change, the full runtime package passed: `odin test runtime`, 568
  tests.
- `./tools/test.sh` could not complete dependency preparation because the
  environment could not resolve `github.com` while fetching
  `odin-accesskit`. The focused runtime suite ran from already available
  dependencies.

## Follow-up

Run the repository-level test script once dependency access is available and
exercise the public UI `panel`/`column` helpers with the same conformance
fixture. No general layout API expansion is needed for this fix.
