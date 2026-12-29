# Issue #143: opt-in layout continuity (target-first FLIP)

**Recorded:** 2026-12-07
**Decision:** **GO** for one narrow opt-in class: direct children of a declared
container that keep their identity, parent and size and move because an
application description committed a new order or membership. **NO-GO** for
anything that changes size, crosses parents or windows, or follows layout the
application did not describe.

## Question

Can retained identity, the previously committed position and one new layout
solve produce a translation for tab moves and row reorders, without measuring,
shaping or negotiating constraints during presentation frames?

It can. Pure movement frames add no description, reconcile, measure or layout
work (`test_continuity_reorder_slides_from_old_position_without_relayout`).

## Design

`ui.motion_continuity(ctx, container)` declares a scope. After each layout
solve the runtime compares every direct child with its anchor from the previous
commit and, for the supported class, adds the difference to the child's
presented translation while keeping its translation target and velocity. It
reuses the #137 response, the #138 owner record, the #140 scheduler and the #144
trace. There is no new clock, scheduler or property.

Storage is one nil pointer on the runtime until a scope exists, then one anchor
per direct child of each scope. A motion owner exists only while a child is
displaced, and is released at rest, so a settled scope uses none of the 1,024
owner slots. An owner the application also holds is not released.

Sync cost is proportional to the direct children of declared scopes on each
layout solve. Scoping a large non-virtualized container pays for every child.

### Coordinate spaces

| Case | Behaviour |
| --- | --- |
| Reference frame | The scope's origin plus its scroll offset (content space). |
| Scroll, including mid-movement | Not movement. The existing residual is kept. |
| Scope or ancestor moves | Not movement. Children travel with it. |
| Nested scopes | Each level carries only its parent-local delta, composed once. |
| Right-to-left | Anchored to the scope's right edge. |
| Clips | The child's own clip travels with it. Ancestor clips, including the scroll viewport, stay. |
| DPI | Deltas are logical units; the renderer snaps as for any translation. Resting output equals a fresh snap build at 1, 1.25, 1.5 and 2. |
| Virtualization | A newly realized row has no anchor and appears at its target. |
| Reparenting | Identity or parent changes snap. There is no handoff token. |
| Layout input | Measurement and allocation never read presented positions. |

### What snaps

A changed size (more than 0.5 logical units); a new or reparented child; layout
without a description (`end_presentation_frame`); a viewport change; an active
splitter, slider or scrollbar drag; Reduced Motion, including turning it on
mid-movement; a disabled child; ending the scope; and a runtime with no motion
clock. A viewport change or drag does not cancel movement already under way,
which keeps settling relative to the new position.

### Input policy

`Target_Static`, unchanged from #91: hit testing, focus and accessibility use
the committed layout at once while paint catches up. A click during movement
lands on what the new layout says is there, not on the sliding pixels. Moving
hit geometry was not prototyped.

## Live layout comparison

The bounded live-layout case is a pane resize: items change position and often
size, text may rewrap, and the user is manipulating the geometry directly. A
translation cannot represent that truthfully, so the prototype snaps
(`test_continuity_does_not_chase_direct_manipulation_or_retained_layout`).
Closing a tab when the remaining tabs widen snaps for the same reason.

## Known visual defects against ordinary snap

These follow from the composition rules and are not fixed:

- Crossing items overlap, and the later sibling in the new order paints over
  the earlier one. There is no lifted or raised layer.
- A sliding child can pass over a neighbour that resized and therefore snapped.
- A removed child vanishes at once while survivors are still closing the gap,
  unless it declares `ui.motion_presence` (#142).
- Items entering a scroll viewport from outside it are clipped by the viewport
  while sliding.
- Backgrounds painted by the container, such as a connected-tab seam, do not
  move with a child.
- A theme, font or density change that moves children without resizing them
  also slides.
- A centred or end-aligned fit-content scope that grows moves with its parent
  instantly, because only parent-local movement animates.

## Evidence and limits

`runtime/motion_continuity_test.odin` covers reorder, rapid retargeting with
position and velocity continuity, insertion and removal, key churn, size and
viewport snaps, scroll and virtual lists, nested scopes, right-to-left, reduced
motion, hit testing, splitter drag, four presentation scales and the tab bar.
Example 09 was built and ran `--motion-validation` on macOS/Metal (Apple M1),
reaching zero active owners at settlement.

Not done: no screen recording or hands-on judgment of feel, so the defect list
above comes from composition rules rather than observation; no Windows or
Linux native run; no dogfood consumer yet. Scratchpad's tab reorder, which today
drives its own translations, is the natural first adopter and the point to
revisit the size-change rule.

## Update, 2026-12-29: Punks as the consumer

Punks uses continuity for the rows of its results, so a sample can be followed
while a similarity ranking changes, and for the split between its folders and
its results. That changed two things here:

- **Size changes can opt in.** A pane that slides aside also changes width.
  `ui.motion_continuity(ctx, container, .Slide)` paints it at its final size from
  its old origin. Snapping stays the default, for the reasons above.
- **A record leaked.** A child moved again before it settled kept its motion
  record for good, because the second move was taken for another holder.
  `test_continuity_retarget_preserves_presented_position_and_velocity` now checks it.

In captured frames, rows without a surface of their own were unreadable where
they crossed. Rows that can cross need an opaque one.

Not covered: moving an element from one parent to another, such as a row into a
header, and moving marks inside one drawing, such as the points of a map.
