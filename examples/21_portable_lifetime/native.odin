#+build !js
package main

import "core:sync"
import "core:thread"
import "core:time"
import ui "alicorn:ui"

Native_Work :: struct {
	thread: ^thread.Thread,
	mutex: sync.Mutex,
	ready: bool,
	stopping: bool,
}

native_worker :: proc(data: rawptr) {
	state := cast(^App)data
	time.sleep(200 * time.Millisecond)
	sync.mutex_lock(&state.work.mutex)
	stopping := state.work.stopping
	if !stopping { state.work.ready = true }
	sync.mutex_unlock(&state.work.mutex)
	if !stopping { ui.wake(state.waker) }
}

native_request :: proc(state: ^App) {
	state.work.thread = thread.create_and_start_with_data(rawptr(state), native_worker,
		name="portable-example-worker")
	if state.work.thread == nil { state.completion = .Unavailable }
}

native_wake :: proc(state: ^App, _: ui.Application_Context) {
	sync.mutex_lock(&state.work.mutex)
	ready := state.work.ready
	state.work.ready = false
	sync.mutex_unlock(&state.work.mutex)
	if ready {
		thread.join(state.work.thread)
		thread.destroy(state.work.thread)
		state.work.thread = nil
		state.completion = .Done
	}
}

stop_and_join :: proc(state: ^App) {
	if state.work.thread != nil {
		sync.mutex_lock(&state.work.mutex)
		state.work.stopping = true
		sync.mutex_unlock(&state.work.mutex)
		thread.join(state.work.thread)
		thread.destroy(state.work.thread)
		state.work.thread = nil
	}
	stop(state)
}
