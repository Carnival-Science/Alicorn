# Review: scroll behavior as container overflow

Date: 2026-12-14
Historical recommendation: keep `ui.scroll_column`; defer a general `Overflow` property.

This review predates the owner's decision to pursue overflow as an expressive
container property. Its implementation risks remain relevant; the accepted
contract and phased plan now live in
[`docs/decisions/overflow-properties.md`](../decisions/overflow-properties.md).

The proposal has a sound UI vocabulary: authors think of clipping and scrolling
as overflow behavior on a bounded box. But Alicorn currently models a scroll
viewport as a retained, focusable input owner. Replacing the helper with one
property across rows, columns, and panels would couple three different runtime
shapes and add axis and state-transition rules before a second application
consumer needs them.

## What the current helper means

`ui.scroll_column` is a small wrapper around the existing retained scroll
region. It creates a `.Scroll_Region` with vertical axes, automatic content
height measurement, clipping, keyboard focus, and a default `grow=1` when height
is unspecified. It reuses Alicorn's scroll state, wheel routing, focus handling,
scrollbar, and nested-scroll behavior; there is no second scrolling subsystem.
The public helper is in `ui/ui.odin`; viewport creation is in
`runtime/layout_widgets.odin`, and the measured extent is handled by
`runtime/layout_measure.odin` and `runtime/layout.odin`.

Ordinary `ui.row` and `ui.column` create `.Container` nodes. Their `clip` option
sets `Layout_Style.clip`; it does not create scroll offsets or a focus owner.
`ui.panel` creates a surface node with fill, shape, stroke, material, and optional
backdrop effect. Those are meaningfully different responsibilities.

The lexical and explicit end calls are not themselves a blocker: a scroll
region's end delegates to `container_end`, and the existing explicit scope
validator can close that one retained node. The harder cases are horizontal
content measurement, panels that must both paint and scroll, and changing modes
while preserving state.

## Alternatives considered

| Option | Benefit | Cost or failure mode | Decision |
| --- | --- | --- | --- |
| Keep `scroll_column` | One call expresses vertical scrolling, focus, automatic height measurement, and remaining-height sizing. | A specialized name remains beside `column`. | Keep for now. |
| Add `.Scroll_Y` to `column` only | Uses a composable property and can lower to the same Scroll Region. | It is a partial overflow model; `line_height` becomes a column-only option, the default fit-content/grow rules do not provide a viewport, and toggling modes at one keyed call site changes the retained node kind. | Revisit only if multiple consumers need this form. |
| Add a full enum to `row`, `column`, and `panel` | One vocabulary can describe visible, clipped, and scrollable content. | It touches six lexical/explicit APIs and their shared openers. Rows need automatic content-width measurement, which Alicorn currently lacks. Both-axis scrolling needs a defined text-wrapping rule. A scrolling panel needs either a second retained Scroll Region under its painted surface or new surface behavior on Scroll Region; the former adds scope/identity/semantics work, the latter changes the renderer contract. | Too broad for this use. |
| Replace `clip: bool` with the enum | Removes two ways to say clip. | Existing `clip=true` callers need compatibility or a breaking migration; a default sentinel and a rule for conflicting old/new arguments are still required. | Not justified by one vertical-scroll use. |
| Make ordinary containers scroll automatically on overflow | Minimal call-site syntax. | It changes today’s predictable fit/grow behavior, makes focusability and scroll ownership implicit, and can introduce scrolling where callers expected clipping or visible overflow. | Reject. |

There is no rendering-performance win in replacing the helper with an enum that
dispatches to the same `scroll_region_begin`: both descriptions produce the
same retained `.Scroll_Region`. The possible gain is naming consistency, while
the broad version adds measurement, surface, and state-transition policy.

## Compatibility and retained state

The `clip` boolean exists on `row`, `column`, and `panel`, and on their explicit
begin forms. A future enum would need to keep that source contract or take a
breaking API change. If both remain, Alicorn must define what happens when a
caller supplies both; an implicit precedence rule would make the API harder to
reason about.

The scroll extent is asymmetric today. `scroll_region_begin` supports automatic
vertical content measurement, including wrapped children, but horizontal
content width is explicit. Therefore `.Scroll_X` on a row is not just selecting
an existing axis; it also needs an automatic width-measurement path. `.Scroll_Both`
must settle whether text wraps to the viewport or contributes its unwrapped
width.

Changing a keyed node from `.Container` to `.Scroll_Region` also changes its
runtime kind. Reconciliation cancels kind-owned transitions and copies offsets
from the new description. The scroll helper seeds that description from the
previous Scroll Region; an ordinary container does not. A dynamic overflow
toggle therefore needs a deliberate policy for preserving or resetting the
offset, plus focus and accessibility tests. The current helper keeps one node
kind for its lifetime. The kind-change and offset assignment are handled in
`runtime/reconcile.odin`.

## Accessibility finding and correction

The review found that the new helper set `focusable=true` and retained the
label, but did not publish a semantic Scroll View. An `examples/02_form` test
query for the named role failed before the correction. The helper now publishes
its label as `.Scroll_View` with the supported `.Focus` action. The same test
invokes that action and verifies that it focuses the actual retained scroll
owner. This makes the helper's accessibility contract visible in Alicorn's
semantic tree; physical screen-reader behavior still needs platform validation.

The W3C CSS model is a legitimate precedent for an overflow property: it defines
`overflow`, `overflow-x`, and `overflow-y` for boxes and treats scrolling as a
scroll container with a viewport. [CSS Overflow Level 3](https://www.w3.org/TR/css-overflow-3/)
does not establish that it is the best API for every retained UI runtime.
Flutter documents the other useful precedent: compose a `SingleChildScrollView`
around a `Column`, and explicitly manage the constraint conflict between a
growing column and an unbounded scroll axis. [Flutter `SingleChildScrollView`](https://api.flutter.dev/flutter/widgets/SingleChildScrollView-class.html)
The [W3C keyboard-accessibility rule](https://www.w3.org/WAI/standards-guidelines/act/rules/0ssw9k/)
also makes focusability part of scroll behavior, not just styling.

## Evidence and revisit condition

The compact form test now covers a 430 × 240 window at 1.5× text, its semantic
Scroll View and Focus action, wheel scrolling, a resize to 430 × 220 with the
same retained offset, and the fixed Reset action staying visible and usable.
The Control Gallery test covers focused Down/Page Down/Home, dragging the real
scrollbar thumb, and nested wheel handoff from the inner scroll region to the
outer page.

Revisit a shared property when a second independent application needs ordinary
row/column overflow with the same focus and state contract. Start with one
axis and one container kind, prove sizing and state transitions, then extend
only if the next consumer needs it. Keep panel overflow separate until it can
preserve the panel's existing surface identity and paint options without
inventing a second scope framework.
