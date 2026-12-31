# Issue #339: what a canvas draws can be pointed at

**Recorded:** 2026-12-31
**Decision:** **GO**, experimental: `ui.canvas_targets`, `ui.canvas_target` and
`ui.canvas_event_next`. See the [reference](../reference.md#canvas-targets).

**Question.** Can thousands of drawn objects be hovered, pressed, dragged and reached
by keyboard and assistive technology without a retained node for each?

## Consumers

| | Punks's map of similar sounds | [Equalizer](../../examples/23_equalizer/README.md) |
| --- | --- | --- |
| Targets | Every match, and the line between two | Four band handles |
| Coordinates | Logical units, moved by its own zoom | Shares of a zoomed, inset axis |
| A drag | On the ground, moves the map | On a handle, sets a gain |
| Current target | The selection of a separate process | A field in the application |
| Took out of the application | Nearest search, line distance, press, drag and capture state | |
| Got for it | Arrow keys on the map, Escape cancels a drag, names for a screen reader | The same |

They decided these points:

- **Targets are described with the drawing** and resolved like it. A second description
  of the places would have to repeat every transform.
- **The nearest is meant**, not the topmost box. In a cluster markers overlap, and the
  one whose center is nearest is what a hand aims at. `layer` decides what is left.
- **Identity is a number of the application.** Punks ranks its sounds again while the
  pointer is over one; hover and a press stay with the sound.
- **The current target is proposed, not kept.** Punks's selection is confirmed by its
  backend, so an event asks and the next description says.
- **Events are read before drawing**, so that a map that is dragged is drawn where it
  now is, in the same turn.
- **A press always keeps the pointer.** Both consumers need it, also for the ground.

## Cost

`benchmarks/canvas_targets`, headless, optimized, medians on one Windows machine;
middle of three runs. A window of 1600 x 900 with small squares spread over it.
"Describe" is the whole window again with nothing changed. "To another" is from the
pointer event to a finished description that shows it.

| Objects | Drawn only | With targets | In a region | A button for each |
| --- | ---: | ---: | ---: | ---: |
| 200, describe | 3.6 탎 | 7.2 탎 | 1.6 탎 | 41 탎 |
| 200, to another | | 12 탎 | 6.2 탎 | 5.6 탎 |
| 1,000, describe | 10.5 탎 | 22 탎 | 1.6 탎 | 229 탎 |
| 1,000, to another | | 39 탎 | 6.4 탎 | 15 탎 |
| 10,000, describe | 103 탎 | 194 탎 | 1.7 탎 | 7,684 탎 |
| 10,000, to another | | 202 탎 | 9.2 탎 | 412 탎 |
| 100,000, describe | 943 탎 | 3,127 탎 | 1.7 탎 | not run |
| 100,000, to another | | 3,218 탎 | 33 탎 | not run |

- Retained nodes: 3 with targets at up to 10,000 objects and 5 at 100,000, which need
  three canvases to draw; 10,001 with buttons.
- The first description of 10,000 takes 2.1 ms with targets and 55 ms with buttons.
- Finding the target under the pointer takes 0.4 to 6.6 탎. It looks in a grid that is
  made at the first pointer event after the targets or the size changed.
- The buttons draw nothing for hover, so theirs is only the search and routing. The
  canvases draw a ring in a second canvas.
- Up to about 10,000 nothing special is needed. Beyond that put the drawing in a
  region and what the pointer changes in a canvas over it. Then the drawing is not
  described, compared or uploaded for the pointer.

These are CPU times without a GPU, and one machine.

## Accessibility

One list with the count of all targets, of which the current one and eight on each side
exist as items. The rest are reached by moving the current one, as in a virtual list.
The items leave with the canvas: the runtime keeps a list's selected row when its view
goes, and that rule left one marker behind until it was excepted.

Not checked: a real screen reader.

## Not included

- Choosing several by a rectangle or lasso (#345), animated places (#340) and drags to
  other applications (#343).
- Text on the canvas. Names are controls over it.
