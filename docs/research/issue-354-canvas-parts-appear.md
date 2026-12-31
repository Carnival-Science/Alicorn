# Issue #354: parts of a canvas appear and pulse without being described

**Recorded:** 2026-12-31
**Decision:** **GO**, experimental: `show=` on `ui.canvas_part_push` and `ui.canvas_part`, with
`ui.canvas_part_reveal` and `ui.canvas_part_pulse`. See the [reference](../reference.md#canvas-parts).

**Question.** Can a drawing in a canvas have an entrance and a repeated pulse that Alicorn
keeps the time of, with no description during it?

## What it is

A part is new when the canvas had none of that number before. Then it goes from one look
(opacity, scale, offset) to another, once, after its own delay, and slows down towards the
end. With `every` it does so again and again. Alicorn has the moment it began; the
application says only what it looks like and how long it takes.

## Decisions

- **The application stays the designer.** Which part comes when is a delay for each part:
  Punks takes the distance from the reference, and a little of the identity of the sound.
  There is no notion of a stagger, a centre or a ring here.
- **A pulse is ended by describing it without `every`.** What is on its way is finished at
  the pace given then. Cut off, a ring would vanish in the middle.
- **An entrance is for what is new.** A list that is ranked anew keeps its parts, so they
  move and do not flash.
- **The canvas is built again for each frame**, on the CPU, while anything is shown. An
  entrance lasts under half a second. Round shapes are made at their size at the time,
  so that a line around one does not get thicker; the rest is stretched.
- **Pointer and assistive technology** have the final places from the start.

## Measured

Punks with 6,000 sounds and 200 matches on the map, a debug build in the test host with its
own checks included, one machine, five searches: a frame of the entrance took 2.7 to 3.3 ms in
the mean of a search and 5.0 ms at worst, for the whole window. The GPU is not in it. Nothing
is requested afterwards.

## Found on the way

A canvas that stays but is no longer said to show anything kept its number from
`ui.motion_travel`, so a picture could not travel on from it. It lets go of it now.

## Not checked

Thousands of parts that come in at once, and a display at more than 60 Hz.

There is one consumer, so this stays experimental.
