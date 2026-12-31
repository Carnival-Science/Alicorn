# Number Field

`alicorn:kit/number_field` is a number that is dragged, stepped or typed. The
application owns the value, its unit and what it does; the component owns the
gesture and the text while it is being typed.

```odin
import nf "alicorn:kit/number_field"

SECONDS := [?]nf.Unit{{"s", 1000}}

event := nf.number_field(ctx, &app.fade_field, "Fade", &app.fade_ms,
	{minimum=0, maximum=5000, step=5, per_unit=2, unit="ms", units=SECONDS[:]},
	key=ui.key_string("fade"))
if event.kind == .Committed { undo_push(app, event.before) }
```

Call `nf.destroy(&state)` when the state goes away: it frees an entry that is
still open.

## Input

| Input | Effect |
| --- | --- |
| Drag to the side | Changes the value after 3 logical units, so that a click is not a change. `per_unit` is what one unit of the drag adds. |
| Shift, Ctrl while dragging | Ten times finer; coarse steps of ten. Either can be pressed or let go midway without a jump. |
| Arrows, Page Up/Down, Home/End | A step (Shift finer, Ctrl coarser), a coarse step, the limits. |
| Double press, Return, Space | Opens the number for typing with its text selected. |
| Return, or leaving the entry | Takes what was typed, if it is understood and in range after clamping. |
| Escape | Takes back the drag or the entry. |

An entry may be a number with a unit (`250ms`, `-3 dB`, `+3st`) or a sum
(`1 s + 20ms`, `(3+4)/2`). `units` says what other units are worth. There are no
names and no functions. What is not understood stays open, marked invalid;
`parse_explanation` has words for the reason.

## Events

`Changed` arrives while a gesture goes on, `Committed` once when it is over, and
`Cancelled` when it was taken back. `before` is the value the gesture began from,
so one drag of any length is one step to undo.

## Your own drawing

`number_field` is made of `begin` and `end`. Draw between them what
`field.drawing` allows; while the entry is open, it draws itself:

```odin
field := nf.begin(ctx, &app.gain_field, "Gain", app.gain, options, key, 88, 24)
if field.kind != .None { app.gain = field.value }
if field.drawing {
	_ = ui.text(ctx, field.text, key="number", decorative=true)
}
nf.end(ctx, field)
```

`field.fraction` is the place in the range, for a bar or a knob. `format` gives
the text for values that a number and a unit do not say, such as "Silent".

## Accessibility

The owner is a `Slider` with its range, its value as shown, and the actions
Increment, Decrement, Set Value and Press; Press opens the entry. An entry that is
not understood has the `Invalid` state.

## Limits

The pointer is neither hidden nor wrapped at the edge of the screen: a long drag
ends there. Headless tests do not prove a physical screen-reader session.

- [Package](../number_field/number_field.odin), [entry](../number_field/parse.odin)
- [Tests](../number_field/number_field_test.odin)
- [Example](../examples/number_field/main.odin)
