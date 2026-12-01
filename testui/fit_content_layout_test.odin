package testui

// #276 through the public ui API: a knob column sized by its centred captions,
// and two side-by-side panels sharing the taller one's height. Every step is
// compared with a freshly opened handle describing the same state.

import "core:fmt"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Fit_Layout_App :: struct {
	value: string,
	readings: int,
}

fit_layout_render :: proc(app: ^Fit_Layout_App, ctx: ^ui.UI) {
	if ui.row(ctx, key="band", height=alicorn.LAYOUT_SIZE_FIT_CONTENT, gap=12) {
		// Oscillator: a knob column whose width follows its captions.
		if ui.column(ctx, key="oscillator", height=-1, grow=1, padding=8, gap=6) {
			if ui.column(ctx, key="knob-column", width=alicorn.LAYOUT_SIZE_FIT_CONTENT, align=.Center, gap=4) {
				_ = ui.box(ctx, key="knob", width=56, height=56)
				if ui.row(ctx, key="label-row", justify=.Center) { ui.text(ctx, "Frequency", key="label") }
				if ui.row(ctx, key="value-row", justify=.Center) { ui.text(ctx, app.value, key="value") }
			}
		}
		// Output: taller content; the oscillator panel stretches to match.
		if ui.column(ctx, key="output", width=120, height=-1, padding=8, gap=6) {
			for index in 0..<app.readings {
				_ = ui.box(ctx, key=ui.key_u64(u64(index+1)), width=100, height=24)
			}
		}
	}
}

fit_layout_bounds :: proc(h: ^Test_Handle(Fit_Layout_App), key: string) -> alicorn.Rect {
	id, ok := alicorn.node_by_key(h.runtime, alicorn.key_string(key), .Container)
	if !ok { id, ok = alicorn.node_by_key(h.runtime, alicorn.key_string(key), .Text) }
	if !ok { return {} }
	info, _ := alicorn.node_info(h.runtime, id)
	return info.bounds
}

fit_layout_text_lines :: proc(h: ^Test_Handle(Fit_Layout_App), key: string) -> int {
	id, ok := alicorn.node_by_key(h.runtime, alicorn.key_string(key), .Text)
	if !ok { return 0 }
	return alicorn.text_node_line_count(h.runtime, id)
}

@(test)
test_fit_content_knob_column_and_stretched_band_track_values :: proc(t: ^testing.T) {
	app := Fit_Layout_App{value="440 Hz", readings=6}
	h, status := open(&app, fit_layout_render, width=640, height=400)
	if !testing.expect(t, status == .Ok, "the fit layout fixture should open") { return }
	defer close(&h)

	values := [?]string{"440 Hz", "490 Hz", "530 Hz", "580 Hz", "1040 Hz", "5 Hz", "a considerably wider reading", "110 Hz"}
	readings := [?]int{6, 6, 2, 2, 8, 3, 3, 6}
	for value, index in values {
		app.value = value
		app.readings = readings[index]
		alicorn.invalidate_root(h.runtime, "fit layout value changed")
		_ = advance_time(&h, 16_000_000)
		label := fmt.tprintf("value %q with %d readings", value, app.readings)

		column := fit_layout_bounds(&h, "knob-column")
		label_width := fit_layout_bounds(&h, "label").w
		value_width := fit_layout_bounds(&h, "value").w
		testing.expectf(t, abs(column.w-max(f32(56), label_width, value_width)) < 0.01,
			"%s: the knob column should be as wide as its widest child, got %.2f", label, column.w)
		testing.expectf(t, fit_layout_text_lines(&h, "value") == 1, "%s: the value caption should stay on one line", label)
		value_row := fit_layout_bounds(&h, "value-row")
		testing.expectf(t, abs((value_row.x+value_row.w*0.5)-(column.x+column.w*0.5)) < 0.51,
			"%s: the value caption should be centred under the knob", label)

		oscillator := fit_layout_bounds(&h, "oscillator")
		output := fit_layout_bounds(&h, "output")
		testing.expectf(t, oscillator.h == output.h,
			"%s: the band's panels should share the taller panel's height (%.2f vs %.2f)", label, oscillator.h, output.h)

		fresh_app := app
		fresh, fresh_status := open(&fresh_app, fit_layout_render, width=640, height=400)
		if testing.expect(t, fresh_status == .Ok) {
			for key in ([5]string{"knob-column", "value-row", "value", "oscillator", "output"}) {
				retained, fresh_bounds := fit_layout_bounds(&h, key), fit_layout_bounds(&fresh, key)
				testing.expectf(t, retained == fresh_bounds, "%s: %s retained %v, fresh %v", label, key, retained, fresh_bounds)
			}
			close(&fresh)
		}
	}
}
