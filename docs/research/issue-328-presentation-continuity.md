# Issue #328: presentation continuity between places

**Decision:** GO for canvases, experimental, as `ui.motion_travel`. NO-GO, still, for
moving a live node to another parent. December 2026. This also answers #338, which
asked for travel by painting alone.

## The question

In Punks, Find similar replaces the folder by a list of matches, a map and a
comparison. The chosen sound was a row and becomes side A of the comparison. Before,
the row faded and a panel came in from the right, and the person had to find the
sound again. Can the picture go from one place to the other, without a runtime in
which nodes change parents?

## Ways compared

| Way | What it needs | Verdict |
| --- | --- | --- |
| Crossfade with `ui.motion_presence` | Nothing new | It works and says nothing: one thing goes, another comes, 700 px apart. Kept as the fallback. |
| The old picture flies on (an exit with a target) | The exit already owns the old paint; it needs the arriving node hidden, then swapped | The swap shows. A 26 px thumbnail of bars and a 72 px waveform are different drawings. |
| **The new picture starts at the old place** | One rectangle, remembered over one update | Taken. |
| Reparent the live node | Identity across parents, and rules for state, focus, clip, layout and reuse | Not needed for this. Nothing here has state that must survive the move. |

## How it works

`runtime/motion_travel.odin`. The application gives each canvas a number for what it
shows. Before reconciliation, the rectangle in which each was last painted is noted,
with whether that canvas leaves or now shows something else. After layout, a canvas
that arrived with a number whose canvas left starts from that rectangle. The rest is
one response from 1 to 0 on the motion clock and policy that everything else uses.

- **No resource changes hands.** The new node paints its own drawing. WebGPU already
  scales and places each drawing by an instance, so the vertices are built and
  uploaded once, at the final size.
- **Input, focus and accessibility never travel.** The new node has its final place
  from its first description. The old one is gone.
- **Clip.** A pane that clips, as every list does, would cut the picture off at its
  edge. While it travels it is painted last, clipped by the window alone.
- **Interruption.** What is travelling is remembered where it is at that moment, so
  going back starts from there. It starts from rest, with no velocity carried over.
- **It fails closed** to the crossfade: the other canvas stays; two canvases had the
  number; less than half was in view; the viewport changed; a cut; Reduced Motion;
  more than 16.
- A canvas that stays but shows something else takes part too. In Punks, "Use B as
  reference" moves B's waveform to A's place.

## Evidence

`runtime/motion_travel_test.odin`: the first frame is the old rectangle exactly, one
command is painted and it is last; it grows and goes on in each frame; it settles
under its own clip with no activity left; it turns back from midway; each case that
must not travel does not; it ends with its node and with a resized window; nothing is
kept. In Punks, a test follows the reference to the comparison and back, and captures
70 ms into both changes are part of the design review.

The application's part is one line for each of the two canvases.

## Limits and what is next

- Canvases only. Text would be scaled, and a layout that follows would be laid out in
  every frame.
- The SDL_GPU renderer moves the drawing and does not scale it. WebGPU, which Punks
  uses, does both.
- A picture painted above everything also passes over a dialog, if one opens in the
  same update.
- Between table and map the marker is part of one large drawing, and has no canvas to
  start from. That needs places inside a canvas (#339, #340).
- Whether people follow the sound better has not been tested with people.

#328 stays open for its other half: a live control whose state must survive a move,
such as a deck that becomes compact while its waveform is dragged. No consumer has
that yet.
