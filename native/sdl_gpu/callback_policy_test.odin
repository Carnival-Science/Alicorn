package alicorn_sdl_gpu

// Application.wake_update_policy after on_dialog, on_scheduled_wake and a
// deferred on_close_requested, through the entry points the main and secondary
// windows share: native_dialog_dispatch, native_dispatch_scheduled_wakes and
// pump_events.

import "core:sync"
import "core:testing"
import alicorn "../../runtime"
import "vendor:sdl3"

@(private="file")
Callback_Policy_State :: struct {
	calls: int,
	manual: bool,
	close_result: Application_Close_Result,
}

@(private="file")
callback_policy_called :: proc(data: rawptr, rt: ^alicorn.Runtime) -> ^Callback_Policy_State {
	state := cast(^Callback_Policy_State)data
	state.calls += 1
	if state.manual { alicorn.invalidate_root(rt, "application changed it") }
	return state
}

@(private="file")
callback_policy_application :: proc(state: ^Callback_Policy_State, policy: Application_Wake_Update_Policy) -> Application {
	return Application{
		state=rawptr(state), wake_update_policy=policy,
		on_dialog=proc(data: rawptr, rt: ^alicorn.Runtime, result: ^File_Dialog_Result) {
			_ = callback_policy_called(data, rt)
		},
		on_scheduled_wake=proc(data: rawptr, rt: ^alicorn.Runtime, class: Scheduled_Wake_Class) {
			_ = callback_policy_called(data, rt)
		},
		on_close_requested=proc(data: rawptr, rt: ^alicorn.Runtime) -> Application_Close_Result {
			return callback_policy_called(data, rt).close_result
		},
	}
}

@(private="file")
Callback_Policy_Kind :: enum { Dialog, Scheduled_Wake, Close_Deferred, Quit_Deferred, Close_Allowed }

@(private="file")
callback_policy_deliver :: proc(t: ^testing.T, app: ^Application, rt: ^alicorn.Runtime, kind: Callback_Policy_Kind) {
	state := cast(^Callback_Policy_State)app.state
	switch kind {
	case .Dialog:
		bridge := Native_Dialog_Bridge{allocator=context.allocator}
		bridge.completions = make([dynamic]File_Dialog_Result, context.allocator)
		defer delete(bridge.completions)
		append(&bridge.completions, File_Dialog_Result{id=Dialog_ID(1), status=.Cancelled})
		native_dialog_dispatch(&bridge, app, rt)
	case .Scheduled_Wake:
		scheduler := Native_Scheduled_Wake_State{active=true}
		testing.expect(t, scheduled_wake_schedule(&scheduler, .Frequent, 0, 0))
		timing: Native_Host_Timing
		native_dispatch_scheduled_wakes(app, rt, &scheduler, 0, &timing)
		// A one-shot deadline is delivered once however often the host asks.
		native_dispatch_scheduled_wakes(app, rt, &scheduler, 0, &timing)
	case .Close_Deferred, .Quit_Deferred, .Close_Allowed:
		state.close_result = .Allow if kind == .Close_Allowed else .Defer
		event := sdl3.Event{type=.QUIT if kind == .Quit_Deferred else .WINDOW_CLOSE_REQUESTED}
		if !testing.expect(t, sdl3.PushEvent(&event)) { return }
		metrics: Window_Metrics
		quit := false
		logical, pixel, scale, text_input, composition: int
		app_text := ""
		pump_events(nil, rt, &metrics, &quit, &logical, &pixel, &scale, &text_input, &composition, &app_text, application=app)
		testing.expect_value(t, quit, kind == .Close_Allowed)
	}
}

@(test)
test_native_callback_policy_covers_dialogs_timers_and_deferred_close :: proc(t: ^testing.T) {
	sync.mutex_lock(&native_sdl_event_test_mutex)
	defer sync.mutex_unlock(&native_sdl_event_test_mutex)
	if !sdl3.Init(sdl3.INIT_EVENTS) {
		testing.expect(t, false, "SDL event subsystem should initialize")
		return
	}
	defer sdl3.Quit()
	for kind in Callback_Policy_Kind {
		for policy in Application_Wake_Update_Policy {
			for manual in ([2]bool{false, true}) {
				state := Callback_Policy_State{manual=manual}
				app := callback_policy_application(&state, policy)
				rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200}, alicorn.Runtime_Config{trace_capacity=8})
				defer alicorn.destroy_runtime(&rt)
				rt.invalidated = false
				callback_policy_deliver(t, &app, &rt, kind)
				expected := manual || (policy == .Invalidate_Root && kind != .Close_Allowed)
				testing.expectf(t, state.calls == 1 && rt.invalidated == expected,
					"%v %v manual=%v: calls=%d invalidated=%v", kind, policy, manual, state.calls, rt.invalidated)
				if manual { testing.expect_value(t, rt.last_invalidation_reason, "application changed it") }
			}
		}
	}
}
