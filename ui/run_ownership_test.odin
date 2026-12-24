#+build !js
package ui

import "core:testing"
import alicorn "alicorn:runtime"

// These tests pin the ownership contract of ui.run for hosts that do not block
// the caller (the browser, plugin and embedding hosts, #305). They run the same
// run_hosted_config adapter the browser uses against a real Hosted_Runtime, so
// they need no window or GPU. The real-browser acceptance is
// tests/fixtures/web_lifetime.

Ownership_App :: struct {
	canary: u32,
	// component stands for any initialized component that owns memory.
	component_live: bool,
	waker: Application_Waker,
	inits, destroys, double_destroys: int,
	starts, stops, renders, wakes: int,
	callbacks_after_stop: int,
	invalid_state_seen: int,
}

OWNERSHIP_CANARY :: u32(0xA11C0DE5)

ownership_init :: proc(app: ^Ownership_App) {
	app.component_live = true
	app.inits += 1
}

// ownership_destroy is the component's destroy: a second call is counted, not
// performed.
ownership_destroy :: proc(app: ^Ownership_App) {
	if !app.component_live {
		app.double_destroys += 1
		return
	}
	app.component_live = false
	app.destroys += 1
}

ownership_check :: proc(app: ^Ownership_App) {
	if app.stops > 0 { app.callbacks_after_stop += 1 }
	if app.canary != OWNERSHIP_CANARY || !app.component_live { app.invalid_state_seen += 1 }
}

ownership_render :: proc(app: ^Ownership_App, ctx: ^UI) {
	app.renders += 1
	ownership_check(app)
	_ = text(ctx, "ownership")
}

// ownership_start is the recommended place to acquire what the app owns: the
// host pairs it with on_stop.
ownership_start :: proc(app: ^Ownership_App, window: Application_Context) {
	app.starts += 1
	app.waker = waker(window)
	ownership_init(app)
}

ownership_wake :: proc(app: ^Ownership_App, _ctx: Application_Context) {
	app.wakes += 1
	ownership_check(app)
}

ownership_stop :: proc(app: ^Ownership_App) {
	// State is still live inside on_stop; this is where the app tears down.
	ownership_check(app)
	ownership_destroy(app)
	app.stops += 1
}

Ownership_Posts :: struct { count: int }

ownership_post :: proc(data: rawptr) -> bool {
	(cast(^Ownership_Posts)data).count += 1
	return true
}

ownership_config :: proc(state: ^Hosted_Run_State(Ownership_App), posts: ^Ownership_Posts, width := 240, height := 120) -> alicorn.Hosted_Runtime_Config {
	return run_hosted_config(state, width, height, width, height, 1, rawptr(posts), ownership_post)
}

@(test)
test_hosted_ui_run_stops_exactly_once_and_cancels_the_waker :: proc(t: ^testing.T) {
	app := Ownership_App{canary=OWNERSHIP_CANARY}
	posts := Ownership_Posts{}
	state := Hosted_Run_State(Ownership_App){
		app=&app, render=ownership_render,
		on_start=ownership_start, on_wake=ownership_wake, on_stop=ownership_stop,
	}
	host: alicorn.Hosted_Runtime
	testing.expect(t, alicorn.hosted_runtime_init(&host, ownership_config(&state, &posts)) == .Ok)
	testing.expect(t, app.starts == 1 && app.inits == 1 && app.component_live,
		"on_start should run once and acquire the component")

	wake(app.waker)
	testing.expect(t, posts.count == 1, "a live waker should post to the host")
	testing.expect(t, alicorn.hosted_runtime_deliver_wake(&host) == .Ok && app.wakes == 1,
		"the posted wake should reach on_wake while the app is live")

	testing.expect(t, alicorn.hosted_runtime_destroy(&host) == .Ok)
	testing.expect(t, app.stops == 1 && app.destroys == 1 && !app.component_live,
		"shutdown should run on_stop once and destroy the component once")

	// Waker cancellation: a producer that outlives on_stop must not reach the
	// host's retired wake control or the application.
	wake(app.waker)
	testing.expect(t, posts.count == 1, "a wake after on_stop must be an inert no-op")
	testing.expect(t, alicorn.hosted_runtime_deliver_wake(&host) != .Ok && app.wakes == 1,
		"a queued wake after shutdown must not be delivered")

	// Shutdown is idempotent: nothing is stopped or destroyed twice.
	testing.expect(t, alicorn.hosted_runtime_destroy(&host) == .Ok)
	testing.expect(t, app.stops == 1 && app.destroys == 1 && app.double_destroys == 0,
		"a repeated destroy must not run on_stop or the component destroy again")
	testing.expect(t, app.callbacks_after_stop == 0 && app.invalid_state_seen == 0,
		"no callback may run after on_stop or see destroyed state")
}

@(test)
test_hosted_ui_run_cancels_the_waker_without_an_on_stop_callback :: proc(t: ^testing.T) {
	app := Ownership_App{canary=OWNERSHIP_CANARY}
	posts := Ownership_Posts{}
	// An app that only keeps the waker still gets it cancelled at shutdown.
	state := Hosted_Run_State(Ownership_App){app=&app, render=ownership_render, on_start=ownership_start}
	host: alicorn.Hosted_Runtime
	testing.expect(t, alicorn.hosted_runtime_init(&host, ownership_config(&state, &posts)) == .Ok)
	wake(app.waker)
	testing.expect(t, posts.count == 1)
	testing.expect(t, alicorn.hosted_runtime_destroy(&host) == .Ok)
	wake(app.waker)
	testing.expect(t, posts.count == 1, "the waker must be cancelled even when the app has no on_stop")
}

@(test)
test_hosted_ui_run_initialization_failure_starts_and_stops_nothing :: proc(t: ^testing.T) {
	app := Ownership_App{canary=OWNERSHIP_CANARY}
	posts := Ownership_Posts{}
	state := Hosted_Run_State(Ownership_App){
		app=&app, render=ownership_render,
		on_start=ownership_start, on_wake=ownership_wake, on_stop=ownership_stop,
	}
	host: alicorn.Hosted_Runtime
	// Negative surface metrics are rejected before any application callback.
	status := alicorn.hosted_runtime_init(&host, ownership_config(&state, &posts, width=-1, height=-1))
	testing.expect(t, status == .Invalid_Argument, "invalid surface metrics should fail initialization")
	testing.expect(t, app.starts == 0 && app.inits == 0 && app.stops == 0 && app.renders == 0 &&
		app.destroys == 0 && posts.count == 0,
		"a session that never started must not call the app or acquire anything")
	testing.expect(t, alicorn.hosted_runtime_destroy(&host) == .Ok && app.stops == 0 && app.double_destroys == 0,
		"destroying a never-started host must not run on_stop")
}

// The negative controls show the harness detects the lifetime mistakes it
// exists to catch, so a clean result above is meaningful.

@(test)
test_negative_control_destroying_before_the_host_stops_is_visible :: proc(t: ^testing.T) {
	app := Ownership_App{canary=OWNERSHIP_CANARY}
	posts := Ownership_Posts{}
	state := Hosted_Run_State(Ownership_App){
		app=&app, render=ownership_render,
		on_start=ownership_start, on_wake=ownership_wake, on_stop=ownership_stop,
	}
	host: alicorn.Hosted_Runtime
	testing.expect(t, alicorn.hosted_runtime_init(&host, ownership_config(&state, &posts)) == .Ok)
	// What a defer in a non-blocking main does: destroy while the session is
	// still to run.
	ownership_destroy(&app)
	testing.expect(t, alicorn.hosted_runtime_deliver_wake(&host) == .Ok)
	wake(app.waker)
	_ = alicorn.hosted_runtime_deliver_wake(&host)
	testing.expect(t, app.wakes == 1 && app.invalid_state_seen == 1, "use after destroy must be observable")
	testing.expect(t, alicorn.hosted_runtime_destroy(&host) == .Ok)
	testing.expect(t, app.double_destroys == 1, "a second destroy by on_stop must be observable as a double destruction")
}

@(test)
test_negative_control_a_second_stop_would_double_destroy :: proc(t: ^testing.T) {
	app := Ownership_App{canary=OWNERSHIP_CANARY}
	ownership_init(&app)
	ownership_stop(&app)
	ownership_stop(&app)
	testing.expect(t, app.destroys == 1 && app.double_destroys == 1 && app.callbacks_after_stop == 1,
		"the counters must flag a callback and destroy after stop")
}
