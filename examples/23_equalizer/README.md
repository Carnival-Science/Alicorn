# Equalizer

A frequency response drawn with the experimental `ui.canvas`.

```sh
./tools/run.sh examples/23_equalizer
./tools/test.sh examples/23_equalizer
```

`response` describes a grid, a curve and four markers from the gains the sliders
change. The program keeps no geometry, no copy of a theme color and no window size.
Alicorn redraws the canvas when the commands differ, and the
[stale check](../22_state_and_reuse/README.md) covers it like any other control.

- `ui.canvas_inset_push` keeps a 10-unit margin at every window size.
- **Show mids** zooms with one transform. The clip cuts the curve at the edge.
- The sliders carry the keyboard and accessibility behavior. A canvas has none.

See [described drawing](../../docs/reference.md#described-drawing-experimental) for
the limits.
