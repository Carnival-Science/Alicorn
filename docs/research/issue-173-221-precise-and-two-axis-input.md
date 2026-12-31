# #173 precision scrubbing and #221 two-axis control

**Decision:** GO for both, as AliKit components built on what `alicorn:ui` already
has. No runtime primitive was needed. December 2026.

## What was missing

The control gallery had made its own knob and pad
(`examples/08_control_gallery/rotary.odin`), and Punks had a volume slider and a
waveform selection without figures. Each had a drag, and each lacked something: a
threshold, so that a click does not change the value; Shift taking effect in the
middle of a drag without a jump; Escape; a typed value; or any way in without a
pointer. That is behaviour, and it is the same whatever the number means.

## Number Field

The framework side has the gesture, the entry and one event per gesture with the
value from before it. The application has the unit, the range, the format and the
undo history. Findings that shaped it:

- Shift and Ctrl change what the *next* movement is worth. Scaling the whole
  distance from the press makes the value jump when the key goes down.
- The unrounded value is kept for the drag. Rounding at each event loses slow
  movements altogether.
- An entry closes in the description after the one that takes it: the node whose
  text event is being answered must still be there.
- Entry text is a sum with units rather than an expression language. `1 s + 20ms`
  is useful; names and functions would need rules about what they refer to.

Punks uses it for the volume in decibels and the ends of a selection in
milliseconds. Its slider stays: a coarse sweep and an exact figure are two uses.

## Two axes

No platform accessibility API and no ARIA role has a value of two numbers. Three
ways out were considered:

| Way | Verdict |
| --- | --- |
| One slider that changes meaning with a modifier | The spoken value is half of the truth, and the modifier must be explained. |
| A custom role with a value text | Screen readers read it and offer no way to change it. |
| **A plane, and a real slider for each axis** | Taken. The plane is quick for those who see it and for the keyboard; the sliders say and set one value at a time. |

The plane is a `Group` whose description says both values, with four-arrow
movement, and the fields are Number Fields. The cost is that a pad has three Tab
stops.

## Limits

Headless semantics are tested, a physical screen reader is not. The pointer is
not wrapped at the edge of the screen in a long drag; that needs a relative pointer
mode in the hosts, and no consumer has needed more range than Shift gives.
