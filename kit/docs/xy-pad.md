# XY Pad

`alicorn:kit/xy_pad` sets two values with one point: brighter or darker across,
longer or shorter up. The application owns both values and what follows from a
change.

```odin
import xy "alicorn:kit/xy_pad"

axes := [2]xy.Axis{
	{name="Brightness", low="Darker", high="Brighter", minimum=-1, maximum=1, step=0.05, decimals=2},
	{name="Length", low="Shorter", high="Longer", minimum=-1, maximum=1, step=0.05, decimals=2},
}
event := xy.xy_pad(ctx, &app.pad, "Sound", &app.lean, axes, key=ui.key_string("lean"))
```

The first axis goes across and the second up. Call `xy.destroy(&state)` when the
state goes away.

## How it is operated without a pointer

No role in UI Automation, AT-SPI, NSAccessibility or ARIA has two values. So the
pad is one plane and two numbers:

- The **plane** takes the keyboard. All four arrows move the point, Shift finer and
  Ctrl coarser, and Home puts it where the axes rest. It is a named `Group` whose
  description says both values: "Brightness 0.30, Length -0.20".
- **Each axis is also a [number field](number-field.md)** under the plane, a
  `Slider` with its own range and actions. This is how assistive technology sets
  one value and hears it, and how anyone types an exact one.

A plane that leaves its fields out is not accessible. If you draw your own with
`plane_begin`, put an `axis_field` for each axis near it.

## Input and events

Drag moves the point at once, from wherever it is pressed. A double press goes to
`rest`. Escape takes a drag back. Events are those of the number field, with two
values: `Changed`, `Committed` with `before`, `Cancelled`.

## Your own drawing

```odin
plane := xy.plane_begin(ctx, &app.pad, "Sound", app.lean, axes, key, 180, 180)
if plane.kind != .None { app.lean = plane.value }
draw_neighbours(ctx, plane.at) // 0..1 from the top left
xy.plane_end(ctx, plane)
_ = xy.axis_field(ctx, &app.pad, 0, &app.lean, axes)
_ = xy.axis_field(ctx, &app.pad, 1, &app.lean, axes)
```

- [Package](../xy_pad/xy_pad.odin), [tests](../xy_pad/xy_pad_test.odin)
- [Example](../examples/xy_pad/main.odin)
