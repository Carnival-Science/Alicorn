#+build !js

package sdl3_host

// A dialog result is dispatched after this turn's step, and events are pumped
// after it too. The run loop must notice the description they request instead of
// sleeping until the next event.

import "core:testing"
import alicorn "alicorn:runtime"
import sdl3_dialogs "alicorn:host/sdl3/dialogs"
import "vendor:sdl3"

@(private="file")
Callback_Policy_State :: struct { calls: int, close_result: alicorn.Hosted_Close_Result }

@(private="file")
callback_policy_config :: proc(state: ^Callback_Policy_State, policy: alicorn.Wake_Update_Policy) -> alicorn.Hosted_Runtime_Config {
	return alicorn.Hosted_Runtime_Config{
		state=rawptr(state), logical_width=160, logical_height=100, pixel_width=160, pixel_height=100, dpi_scale=1,
		post_wake=proc(data: rawptr) -> bool { return true },
		render=proc(data: rawptr, ui: ^alicorn.UI, width, height: int, dpi: f32) {
			if alicorn.container_begin(ui, .Root, label="callback-policy", key="callback-policy") != 0 { alicorn.container_end(ui) }
		},
		on_dialog=proc(data: rawptr, rt: ^alicorn.Runtime, result: ^alicorn.File_Dialog_Result) {
			(cast(^Callback_Policy_State)data).calls += 1
		},
		on_close_requested=proc(data: rawptr, rt: ^alicorn.Runtime) -> alicorn.Hosted_Close_Result {
			state := cast(^Callback_Policy_State)data
			state.calls += 1
			return state.close_result
		},
		wake_update_policy=policy,
	}
}

@(test)
test_sdl3_webgpu_run_loop_describes_callbacks_delivered_after_its_step :: proc(t: ^testing.T) {
	for policy in alicorn.Wake_Update_Policy {
		state := Callback_Policy_State{close_result=.Defer}
		presenter: int
		application := SDL3_WebGPU_Application{window_id=sdl3.WindowID(78), initialized=true}
		// The loop only asks whether a presenter exists; it is not used here.
		application.presenter.state = cast(type_of(application.presenter.state))rawptr(&presenter)
		if !testing.expect_value(t, alicorn.hosted_runtime_init(&application.hosted, callback_policy_config(&state, policy)), alicorn.Hosted_Runtime_Status.Ok) { return }
		defer alicorn.hosted_runtime_destroy(&application.hosted)
		_ = alicorn.hosted_runtime_step(&application.hosted, 1)
		testing.expect(t, !sdl3_webgpu_run_description_requested(&application))
		automatic := policy == .Invalidate_Root

		bridge := sdl3_dialogs.Native_Dialog_Bridge{allocator=context.allocator}
		bridge.completions = make([dynamic]alicorn.File_Dialog_Result, context.allocator)
		defer delete(bridge.completions)
		append(&bridge.completions, alicorn.File_Dialog_Result{id=alicorn.Dialog_ID(1), status=.Cancelled})
		application.dialog_bridge = &bridge
		sdl3_webgpu_application_dispatch_dialogs(&application)
		testing.expect(t, state.calls == 1 && sdl3_webgpu_run_description_requested(&application) == automatic)
		testing.expect_value(t, alicorn.hosted_runtime_step(&application.hosted, 2).description_built, automatic)

		close := sdl3.Event{type=.WINDOW_CLOSE_REQUESTED}
		close.window.windowID = application.window_id
		testing.expect_value(t, sdl3_webgpu_application_handle_event(&application, close), SDL3_WebGPU_Application_Event_Result.Close_Deferred)
		testing.expect_value(t, sdl3_webgpu_run_description_requested(&application), automatic)
		// A window that lost its presenter cannot describe, so it must not spin.
		application.presenter_device_lost = true
		testing.expect(t, !sdl3_webgpu_run_description_requested(&application))
		application.presenter_device_lost = false
		_ = alicorn.hosted_runtime_step(&application.hosted, 3)

		state.close_result = .Allow
		testing.expect_value(t, sdl3_webgpu_application_handle_event(&application, close), SDL3_WebGPU_Application_Event_Result.Close_Requested)
		testing.expect(t, !sdl3_webgpu_run_description_requested(&application))
	}
}
