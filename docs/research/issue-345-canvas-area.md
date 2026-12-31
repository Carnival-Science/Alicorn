# Issue #345: select an area of a canvas

**Recorded:** 2026-12-31
**Decision:** **GO**, experimental: `area` in `ui.canvas_targets`. See the
[reference](../reference.md#canvas-area).

**Question.** Can a person draw around marks that Alicorn knows of, with the gesture, the
outline and the geometry in Alicorn, and what is selected in the application?

## Decisions

- **The middle of a mark counts, not its whole shape.** A person draws around what they
  see the middle of, and half of a small marker inside is a coin toss otherwise. A
  timeline of long clips may want any overlap. There is no such consumer, so there is no
  option for it.
- **The outline is not a description.** It is painted over the window from the points
  kept, as a drag preview is. The display list is put together again for a movement;
  the canvas under it keeps its geometry.
- **One event, at the end.** `live` is for an application that marks or counts what is
  inside while it is drawn. It is told only when that is something else.
- **Beyond the edge** the outline goes on and is cut to the canvas. Nothing scrolls or
  pans by itself: the consumer zooms first. What is out of sight is not selected, since
  the person did not see it.
- **Shift adds, and Ctrl or Cmd takes away**, by what was held at the press. Where a plain
  drag has another meaning, `with_modifier` asks for one of them.
- **A press with a modifier that does not move is a click.** It is held back until that is
  known, and then told whole, so that Shift and a click on a mark can still mean
  something.
- **Without a pointer: a distance as a number.** Going to the nearest mark in a direction and
  adding it takes a key for each mark. "All within 15" is one number, says the same
  thing as drawing a circle, and can be made larger and smaller.
- **What is announced** is a sentence in the application's words, so it is the
  application's live region, once at the end.

## Measured

A debug build in the test host, with 1,000 marks in one canvas and 200 movements over most
of it. The time is that of a whole turn, with the host's own checks:

| | Each movement | Descriptions |
| --- | --- | --- |
| Rectangle | 0.3 to 0.5 ms | 0 |
| Rectangle, `live` | 0.3 to 0.4 ms | 20 |
| Free outline, of 200 points at the end | 0.35 to 0.5 ms | 0 |
| Free outline, `live` | 0.7 to 0.9 ms | 94 |

The outline is a polyline tessellated again for each movement, 3,051 vertices at the end.

## Consumer

Punks: draw around a neighbourhood of similar sounds, and the list shows only those. One
consumer, so this stays experimental. A timeline or node editor would tell whether shapes
that overlap, and scrolling at the edge, are needed.
