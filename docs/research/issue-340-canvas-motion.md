# Issue #340: parts of a canvas move without being described

**Recorded:** 2026-12-30
**Decision:** **GO**, experimental: `ui.canvas_part_push` and what goes with it. See the
[reference](../reference.md#canvas-parts).

**Question.** Can what is drawn inside one canvas go from one place to another by a motion
target that is kept, as `ui.motion` does for a node, with no description during it and no
upload of geometry that is the same?

## What it is

A part is a number and a place. When a description has a part somewhere else, two
vectors are kept for it: how far it was from there, and how fast it was going. On a
critically damped spring, which is the one the rest of motion uses, what is left at any
time is

    offset * (1+wt)e^-wt + speed * te^-wt

so the two factors are the same for every part. The vectors are uploaded once, with the
vertices. A frame costs two numbers in the instance of the drawing.

A third place in the middle of the way takes the offset and speed at that moment as the
new ones. That is the exact continuation, so parts that are described in different
canvases at different times still agree.

## Decisions

- **One clock and spring for a canvas**, not one for each part. All of them are given new
  vectors whenever any place changes.
- **The pointer means what is seen.** For elements it is the final place, since they
  are few and their motion is short in distance. Marks cross the whole canvas and each
  other, and a person who presses a moving one means that one. While parts move, all
  targets are searched and the index by place is not used.
- **Everything else is by the final place:** arrow keys, bounds for assistive
  technology, the stale check. Those compare what was described.
- **A line between two parts is built again for each frame.** Its direction changes, so no
  sum of two vectors gives its outline. Kept to a small canvas over the many, that is a
  few hundred vertices. A drawing without such a line never does it.
- **Only movement.** Scale and opacity were in the question. The consumer needs
  neither: a sound keeps its size, and one that appears belongs where it is. It came to need
  both for what is new: see [#354](issue-354-canvas-parts-appear.md).
- **Movement by hand is not eased.** The application says so with `moves=false`, because
  only it knows why a place changed.
- **Another size of the canvas puts all in place.** Otherwise a window that is resized would
  leave every mark behind its edge.

## Measured

One machine, a debug build, in the test host with its own checks included:

| 5,000 marks in one canvas | |
| --- | --- |
| Describing and building the change | 6.6 ms, once |
| Uploads for the change | 1 |
| A frame of the movement, on the CPU | 1.0 ms |
| Uploads and descriptions during it | 0 |

`test_moving_parts_look_like_parts_described_there` compares a frame in the middle with
the same marks described at those places: on WebGPU and SDL_GPU at 100% and 150% no
channel differs by more than 3 of 255. SDL_GPU moves the vertices on the CPU and uploads
them for each frame.

## Found on the way

- A blurred backdrop over a moving canvas would have kept its first picture: its cache went
  by the revision of the geometry, which no longer changes. The two factors are now part of
  that key in both renderers.
- The names of the marks were cut off, since a control's clip stayed where the control
  ends. What follows a part takes its own clip along.

## Consumer

Punks's map of similar sounds, when it measures something else, is fitted or zoomed by a
key: up to a few thousand sounds, the rings of A and B on a canvas over them, a line
between the two and three names. There is one consumer, so this stays experimental.

## Not checked

A display at more than 60 Hz, and a real screen reader during a movement.
