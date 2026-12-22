package alicorn_sdl_gpu

import "core:testing"
import alicorn "../../runtime"
import host_stale_check "alicorn:host/stale_check"

Stale_Check_Test_App :: struct { value: int, builds: int }

@(private="file")
stale_check_test_build :: proc(state: rawptr, rt: ^alicorn.Runtime, _, _: int, _: f32) -> alicorn.Node_ID {
	app := cast(^Stale_Check_Test_App)state
	ui, ready := alicorn.begin_frame(rt)
	if !ready { return 0 }
	app.builds += 1
	root := alicorn.container_begin(&ui, .Root, key=alicorn.key_string("root"), style=alicorn.layout_style(.Column, grow=1))
	alicorn.container_begin(&ui, .Container, label="result" if app.value == 0 else "changed", key=alicorn.key_string("row"),
		style=alicorn.layout_style(.Row, height=f32(20+app.value)))
	alicorn.container_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return root
}

// The host runs this just before it blocks for input. It must find a change
// nobody declared, leave an idle application alone, and hold to its rate limit.
@(test)
test_native_stale_check_runs_once_per_delivered_cause :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&rt)
	app: Stale_Check_Test_App
	application := Application{state=rawptr(&app), build=stale_check_test_build}
	metrics := Window_Metrics{logical_width=320, logical_height=200, display_scale=1}
	check: host_stale_check.State
	host_stale_check.init(&check)
	defer host_stale_check.destroy(&check)
	window: host_stale_check.Window

	_ = stale_check_test_build(rawptr(&app), &rt, 320, 200, 1)
	settle :: proc(rt: ^alicorn.Runtime) {
		if ui, ready := alicorn.begin_presentation_frame(rt); ready { alicorn.end_presentation_frame(&ui) }
	}
	settle(&rt)
	start := u64(1_000_000_000)
	_, ran := native_stale_check_before_wait(&check, &window, &application, &rt, &metrics, start)
	testing.expect(t, ran)
	testing.expect(t, check.checks == 1 && len(check.reported) == 0, "a current screen passes")
	settle(&rt)

	builds := app.builds
	remaining: u64
	remaining, ran = native_stale_check_before_wait(&check, &window, &application, &rt, &metrics, start+10*host_stale_check.INTERVAL_NS)
	testing.expect(t, !ran && remaining == 0)
	testing.expect(t, app.builds == builds && check.checks == 1, "nothing was delivered, so an idle application is not described")

	app.value = 7
	alicorn.cause_end(&rt, alicorn.cause_begin(&rt, .Async_Wake, "application wake event"))
	remaining, ran = native_stale_check_before_wait(&check, &window, &application, &rt, &metrics, start+host_stale_check.INTERVAL_NS/2)
	testing.expect(t, !ran && remaining == host_stale_check.INTERVAL_NS/2 && check.checks == 1,
		"a second check waits out the interval, and the host learns how long that is")
	_, ran = native_stale_check_before_wait(&check, &window, &application, &rt, &metrics, start+host_stale_check.INTERVAL_NS)
	testing.expect(t, ran && check.checks == 2 && len(check.reported) > 0, "the undeclared change is reported")
}
