#+build !js
package alicorn

import "core:math"
import "core:testing"

@(private="file")
resting_present :: proc(rt: ^Runtime) {
	ui, ready := begin_presentation_frame(rt)
	if ready { end_presentation_frame(&ui) }
}

// Whether every display command of owner sits a whole number of device pixels
// from its untranslated place.
@(private="file")
resting_on_pixels :: proc(rt: ^Runtime, owner: Node_ID) -> (on_pixels: bool, translation: [2]f32) {
	for command in rt.display {
		if command.owner != owner { continue }
		translation = command.translation
		x, y := translation[0]*rt.presentation_scale_x, translation[1]*rt.presentation_scale_y
		return abs(x-math.round(x)) < 0.001 && abs(y-math.round(y)) < 0.001, translation
	}
	return
}

@(test)
test_translation_moves_smoothly_and_rests_on_device_pixels :: proc(t: ^testing.T) {
	for scale in ([4]f32{1, 1.25, 1.5, 2}) {
		rt := new_runtime({0, 0, 320, 180})
		defer destroy_runtime(&rt)
		rt.presentation_scale_x, rt.presentation_scale_y = scale, scale
		if !testing.expect(t, text_engine_load_default_fonts(&rt)) { return }
		ui, ready := begin_frame(&rt)
		if !testing.expect(t, ready) { return }
		container_begin(&ui, .Root, key="root", style=layout_style(.Column, padding=10))
		moving := container_begin(&ui, .Container, key="moving", style=layout_style(.Column, width=120, height=40), color={0.2, 0.2, 0.2, 1})
		label := text(&ui, "Moving", key="label")
		container_end(&ui)
		container_end(&ui)
		end_frame(&ui)
		testing.expect_value(t, motion_clock_set_time(&rt, 0), Motion_Runtime_Status.Ok)
		target := Motion_Target{translation={10.3, 7.3}, has_translation=true}
		testing.expect_value(t, motion_apply_intent(&rt, moving, target, .Settle), Motion_Runtime_Status.Ok)
		between_pixels := 0
		active := true
		for step := 1; active && step < 400; step += 1 {
			active = motion_tick(&rt, Motion_Time(i64(step)*8_000_000)).active_properties > 0
			resting_present(&rt)
			on_pixels, label_moves := resting_on_pixels(&rt, label)
			_, surface_moves := resting_on_pixels(&rt, moving)
			testing.expect_value(t, label_moves, surface_moves)
			if active && !on_pixels { between_pixels += 1 }
		}
		testing.expect(t, !active, "the motion should settle")
		testing.expectf(t, between_pixels > 5, "scale %v: motion should pass between pixels, did so %d times", scale, between_pixels)
		label_rests, label_translation := resting_on_pixels(&rt, label)
		_, surface_translation := resting_on_pixels(&rt, moving)
		testing.expectf(t, label_rests, "scale %v: the label rests at %v", scale, label_translation)
		testing.expect_value(t, surface_translation, label_translation)
		// Only the device output is rounded.
		for command in rt.display_target {
			if command.owner == label { testing.expect_value(t, command.translation, [2]f32{10.3, 7.3}) }
		}
	}
}
