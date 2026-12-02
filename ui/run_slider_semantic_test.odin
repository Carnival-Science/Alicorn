#+build !js

package ui

import "core:testing"
import alicorn "alicorn:runtime"

RUN_SLIDER_SEMANTIC_APP_NAMESPACE :: u64(0x52554E534C494445)
RUN_SLIDER_SEMANTIC_APP_COLLECTION :: alicorn.Semantic_ID{
	namespace=RUN_SLIDER_SEMANTIC_APP_NAMESPACE,
	value=1,
}
RUN_SLIDER_SEMANTIC_APP_ACTION :: alicorn.Semantic_ID{
	namespace=RUN_SLIDER_SEMANTIC_APP_NAMESPACE,
	value=2,
}

Run_Slider_Semantic_Test_App :: struct {
	gain: f32,
	changes: int,
	wakes: int,
	queued_slider_actions: int,
	unrelated_semantic_requests: int,
	owns_root: bool,
}

run_slider_semantic_test_render :: proc(app: ^Run_Slider_Semantic_Test_App, ctx: ^UI) {
	if app.owns_root {
		_ = alicorn.container_begin_simple(ctx, .Root,
			key=alicorn.key_string("ui-run-slider-semantic-root"),
			style=alicorn.layout_style(.Column, width=240, height=120))
	}
	change := alicorn.slider_f32(
		ctx, "Gain", app.gain, 0, 1, step=0.1,
		key=alicorn.key_string("ui-run-slider-semantic"),
		style=alicorn.layout_style(width=180, height=32),
	)
	if change.changed {
		app.gain = change.value
		app.changes += 1
	}
	action_owner := alicorn.container_begin_simple(ctx, .Container,
		label="Application actions",
		key=alicorn.key_string("ui-run-slider-semantic-app-actions"),
		style=alicorn.layout_style(.Column, width=180, height=24))
	collection := alicorn.semantic_collection_begin(
		ctx, action_owner, RUN_SLIDER_SEMANTIC_APP_COLLECTION,
		.Menu, "Application actions", 1,
	)
	_ = alicorn.semantic_collection_virtual_item(ctx, collection, 0, alicorn.Semantic_Node_Description{
		id=RUN_SLIDER_SEMANTIC_APP_ACTION,
		role=.Menu_Item,
		label="Application-owned action",
		actions={.Press},
	})
	alicorn.container_end(ctx)
	if app.owns_root { alicorn.container_end(ctx) }
}

run_slider_semantic_test_wake :: proc(app: ^Run_Slider_Semantic_Test_App, ctx: Application_Context) {
	app.wakes += 1
	rt := cast(^alicorn.Runtime)ctx
	if rt == nil { return }
	for {
		request, found := alicorn.semantic_request_pop(rt)
		if !found { break }
		if request.kind == .Perform && (request.action == .Increment ||
			request.action == .Decrement || request.action == .Set_Value) {
			app.queued_slider_actions += 1
		}
		if request.kind == .Perform && request.id == RUN_SLIDER_SEMANTIC_APP_ACTION &&
			request.action == .Press {
			app.unrelated_semantic_requests += 1
		}
		alicorn.semantic_request_event_destroy(rt, &request)
	}
}

@(test)
test_ui_run_builtin_slider_value_actions_use_control_change_without_queueing :: proc(t: ^testing.T) {
	app := Run_Slider_Semantic_Test_App{gain=0.5}
	state := Hosted_Run_State(Run_Slider_Semantic_Test_App){
		app=&app,
		render=run_slider_semantic_test_render,
		on_wake=run_slider_semantic_test_wake,
	}
	queue := Run_Hosted_Config_Test_Wake_Queue{}
	config := run_hosted_config(
		&state, 240, 120, 480, 240, 2,
		rawptr(&queue), run_hosted_config_test_post_wake,
	)
	session: alicorn.Hosted_Runtime
	if alicorn.hosted_runtime_init(&session, config) != .Ok {
		testing.expect(t, false, "ui.run hosted slider fixture should initialize")
		return
	}
	defer alicorn.hosted_runtime_destroy(&session)

	first := alicorn.hosted_runtime_step(&session, 1)
	testing.expect(t, first.status == .Ok && first.description_built && first.render_required,
		"the ui.run fixture should build its initial slider description")
	_ = alicorn.hosted_runtime_frame_submission_succeeded(&session)
	rt, borrow_status := alicorn.hosted_runtime_borrow(&session)
	node_id, node_found := alicorn.node_by_key(rt,
		alicorn.key_string("ui-run-slider-semantic"), .Slider)
	semantic_id := alicorn.semantic_visual_id(node_id)
	initial, semantic_found := alicorn.semantic_node_lookup(rt, semantic_id)
	testing.expect(t, borrow_status == .Ok && node_found && semantic_found &&
		alicorn.semantic_actions_has(initial.actions, .Increment) &&
		alicorn.semantic_actions_has(initial.actions, .Decrement) &&
		alicorn.semantic_actions_has(initial.actions, .Set_Value),
		"the built-in slider should publish its enabled value actions")
	missing_value, missing_value_status := alicorn.hosted_runtime_accessibility_action(
		&session, semantic_id, .Set_Value, numeric_value=0.9,
	)
	rt, borrow_status = alicorn.hosted_runtime_borrow(&session)
	_, missing_value_queued := alicorn.semantic_request_pop(rt)
	testing.expect(t, borrow_status == .Ok && missing_value_status == .Ok &&
		!missing_value && !missing_value_queued && app.gain == 0.5,
		"Set_Value without a numeric payload should be rejected without staging or queueing")

	apply_and_describe :: proc(
		t: ^testing.T,
		session: ^alicorn.Hosted_Runtime,
		semantic_id: alicorn.Semantic_ID,
		action: alicorn.Semantic_Action,
		numeric_value: f64 = 0,
		has_numeric_value := false,
		now_ns: u64,
	) -> bool {
		handled, status := alicorn.hosted_runtime_accessibility_action(
			session, semantic_id, action,
			numeric_value=numeric_value,
			has_numeric_value=has_numeric_value,
		)
		if status != .Ok || !handled {
			testing.expect(t, false, "ui.run should accept the advertised built-in slider action")
			return false
		}
		step := alicorn.hosted_runtime_step(session, now_ns)
		if step.status != .Ok || !step.description_built || !step.render_required {
			testing.expect(t, false, "a changed slider action should be reported by the next description")
			return false
		}
		_ = alicorn.hosted_runtime_frame_submission_succeeded(session)
		return true
	}

	if !apply_and_describe(t, &session, semantic_id, .Increment, now_ns=2) { return }
	testing.expect(t, app.gain == 0.6 && app.changes == 1 && app.wakes == 0 &&
		app.queued_slider_actions == 0,
		"Increment should flow through Control_Change_F32 without invoking or duplicating an app queue handler")

	if !apply_and_describe(t, &session, semantic_id, .Decrement, now_ns=3) { return }
	testing.expect(t, app.gain == 0.5 && app.changes == 2 && app.wakes == 0,
		"Decrement should use the slider step and the same controlled-value result")

	first_increment, first_increment_status := alicorn.hosted_runtime_accessibility_action(
		&session, semantic_id, .Increment,
	)
	second_increment, second_increment_status := alicorn.hosted_runtime_accessibility_action(
		&session, semantic_id, .Increment,
	)
	batches := alicorn.hosted_runtime_step(&session, 4)
	_ = alicorn.hosted_runtime_frame_submission_succeeded(&session)
	testing.expect(t, first_increment && second_increment && first_increment_status == .Ok &&
		second_increment_status == .Ok && batches.status == .Ok && batches.description_built &&
		app.gain == 0.7 && app.changes == 3 && app.wakes == 0,
		"multiple actions before a description should build from pending state and report one controlled-value change")

	if !apply_and_describe(t, &session, semantic_id, .Set_Value,
		numeric_value=0.83, has_numeric_value=true, now_ns=5) { return }
	testing.expect(t, app.gain == 0.8 && app.changes == 4 && app.wakes == 0,
		"numeric Set_Value should quantize through the slider's authored step")

	if !apply_and_describe(t, &session, semantic_id, .Set_Value,
		numeric_value=5, has_numeric_value=true, now_ns=6) { return }
	testing.expect(t, app.gain == 1 && app.changes == 5,
		"numeric Set_Value should clamp to the slider's maximum")

	// A valid action at the bound is consumed, but it must not create a queued
	// request, call the application's wake callback, or schedule another build.
	handled, status := alicorn.hosted_runtime_accessibility_action(&session, semantic_id, .Increment)
	idle := alicorn.hosted_runtime_step(&session, 6)
	rt, borrow_status = alicorn.hosted_runtime_borrow(&session)
	_, queued := alicorn.semantic_request_pop(rt)
	testing.expect(t, status == .Ok && handled && idle.status == .Ok &&
		!idle.description_built && !idle.render_required && borrow_status == .Ok &&
		!queued && app.wakes == 0 && app.queued_slider_actions == 0,
		"a no-op boundary adjustment should be consumed while leaving ui.run idle")

	rt, borrow_status = alicorn.hosted_runtime_borrow(&session)
	app_action_semantic, app_action_found := alicorn.semantic_node_lookup(rt, RUN_SLIDER_SEMANTIC_APP_ACTION)
	app_action_queued := alicorn.semantic_action_request(rt, RUN_SLIDER_SEMANTIC_APP_ACTION, .Press)
	slider_action_handled := alicorn.semantic_action_request(rt, semantic_id, .Decrement)
	delivery_status := alicorn.hosted_runtime_deliver_semantic_requests(&session)
	mixed_step := alicorn.hosted_runtime_step(&session, 7)
	_ = alicorn.hosted_runtime_frame_submission_succeeded(&session)
	rt, borrow_status = alicorn.hosted_runtime_borrow(&session)
	_, mixed_queue_remaining := alicorn.semantic_request_pop(rt)
	testing.expect(t, app_action_found && alicorn.semantic_actions_has(app_action_semantic.actions, .Press),
		"the logical application-owned menu action should remain advertised")
	testing.expect(t, app_action_queued && slider_action_handled && delivery_status == .Ok,
		"the mixed batch should accept both the app-owned action and built-in slider adjustment")
	testing.expect(t, mixed_step.status == .Ok && mixed_step.description_built && borrow_status == .Ok,
		"the mixed accessibility batch should request its next description")
	testing.expect(t, abs(app.gain-0.9) < 0.0001 && app.changes == 6,
		"the staged slider adjustment should be adopted by the next ui.run description")
	testing.expect(t, app.wakes == 1 && app.unrelated_semantic_requests == 1 &&
		app.queued_slider_actions == 0 && !mixed_queue_remaining,
		"on_wake should receive only the unrelated app-owned request, without a duplicate slider action")

	// The lower-level Runtime contract remains available to hosted applications
	// that deliberately own domain-operation processing.
	plain := alicorn.new_runtime(alicorn.Rect{0, 0, 240, 120})
	defer alicorn.destroy_runtime(&plain)
	ctx, should_build := alicorn.begin_frame(&plain)
	if should_build {
		alicorn.container_begin_simple(&ctx, .Root, key=alicorn.key_string("raw-slider-root"),
			style=alicorn.layout_style(.Column))
		_ = alicorn.slider_f32(&ctx, "Gain", 0.5, 0, 1, step=0.1,
			key=alicorn.key_string("raw-slider-semantic"), style=alicorn.layout_style(width=180, height=32))
		alicorn.container_end(&ctx)
		alicorn.end_frame(&ctx)
	}
	plain_id, plain_found := alicorn.node_by_key(&plain,
		alicorn.key_string("raw-slider-semantic"), .Slider)
	plain_semantic_id := alicorn.semantic_visual_id(plain_id)
	plain_handled := alicorn.semantic_action_request(&plain, plain_semantic_id, .Increment)
	plain_request, plain_queued := alicorn.semantic_request_pop(&plain)
	testing.expect(t, plain_found && plain_handled && plain_queued &&
		plain_request.action == .Increment && plain_request.id == plain_semantic_id,
		"raw Runtime slider requests should keep their explicit application-queue behavior")
	alicorn.semantic_request_event_destroy(&plain, &plain_request)

	// The WebGPU-style application-owned root bypasses run_describe, but still
	// uses the shared ui.run description adapter and must receive the same policy.
	app_owned := Run_Slider_Semantic_Test_App{gain=0.5, owns_root=true}
	app_owned_state := Hosted_Run_State(Run_Slider_Semantic_Test_App){
		app=&app_owned,
		render=run_slider_semantic_test_render,
		root_ownership=.Application,
	}
	app_owned_queue := Run_Hosted_Config_Test_Wake_Queue{}
	app_owned_config := run_hosted_config(
		&app_owned_state, 240, 120, 480, 240, 2,
		rawptr(&app_owned_queue), run_hosted_config_test_post_wake,
	)
	app_owned_session: alicorn.Hosted_Runtime
	if alicorn.hosted_runtime_init(&app_owned_session, app_owned_config) != .Ok {
		testing.expect(t, false, "application-owned ui.run fixture should initialize")
		return
	}
	defer alicorn.hosted_runtime_destroy(&app_owned_session)
	app_owned_first := alicorn.hosted_runtime_step(&app_owned_session, 1)
	_ = alicorn.hosted_runtime_frame_submission_succeeded(&app_owned_session)
	app_owned_rt, app_owned_borrow_status := alicorn.hosted_runtime_borrow(&app_owned_session)
	app_owned_slider, app_owned_found := alicorn.node_by_key(app_owned_rt,
		alicorn.key_string("ui-run-slider-semantic"), .Slider)
	app_owned_semantic_id := alicorn.semantic_visual_id(app_owned_slider)
	app_owned_handled, app_owned_action_status := alicorn.hosted_runtime_accessibility_action(
		&app_owned_session, app_owned_semantic_id, .Increment,
	)
	app_owned_step := alicorn.hosted_runtime_step(&app_owned_session, 2)
	_ = alicorn.hosted_runtime_frame_submission_succeeded(&app_owned_session)
	testing.expect(t, app_owned_first.status == .Ok && app_owned_first.description_built &&
		app_owned_borrow_status == .Ok && app_owned_found && app_owned_handled &&
		app_owned_action_status == .Ok && app_owned_step.status == .Ok &&
		app_owned_step.description_built && app_owned.gain == 0.6 && app_owned.changes == 1,
		"application-owned ui.run descriptions should apply built-in slider value actions too")
}
