package main

// 09 · Retained Motion demonstrates intent-based decorative motion and opt-in
// layout continuity. The app declares targets or a continuity scope during
// ordinary UI description; the host injects time and Alicorn retains,
// retargets, samples, and schedules presentation independently.

import "core:fmt"
import "core:os"
import alicorn "alicorn:runtime"
import host "alicorn:native/sdl_gpu"
import ui "alicorn:ui"

TAB_COUNT :: 3

App :: struct {
	selected: int,
	rotation: int,
	logical_width: int,
	scheduler: host.Application_Scheduler,
	diagnostics: host.Application_Diagnostics,
	validation_mode: bool,
	lifecycle_validation: bool,
	shutdown_validation: bool,
	quit: host.Application_Quit_Request,
	hidden_checkpoint_pending: bool,
	motion_theme: alicorn.Style_Theme_ID,
	validation_phase: Motion_Validation_Phase,
}

Motion_Validation_Phase :: enum { None, Retarget_A, Retarget_B, Retarget_C, Shutdown_Request, Visibility_Armed, Settled_Check, Idle_Check, Done }

build_app :: proc(
	state: rawptr,
	rt: ^alicorn.Runtime,
	logical_width, _logical_height: int,
	_dpi_scale: f32,
) -> alicorn.Node_ID {
	app := cast(^App)state
	app.logical_width = logical_width
	ctx, should_build := alicorn.begin_frame(rt)
	if !should_build { return 0 }
	root := alicorn.container_begin(&ctx, .Root, key="motion-root", style=ui.layout_style(grow=1))
	if ui.column(&ctx, padding=24, gap=18, grow=1, label="motion-content") {
		ui.text(&ctx, "09 · Retained Motion", size=24)
		ui.text(&ctx, "Click a tab. Only the decorative marker moves; the application description and layout stay idle.")
		tab_width := max(f32(logical_width-48-16)/f32(TAB_COUNT), 120)
		tab_labels := [3]string{"Library", "Editor", "Settings"}
		if ui.row(&ctx, height=36, gap=8, label="motion-tabs") {
			for index in 0..<TAB_COUNT {
				if ui.button(
					&ctx, tab_labels[index],
					key=ui.key_u64(u64(index+1)),
					width=tab_width,
					height=36,
					state=ui.Button_State{selected=app.selected == index},
				) {
					app.selected = index
				}
			}
		}
		if ui.row(&ctx, height=4, label="motion-indicator-track") {
			motion_scope := alicorn.Style_Environment_Scope{}
			if app.motion_theme != 0 {
				motion_scope = alicorn.style_environment_push(
					&ctx, alicorn.Style_Environment{theme=app.motion_theme},
				)
			}
			indicator := alicorn.container_begin(
				&ctx,
				.Container,
				label="decorative-motion-indicator",
				key="motion-indicator",
				style=ui.layout_style(.Row, width=tab_width, height=4),
				color=alicorn.Color{0.30, 0.62, 0.98, 1},
			)
			target_x := f64(app.selected)*f64(tab_width+8)
			status := ui.motion(
				&ctx,
				indicator,
				ui.Motion_Target{translation=ui.Motion_Vector2{target_x, 0}, has_translation=true},
			)
			if status != .Ok {
				ui.text(&ctx, fmt.tprintf("Motion target rejected: %v", status))
			}
			alicorn.container_end(&ctx)
			if motion_scope.active { alicorn.style_environment_pop(&ctx, motion_scope) }
		}
		ui.text(&ctx, fmt.tprintf("Selected tab: %s", tab_labels[app.selected]))
		ui.text(&ctx, "The native scheduler coalesces all active motion records into one per-window presentation demand.")
		if ui.button(&ctx, "Rotate documents", width=160, height=32) {
			app.rotation += 1
			alicorn.invalidate_root(rt, "motion example documents rotated")
		}
		// The new order is laid out and clickable at once; only paint slides.
		document_labels := [4]string{"notes.md", "main.odin", "theme.json", "todo.txt"}
		if ui.row(&ctx, height=32, gap=8, label="motion-documents") {
			row := ctx.runtime.stack[len(ctx.runtime.stack)-1]
			_ = ui.motion_continuity(&ctx, row)
			for slot in 0..<len(document_labels) {
				index := (slot+app.rotation)%len(document_labels)
				_ = ui.button(&ctx, document_labels[index], key=ui.key_u64(u64(index+1)), width=120, height=32)
			}
		}
		if app.selected == 2 {
			if ui.panel(&ctx, key="settings-reveal", padding=12, gap=6, fill=ui.rgb(0x1B2430)) {
				panel := ctx.runtime.stack[len(ctx.runtime.stack)-1]
				ui.text(&ctx, "Settings preview", size=18)
				ui.text(&ctx, "A decorative panel reveals without changing target layout or input geometry.")
				status := ui.motion(
					&ctx,
					panel,
					ui.Motion_Target{
						translation=ui.Motion_Vector2{0, 0},
						opacity=1,
						has_translation=true,
						has_opacity=true,
					},
					.Reveal,
					ui.Motion_Vector2{0, 8},
				)
				if status != .Ok {
					ui.text(&ctx, fmt.tprintf("Panel reveal rejected: %v", status))
				}
			}
		}
	}
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	return root
}

initialize_app :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)state
	if !app.lifecycle_validation && !app.shutdown_validation { return }
	long_response_theme := alicorn.DEFAULT_STYLE_THEME
	long_response_theme.motion_policy = alicorn.DEFAULT_MOTION_THEME_POLICY
	long_response_theme.motion_policy.translation.omega = 1.5
	app.motion_theme = alicorn.style_theme_register(rt, long_response_theme)
}

services_app :: proc(state: rawptr, services: host.Application_Services) {
	app := cast(^App)state
	app.scheduler = services.scheduler
	app.diagnostics = services.diagnostics
	app.quit = services.quit
	if app.validation_mode {
		app.validation_phase = .Retarget_A
		_ = host.application_schedule_after(app.scheduler, .Frequent, 100_000_000)
		host.application_diagnostic_event(app.diagnostics, "motion.validation.ready")
	}
}

scheduled_wake_app :: proc(state: rawptr, rt: ^alicorn.Runtime, _class: host.Scheduled_Wake_Class) {
	app := cast(^App)state
	switch app.validation_phase {
	case .Retarget_A:
		app.selected = 1
		app.rotation = 1
		app.validation_phase = .Retarget_B
		alicorn.invalidate_root(rt, "motion validation retarget")
		host.application_diagnostic_event(app.diagnostics, "motion.validation.retarget_a")
		_ = host.application_schedule_after(app.scheduler, .Frequent, 80_000_000)
	case .Retarget_B:
		app.selected = 2
		app.rotation = 2
		app.validation_phase = .Retarget_C
		alicorn.invalidate_root(rt, "motion validation retarget")
		host.application_diagnostic_event(app.diagnostics, "motion.validation.retarget_b")
		_ = host.application_schedule_after(app.scheduler, .Frequent, 80_000_000)
	case .Retarget_C:
		app.selected = 0
		alicorn.invalidate_root(rt, "motion validation retarget")
		host.application_diagnostic_event(app.diagnostics, "motion.validation.retarget_c")
		if app.shutdown_validation {
			// Request a clean host shutdown while the slow response is still
			// active. The host must retire the runtime, motion sidecars, and
			// scheduler state without a crash or a second presentation.
			app.validation_phase = .Shutdown_Request
			_ = host.application_schedule_after(app.scheduler, .Frequent, 150_000_000)
		} else if app.lifecycle_validation {
			app.validation_phase = .Visibility_Armed
			_ = host.application_schedule_after(app.scheduler, .Frequent, 120_000_000)
		} else {
			app.validation_phase = .Settled_Check
			_ = host.application_schedule_after(app.scheduler, .Frequent, 1_500_000_000)
		}
	case .Shutdown_Request:
		activity := alicorn.motion_activity(rt)
		fmt.println("motion_validation", "shutdown_requested", "active_owners", activity.active_owners,
			"active_properties", activity.active_properties,
			"unestablished_deadlines", activity.unestablished_deadlines)
		host.application_diagnostic_event(
			app.diagnostics, "motion.validation.shutdown_requested",
			u64(max(activity.active_owners, 0)),
		)
		app.validation_phase = .Done
		host.application_request_quit(app.quit)
	case .Visibility_Armed:
		activity := alicorn.motion_activity(rt)
		fmt.println("motion_validation", "active_for_visibility", "active_owners", activity.active_owners,
			"active_properties", activity.active_properties, "unestablished_deadlines", activity.unestablished_deadlines)
		host.application_diagnostic_event(app.diagnostics, "motion.validation.active_for_visibility", u64(max(activity.active_owners, 0)))
		app.validation_phase = .Settled_Check
		app.hidden_checkpoint_pending = app.lifecycle_validation
		_ = host.application_schedule_after(app.scheduler, .Frequent, 2_000_000_000)
	case .Settled_Check:
		activity := alicorn.motion_activity(rt)
		checkpoint_name := "settled_checkpoint"
		if app.hidden_checkpoint_pending {
			checkpoint_name = "hidden_checkpoint"
			app.hidden_checkpoint_pending = false
		}
		fmt.println("motion_validation", checkpoint_name, "active_owners", activity.active_owners,
			"active_properties", activity.active_properties, "unestablished_deadlines", activity.unestablished_deadlines)
		host.application_diagnostic_event(
			app.diagnostics,
			fmt.tprintf("motion.validation.%s", checkpoint_name),
			u64(max(activity.active_owners, 0)),
		)
		if activity.active_owners == 0 {
			app.validation_phase = .Idle_Check
			_ = host.application_schedule_after(app.scheduler, .Frequent, 1_000_000_000)
		} else {
			_ = host.application_schedule_after(app.scheduler, .Frequent, 250_000_000)
		}
	case .Idle_Check:
		activity := alicorn.motion_activity(rt)
		fmt.println("motion_validation", "idle_checkpoint", "active_owners", activity.active_owners,
			"active_properties", activity.active_properties, "unestablished_deadlines", activity.unestablished_deadlines)
		host.application_diagnostic_event(app.diagnostics, "motion.validation.idle_checkpoint")
		app.validation_phase = .Done
	case .None, .Done:
		// Ordinary applications don't install this callback. In validation mode,
		// it only advances the bounded retarget/settlement/idle checkpoints.
	}
}

main :: proc() {
	app := App{}
	validation_smoke := false
	inspector_review := false
	for argument in os.args {
		if argument == "--motion-validation" {
			// Make three rapid logical selection changes to interrupt the retained
			// response twice, then observe settlement and an idle interval before
			// bounded shutdown.
			// Run with --diagnostics to capture native scheduler counters.
			app.validation_mode = true
			validation_smoke = true
		} else if argument == "--motion-lifecycle-validation" {
			// Use a slower certified response and hold the native window hidden
			// across a scheduled activity checkpoint, then restore before settlement.
			app.validation_mode = true
			app.lifecycle_validation = true
		} else if argument == "--motion-validation-long" {
			// Use the same deterministic target sequence without the three-second
			// smoke exit, so native visibility/lifecycle checks can suspend the
			// window and restore it after the original settling deadline.
			app.validation_mode = true
		} else if argument == "--shutdown-during-motion" {
			// Start a long retained response, then request a clean host shutdown
			// while the owner is still active. Exercises runtime teardown rather
			// than a settlement path; no smoke timeout is installed.
			app.validation_mode = true
			app.shutdown_validation = true
		} else if argument == "--motion-inspector-review" {
			// Pair with --motion-validation and --inspector-motion to produce a
			// readable, repeatable native inspector capture of interrupted motion.
			app.validation_mode = true
			app.lifecycle_validation = true
			inspector_review = true
		}
	}
	width, height := 720, 440
	if inspector_review { width, height = 1440, 960 }
	host.Run(host.Application{
		state=rawptr(&app),
		title="Alicorn · Retained Motion",
		width=width,
		height=height,
		interaction_update_policy=.Correct_After_Interaction,
		on_initialize=initialize_app,
		build=build_app,
		on_services=services_app,
		on_scheduled_wake=scheduled_wake_app,
	}, smoke=validation_smoke)
}
