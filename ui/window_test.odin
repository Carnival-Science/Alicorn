#+build !js
package ui

import "core:mem"
import "core:testing"
import alicorn "alicorn:runtime"

Window_Test_State :: struct {
	renders, starts, stops, failures, keys: int,
	waker: Application_Waker,
}

// The fake host keeps the description the way a real one does until it creates
// the window.
Window_Test_Host :: struct {
	accept: bool,
	description: alicorn.Hosted_Window_Description,
	// The primary window a request is made from.
	primary: alicorn.Runtime,
	services: alicorn.Application_Host_Services,
}

window_test_primary :: proc(host: ^Window_Test_Host) -> Application_Context {
	host.services.windows = window_test_service(host)
	alicorn.application_services_bind(&host.primary, &host.services)
	return Application_Context(&host.primary)
}

window_test_service :: proc(host: ^Window_Test_Host) -> alicorn.Hosted_Window_Service {
	open :: proc(data: rawptr, description: alicorn.Hosted_Window_Description) -> bool {
		host := cast(^Window_Test_Host)data
		host.description = description
		return host.accept
	}
	return alicorn.Hosted_Window_Service{data=rawptr(host), open=open}
}

window_test_render :: proc(state: ^Window_Test_State, ctx: ^UI) {
	state.renders += 1
	text(ctx, "secondary content")
}

window_test_open :: proc(host: ^Window_Test_Host, state: ^Window_Test_State, allocator: mem.Allocator) -> bool {
	start :: proc(state: ^Window_Test_State, window: Application_Context) {
		state.starts += 1
		state.waker = waker(window)
	}
	stop :: proc(state: ^Window_Test_State) { state.stops += 1 }
	failed :: proc(state: ^Window_Test_State) { state.failures += 1 }
	key :: proc(state: ^Window_Test_State, _window: Application_Context, _key: alicorn.Application_Key) -> bool {
		state.keys += 1
		return true
	}
	program := Program(Window_Test_State){
		render=window_test_render, on_start=start, on_stop=stop, on_open_failed=failed, on_key=key,
	}
	return open_window(
		window_test_primary(host), state, program,
		title="Tool", width=320, height=200, always_on_top=true,
		allocator=allocator,
	)
}

@(test)
test_window_open_runs_the_typed_description_and_releases_after_on_stop :: proc(t: ^testing.T) {
	tracking: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracking, context.allocator)
	defer mem.tracking_allocator_destroy(&tracking)
	host := Window_Test_Host{accept=true}
	state: Window_Test_State
	testing.expect(t, window_test_open(&host, &state, mem.tracking_allocator(&tracking)))
	testing.expect_value(t, host.description.title, "Tool")
	testing.expect_value(t, host.description.width, 320)
	testing.expect_value(t, host.description.height, 200)
	testing.expect(t, host.description.always_on_top)
	testing.expect_value(t, len(tracking.allocation_map), 1)

	config := host.description.config
	config.logical_width, config.logical_height = 320, 200
	config.pixel_width, config.pixel_height = 320, 200
	config.dpi_scale = 1
	config.post_wake = alicorn.run_hosted_unused_post_wake
	hosted: alicorn.Hosted_Runtime
	testing.expect_value(t, alicorn.hosted_runtime_init(&hosted, config), alicorn.Hosted_Runtime_Status.Ok)
	testing.expect_value(t, state.starts, 1)
	testing.expect(t, state.waker.wake != nil)
	testing.expect_value(t, alicorn.hosted_runtime_step(&hosted, 1).status, alicorn.Hosted_Runtime_Status.Ok)
	testing.expect_value(t, state.renders, 1)
	rt, borrow := alicorn.hosted_runtime_borrow(&hosted)
	testing.expect_value(t, borrow, alicorn.Hosted_Runtime_Status.Ok)
	// One root, named like the primary window's.
	_, root_found := alicorn.node_by_key(rt, "alicorn.ui.root", .Root)
	testing.expect(t, root_found)
	testing.expect_value(t, state.stops, 0)
	testing.expect_value(t, alicorn.hosted_runtime_destroy(&hosted), alicorn.Hosted_Runtime_Status.Ok)
	testing.expect_value(t, state.stops, 1)
	testing.expect_value(t, state.failures, 0)
	testing.expect_value(t, len(tracking.allocation_map), 0)
}

@(test)
test_window_open_releases_when_the_window_never_starts :: proc(t: ^testing.T) {
	tracking: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracking, context.allocator)
	defer mem.tracking_allocator_destroy(&tracking)
	host := Window_Test_Host{accept=true}
	state: Window_Test_State
	testing.expect(t, window_test_open(&host, &state, mem.tracking_allocator(&tracking)))
	host.description.on_open_failed(host.description.config.state)
	testing.expect_value(t, state.failures, 1)
	testing.expect_value(t, state.stops, 0)
	testing.expect_value(t, len(tracking.allocation_map), 0)
}

@(test)
test_window_open_refused_runs_no_callback_and_keeps_nothing :: proc(t: ^testing.T) {
	tracking: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracking, context.allocator)
	defer mem.tracking_allocator_destroy(&tracking)
	host: Window_Test_Host
	state: Window_Test_State
	testing.expect(t, !window_test_open(&host, &state, mem.tracking_allocator(&tracking)))
	testing.expect(t, !open_window(Application_Context(nil), &state, window_test_render))
	testing.expect_value(t, state.failures, 0)
	testing.expect_value(t, len(tracking.allocation_map), 0)
}
