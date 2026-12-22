# Decision: overflow as a container property

Date: 2026-12-14  
Status: implemented for Rows, Columns and Panels

## Intent

Overflow is a natural property of a layout container. Scrolling is the runtime
behavior that implements that property. Authors should be able to choose
visible, clipped, or scrollable contents without learning the retained scroll
machinery, while sizing continues to decide the container's viewport.

## Decision

Add a typed `ui.Overflow` vocabulary with `Default`, `Visible`, `Clip`,
`Scroll_X`, `Scroll_Y`, and `Scroll_Both` on lexical and explicit Rows and Columns.

Scrolling lowers to the existing retained `.Scroll_Region` with automatic
content measurement, clipping, keyboard focus, scrollbars,
wheel routing, nested scrolling, and a named semantic Scroll View. It does not
create another scroll system or add fields to ordinary runtime nodes.

The generated Scroll Region uses the same source identity component (`container`)
as an ordinary Column. A keyed owner therefore retains its `Node_ID` when
overflow changes; its children keep their parent identity and retain their own
IDs. A kind transition still triggers the existing reconciliation work.

## Sizing and state contract

Overflow does not assign size or growth. The existing Column sizing arguments
remain authoritative, and Columns accept the existing typed `Sizing` declaration
for bounds such as `max_height`:

| Sizing | `.Scroll_Y` behavior |
| --- | --- |
| Fit content | Grows to the measured content extent, subject to min/max bounds |
| Fixed height | Uses that height as the viewport |
| Positive `grow` | Receives the parent's ordinary remaining-space allocation |
| Maximum height | Grows naturally up to the maximum, then scrolls excess content |

Unlike `scroll_column`, `column(overflow=.Scroll_Y)` does not imply `grow=1`.
Authors can keep `scroll_column` when its remaining-height default and custom
`line_height` are useful.

The existing Scroll Region owns offset behavior. Resize preserves the offset
when possible and clamps it to the new extent. Content growth preserves it;
content shrink clamps it. Disabling scrolling changes the owner back to an
ordinary Container and resets scroll offsets. Re-enabling scrolling starts at
zero. Descendant identities and descendant focus survive. If the Scroll View
itself had focus, normal focus validation moves focus to a valid fallback when
scrolling is disabled. A scrollbar drag is canceled when its owner stops being
a Scroll Region.

## Compatibility

- `.Default` preserves the current `clip` behavior.
- `.Visible` means no clipping. `clip=true` with `.Visible` is a hard error.
- `.Clip` enables clipping; combining it with `clip=true` is harmless.
- `.Scroll_Y` owns its viewport clip; legacy `clip=true` is redundant and
  accepted.
- The API cannot distinguish omitted `clip` from an explicitly supplied
  `clip=false`; no diagnostic is promised for that case.
- `scroll_column` and lower-level `scroll_region_begin/end` remain available.

## Phases

| Phase | Work | Status |
| --- | --- | --- |
| M0 | Set overflow, sizing, compatibility, identity, and state rules | Complete in this decision |
| M1 | Vertical overflow on Columns; lexical/explicit parity, semantics, dynamic identity, sizing, and focus behavior | Implemented; full Windows suite and example builds pass |
| M2 | Measure natural horizontal content width; define finite constraints, grow, stretch, padding, gaps, and text wrapping | Implemented in horizontal Scroll Regions |
| M3 | Add horizontal and both-axis scrolling to Rows and Columns; make scrollbar measurement converge deterministically | Implemented for both scope forms |
| M4 | Add Panel overflow while preserving its surface, shape, material, backdrop, and identity | Implemented |
| M5 | Compatibility and performance acceptance across ordinary, nested, and scrolling layouts; independent consumer dogfood | Not started |

## M5 Windows validation update

[Detailed Windows results](../validation/overflow-m5-windows.md) identify a
rounded-panel clipping blocker. The [follow-up](../validation/overflow-m5-follow-up.md)
reproduces it on an ordinary panel on master and records the AccessKit
window-selection diagnosis. M5 remains open.

## M5 preliminary Windows baseline

On Windows, baseline master c0dc9cdf and candidate f8dde72 ran the full
`tools/test.ps1` suite with Odin dev-2026-12-nightly 709b1cf and the same
AliKit checkout. Both passed. The ten reported leak entries match by size,
allocation site and count across the two runs. These include three allocations
from SDL diagnostics totaling 320 KiB, six capture JSON allocations totaling
73 bytes, and one 215-byte builder allocation. They remain unresolved.

Both headless 10,000-node idle runs reported zero allocations, layout visits
and GPU submissions over 10,000 unchanged frames. The runs overlapped, so
their wall-clock timings are not comparable. This check does not establish
performance parity for active layout, resizing or scrolling. M5 remains open
for the requested controlled benchmarks, visual and consumer validation.

## M4 implementation

Panels keep their existing semantic surface and child parent. Enabling overflow
configures that same retained owner as a Scroll Region after opening the surface.
The surface recipe remains attached to the owner for painting. No wrapper is
created. The existing scroll layout, input routing and scrollbar code handle
the contents. Disabling scrolling restores the ordinary container.

The panel regression checks lexical and explicit scopes, rounded surface
metadata, child identity, both scrollbars and offset preservation across modes.
Native visual and performance acceptance remains in M5.

## M3 implementation and evidence

Measure the natural width before height. On a horizontally scrollable axis,
use the larger of that width and the viewport for both measurement and
placement. Unconstrained text stays on one line. An authored width or maximum
can still wrap it. Fit height includes the horizontal bar when needed.

The existing scrollbar resolver starts from the unreserved viewport each
layout. If a vertical bar reduces the available flow width, measure height
again at that width before placement. No follow-up frame is scheduled to
correct the bars. Retain offsets on shared axes and cancel a drag if its bar
disappears.

[UI tests](../../ui/ui_authoring_test.odin) exercise both directions.
In a 120 × 100 container, either 121 × 99 or 119 × 101 content leaves a
108 × 88 viewport. Returning to 120 × 100 removes both bars in one frame.
The next phase must preserve the Panel surface and descendant identity.

## M2 implementation and evidence

The [horizontal Scroll Region](../reference.md#collections-and-panes) reuses
fit-content width measurement. Layout measures children at their authored
constraints, then allocates against the larger of the viewport and natural
extent. This keeps growth finite and viewport sizing independent.

On Windows amd64 with Odin dev-2026-12-nightly 709b1cf, 706 runtime tests
passed. The nested Row measured 211 units inside a 150-unit viewport.
Removing a text width cap initially left a stale wrapped width of 89.66.
Replaying natural measurement restored 438.99. A settled repeat added zero
measure executions and zero shape requests. Node and Description stayed at
2,024 and 728 bytes respectively. See
[the regression fixtures](../../runtime/auto_scroll_width_test.odin).

## M1 evidence

The vertical implementation reuses `scroll_region_begin` and the retained
scroll layout, input, focus, and semantic paths. Regression tests cover legacy
clip behavior, conflicting settings, fixed/fit/max/grow sizing, nested regions,
the Scroll View semantic action, source identity and descendant focus across
mode changes, content-shrink clamping, scroll reset, pointer-capture
cancellation, and lexical/explicit parity. The form example now uses
`column(overflow=.Scroll_Y)`. On Windows, `tools/test.ps1` passed, the UI package
reported 99 passing tests, and `tools/build_examples.ps1` built all examples.

No performance benchmark or native visual capture has been run for this
change. The ordinary-container cost and scrolling workloads remain in M5.
