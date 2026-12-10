package main

import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import testui "alicorn:testui"

trial_new_app :: proc() -> App {
	name, ok := ui.text_buffer("Studio session")
	assert(ok)
	return App{workspace=name, enabled={true, false, true}}
}

trial_dispose :: proc(app: ^App) {
	ui.text_buffer_destroy(&app.workspace)
}

trial_profile_name :: proc(name: string) -> string { return name }
trial_confirm_name :: proc() -> string { return "Confirm" }

trial_open :: proc(app: ^App, width, height: int, text_scale: f32) -> (Trial_Handle, testui.Status) {
	on_key_adapter :: proc(state: rawptr, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
		return on_key(cast(^App)state, rt, key)
	}
	on_wake_adapter :: proc(state: rawptr, rt: ^alicorn.Runtime) {
		on_wake(cast(^App)state, ui.Application_Context(rt))
	}
	policy: alicorn.Wake_Update_Policy = TRIAL_EXPLICIT_WAKE ? .Explicit : .Invalidate_Root
	handle, status := testui.open(app, render, width=width, height=height,
		on_key=on_key_adapter, on_wake=on_wake_adapter, wake_update_policy=policy)
	if status == .Ok && text_scale != 1 {
		_ = alicorn.style_root_accessibility_observation_set(handle.runtime, {text_scale=text_scale, text_scale_known=true})
		status = testui.refresh(&handle)
	}
	return handle, status
}

trial_adopt_catalog :: proc(t: ^testing.T, app: ^App, h: ^Trial_Handle) -> bool {
	on_start(app, {})
	on_stop(app)
	status := testui.wake(h)
	return testing.expect(t, status == .Ok && app.catalog_ready, testui.last_turn_diagnostic(h))
}

trial_monitoring :: proc(t: ^testing.T, h: ^Trial_Handle) {
	testing.expect(t, h.state.stereo, "starts in Stereo")
	mono, found := alicorn.node_by_key(h.runtime, ui.key_string("monitor-mono"), .Button)
	if !found { testing.expect(t, false, "Mono option should be retained"); return }
	_ = alicorn.focus(h.runtime, mono)
	if !trial_key(t, h, .Home) { return }
	testing.expect(t, !h.state.stereo, "Home selects Mono while the control has focus")
	if !trial_key(t, h, .End) { return }
	testing.expect(t, h.state.stereo, "End selects Stereo while the control has focus")
	stereo, stereo_found := alicorn.node_by_key(h.runtime, ui.key_string("monitor-stereo"), .Button)
	if !stereo_found { testing.expect(t, false, "Stereo option should be retained"); return }
	_ = alicorn.focus(h.runtime, stereo)
	if !trial_key(t, h, .Tab) { return }
	focused_after_tab := alicorn.focused_node(h.runtime)
	testing.expect(t, focused_after_tab != mono && focused_after_tab != stereo, "Tab leaves Monitoring")
	before_home := h.state.stereo
	if !trial_key(t, h, .Home) { return }
	testing.expect(t, h.state.stereo == before_home, "Home has no effect after Tab leaves Monitoring")
}
