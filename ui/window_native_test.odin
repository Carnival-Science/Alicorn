#+build !js
package ui

import "core:testing"
import alicorn "alicorn:runtime"
import host "alicorn:native/sdl_gpu"

Window_Native_State :: struct {
	renders, overlays, after_frames, wakes, stops, failures, wake_posts: int,
	waker: Application_Waker,
}

Window_Native_Host :: struct {
	description: host.Application_Window_Description,
	primary: alicorn.Runtime,
	services: alicorn.Application_Host_Services,
}

window_native_service :: proc(native: ^Window_Native_Host, ctx: ^Run_Native_Window_Service_Context) -> alicorn.Hosted_Window_Service {
	open :: proc(data: rawptr, description: host.Application_Window_Description) -> bool {
		(cast(^Window_Native_Host)data).description = description
		return true
	}
	ctx.windows = host.Application_Window_Service{data=rawptr(native), open=open}
	return alicorn.Hosted_Window_Service{data=rawptr(ctx), open=run_native_window_open}
}

window_native_open :: proc(native: ^Window_Native_Host, service: alicorn.Hosted_Window_Service, state: ^Window_Native_State) -> bool {
	native.services.windows = service
	alicorn.application_services_bind(&native.primary, &native.services)
	render :: proc(state: ^Window_Native_State, ctx: ^UI) { state.renders += 1 }
	overlays :: proc(state: ^Window_Native_State, ctx: ^UI) { state.overlays += 1 }
	after_frame :: proc(state: ^Window_Native_State, _window: Application_Context) { state.after_frames += 1 }
	start :: proc(state: ^Window_Native_State, window: Application_Context) { state.waker = waker(window) }
	on_wake :: proc(state: ^Window_Native_State, _ctx: Application_Context) { state.wakes += 1 }
	stop :: proc(state: ^Window_Native_State) { state.stops += 1 }
	failed :: proc(state: ^Window_Native_State) { state.failures += 1 }
	return open_window(Application_Context(&native.primary), state, Program(Window_Native_State){
		render=render, render_overlays=overlays, on_after_frame=after_frame,
		on_start=start, on_wake=on_wake, on_stop=stop, on_open_failed=failed,
	})
}

// The SDL_GPU child window must deliver the same typed callbacks, with a live
// waker, as a window a hosted loop creates.
@(test)
test_window_open_reaches_every_callback_through_the_native_bridge :: proc(t: ^testing.T) {
	native: Window_Native_Host
	ctx: Run_Native_Window_Service_Context
	state: Window_Native_State
	testing.expect(t, window_native_open(&native, window_native_service(&native, &ctx), &state))
	application := native.description.application

	post :: proc(data: rawptr) { (cast(^Window_Native_State)data).wake_posts += 1 }
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&rt)
	application.on_initialize(application.state, &rt)
	application.on_start(application.state, host.Application_Waker{data=rawptr(&state), wake=post})
	wake(state.waker)
	wake(state.waker)
	testing.expect_value(t, state.wake_posts, 1)

	testing.expect(t, application.build(application.state, &rt, 320, 200, 1) != 0)
	testing.expect_value(t, state.renders, 1)
	testing.expect_value(t, state.overlays, 1)
	testing.expect_value(t, state.after_frames, 1)

	application.on_wake(application.state, &rt)
	testing.expect_value(t, state.wakes, 1)
	wake(state.waker)
	testing.expect_value(t, state.wake_posts, 2)

	application.on_stop(application.state)
	testing.expect_value(t, state.stops, 1)
	testing.expect_value(t, state.failures, 0)
}

@(test)
test_window_open_reports_a_native_window_that_never_opened :: proc(t: ^testing.T) {
	native: Window_Native_Host
	ctx: Run_Native_Window_Service_Context
	state: Window_Native_State
	testing.expect(t, window_native_open(&native, window_native_service(&native, &ctx), &state))
	native.description.on_open_failed(native.description.application.state)
	testing.expect_value(t, state.failures, 1)
	testing.expect_value(t, state.stops, 0)
}
