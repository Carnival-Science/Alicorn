package alicorn_sdl_gpu

import "core:strings"
import "core:testing"
import alicorn "../../runtime"

// Issue #301: the reference native host reports hard authoring errors through
// ordinary development output without the inspector, once per error episode.

Hard_Error_Host_Test_State :: struct {
	broken: bool,
	reports: int,
	text: strings.Builder,
}

hard_error_host_test_helper :: proc(ui: ^alicorn.UI, label: string) -> bool {
	return alicorn.button(ui, label)
}

hard_error_host_test_build :: proc(
	state: rawptr,
	rt: ^alicorn.Runtime,
	logical_width, logical_height: int,
	dpi_scale: f32,
) -> alicorn.Node_ID {
	test_state := cast(^Hard_Error_Host_Test_State)state
	ui, should_build := alicorn.begin_frame(rt)
	if !should_build { return 0 }
	root := alicorn.container_begin(&ui, .Root, key=alicorn.key_string("hard-error-host-root"),
		style=alicorn.layout_style(.Column, width=f32(logical_width), height=f32(logical_height)))
	if test_state.broken {
		_ = hard_error_host_test_helper(&ui, "Autosave")
		_ = hard_error_host_test_helper(&ui, "Spellcheck")
	} else {
		_ = alicorn.button(&ui, "Autosave", key=u64(1))
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return root
}

hard_error_host_test_sink :: proc(data: rawptr, text: string) {
	test_state := cast(^Hard_Error_Host_Test_State)data
	test_state.reports += 1
	strings.write_string(&test_state.text, text)
}

@(test)
test_native_host_reports_hard_errors_without_the_inspector :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&rt)
	state := Hard_Error_Host_Test_State{broken=true, text=strings.builder_make()}
	defer strings.builder_destroy(&state.text)
	alicorn.hard_error_set_sink(&rt, &state, hard_error_host_test_sink)
	application := Application{state=rawptr(&state), build=hard_error_host_test_build}
	metrics := Window_Metrics{logical_width=320, logical_height=200, display_scale=1}
	timing: Native_Host_Timing

	alicorn.invalidate_root(&rt, "hard error host initial description")
	result := native_application_build_until_stable(&application, &rt, &metrics, &timing)
	testing.expect(t, result.stable && rt.hard_error, "the host completes the broken description")
	testing.expect_value(t, state.reports, 1)
	testing.expect(t, strings.contains(strings.to_string(state.text), "[alicorn] hard authoring error (native window)") &&
		strings.contains(strings.to_string(state.text), "Repeated widget identity") &&
		strings.contains(strings.to_string(state.text), "hard_error_host_test.odin:"),
		"the report names the host, the problem and the source location")
	for _ in 0..<30 {
		alicorn.invalidate_root(&rt, "rebuild the broken description")
		_ = native_application_build_until_stable(&application, &rt, &metrics, &timing)
	}
	testing.expect_value(t, state.reports, 1)

	// Repair, then a later recurrence is reported again.
	state.broken = false
	alicorn.invalidate_root(&rt, "repair")
	_ = native_application_build_until_stable(&application, &rt, &metrics, &timing)
	testing.expect(t, !rt.hard_error, "the repaired description clears the latched error")
	state.broken = true
	alicorn.invalidate_root(&rt, "recur")
	_ = native_application_build_until_stable(&application, &rt, &metrics, &timing, host_label="native secondary window")
	testing.expect_value(t, state.reports, 2)
	testing.expect(t, strings.contains(strings.to_string(state.text), "(native secondary window)"),
		"the host label identifies which window reported")
}

@(test)
test_native_host_reports_a_callback_error_that_schedules_no_description :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&rt)
	state := Hard_Error_Host_Test_State{text=strings.builder_make()}
	defer strings.builder_destroy(&state.text)
	alicorn.hard_error_set_sink(&rt, &state, hard_error_host_test_sink)
	rt.invalidated = false
	alicorn.invalidate_region(&rt, "missing-region", 1)
	testing.expect(t, !rt.invalidated && alicorn.hard_error_pending(&rt),
		"an unknown region key records an error without scheduling a description")
	alicorn.hard_error_flush(&rt, "native window")
	testing.expect_value(t, state.reports, 1)
}
