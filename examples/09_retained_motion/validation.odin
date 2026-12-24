package main

// Scripted native checks for retained motion, selected by the --motion-* flags.
// They are tests of the host, not a pattern to copy.
//
// The checks count work and prove that a settled window is idle. A description
// after every timer would hide that, so this file uses host.Application, whose
// update policies default to .Explicit, and requests a description only in the
// phases that change what is shown.

import "core:fmt"
import alicorn "alicorn:runtime"
import host "alicorn:native/sdl_gpu"
import ui "alicorn:ui"

Validation :: struct {
	app: ^App,
	scheduler: host.Application_Scheduler,
	diagnostics: host.Application_Diagnostics,
	quit: host.Application_Quit_Request,
	smoke: bool,
	lifecycle: bool,
	shutdown: bool,
	inspector_review: bool,
	hidden_checkpoint_pending: bool,
	phase: Validation_Phase,
}

Validation_Phase :: enum { None, Retarget_A, Retarget_B, Retarget_C, Shutdown_Request, Visibility_Armed, Settled_Check, Idle_Check, Done }

validation_from_args :: proc(arguments: []string) -> (validation: Validation, requested: bool) {
	for argument in arguments {
		if argument == "--motion-validation" {
			// Make three rapid logical selection changes to interrupt the retained
			// response twice, then observe settlement and an idle interval before
			// bounded shutdown.
			// Run with --diagnostics to capture native scheduler counters.
			requested = true
			validation.smoke = true
		} else if argument == "--motion-lifecycle-validation" {
			// Use a slower certified response and hold the native window hidden
			// across a scheduled activity checkpoint, then restore before settlement.
			requested = true
			validation.lifecycle = true
		} else if argument == "--motion-validation-long" {
			// Use the same deterministic target sequence without the three-second
			// smoke exit, so native visibility/lifecycle checks can suspend the
			// window and restore it after the original settling deadline.
			requested = true
		} else if argument == "--shutdown-during-motion" {
			// Start a long retained response, then request a clean host shutdown
			// while the owner is still active. Exercises runtime teardown rather
			// than a settlement path; no smoke timeout is installed.
			requested = true
			validation.shutdown = true
		} else if argument == "--motion-inspector-review" {
			// Pair with --motion-validation and --inspector-motion to produce a
			// readable, repeatable native inspector capture of interrupted motion.
			requested = true
			validation.lifecycle = true
			validation.inspector_review = true
		}
	}
	return
}

validation_run :: proc(app: ^App, validation: ^Validation) {
	validation.app = app
	width, height := 720, 440
	if validation.inspector_review { width, height = 1440, 960 }
	host.Run(host.Application{
		state=rawptr(validation),
		title="Alicorn · Retained Motion",
		width=width,
		height=height,
		interaction_update_policy=.Correct_After_Interaction,
		on_initialize=validation_initialize,
		build=validation_build,
		on_services=validation_services,
		on_scheduled_wake=validation_scheduled_wake,
	}, smoke=validation.smoke)
}

validation_build :: proc(
	state: rawptr,
	rt: ^alicorn.Runtime,
	_logical_width, _logical_height: int,
	_dpi_scale: f32,
) -> alicorn.Node_ID {
	validation := cast(^Validation)state
	ctx, should_build := alicorn.begin_frame(rt)
	if !should_build { return 0 }
	root := alicorn.container_begin(&ctx, .Root, key="motion-root", style=ui.layout_style(grow=1))
	render(validation.app, &ctx)
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	return root
}

validation_initialize :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	validation := cast(^Validation)state
	if !validation.lifecycle && !validation.shutdown { return }
	long_response_theme := alicorn.DEFAULT_STYLE_THEME
	long_response_theme.motion_policy = alicorn.DEFAULT_MOTION_THEME_POLICY
	long_response_theme.motion_policy.translation.omega = 1.5
	validation.app.motion_theme = alicorn.style_theme_register(rt, long_response_theme)
}

validation_services :: proc(state: rawptr, services: host.Application_Services) {
	validation := cast(^Validation)state
	validation.scheduler = services.scheduler
	validation.diagnostics = services.diagnostics
	validation.quit = services.quit
	validation.phase = .Retarget_A
	_ = host.application_schedule_after(validation.scheduler, .Frequent, 100_000_000)
	host.application_diagnostic_event(validation.diagnostics, "motion.validation.ready")
}

validation_scheduled_wake :: proc(state: rawptr, rt: ^alicorn.Runtime, _class: host.Scheduled_Wake_Class) {
	validation := cast(^Validation)state
	switch validation.phase {
	case .Retarget_A:
		validation.app.selected = 1
		validation.app.rotation = 1
		validation.phase = .Retarget_B
		alicorn.invalidate_root(rt, "motion validation retarget")
		host.application_diagnostic_event(validation.diagnostics, "motion.validation.retarget_a")
		_ = host.application_schedule_after(validation.scheduler, .Frequent, 80_000_000)
	case .Retarget_B:
		validation.app.selected = 2
		validation.app.rotation = 2
		validation.phase = .Retarget_C
		alicorn.invalidate_root(rt, "motion validation retarget")
		host.application_diagnostic_event(validation.diagnostics, "motion.validation.retarget_b")
		_ = host.application_schedule_after(validation.scheduler, .Frequent, 80_000_000)
	case .Retarget_C:
		validation.app.selected = 0
		alicorn.invalidate_root(rt, "motion validation retarget")
		host.application_diagnostic_event(validation.diagnostics, "motion.validation.retarget_c")
		if validation.shutdown {
			// Request a clean host shutdown while the slow response is still
			// active. The host must retire the runtime, motion sidecars, and
			// scheduler state without a crash or a second presentation.
			validation.phase = .Shutdown_Request
			_ = host.application_schedule_after(validation.scheduler, .Frequent, 150_000_000)
		} else if validation.lifecycle {
			validation.phase = .Visibility_Armed
			_ = host.application_schedule_after(validation.scheduler, .Frequent, 120_000_000)
		} else {
			validation.phase = .Settled_Check
			_ = host.application_schedule_after(validation.scheduler, .Frequent, 1_500_000_000)
		}
	case .Shutdown_Request:
		activity := alicorn.motion_activity(rt)
		fmt.println("motion_validation", "shutdown_requested", "active_owners", activity.active_owners,
			"active_properties", activity.active_properties,
			"unestablished_deadlines", activity.unestablished_deadlines)
		host.application_diagnostic_event(
			validation.diagnostics, "motion.validation.shutdown_requested",
			u64(max(activity.active_owners, 0)),
		)
		validation.phase = .Done
		host.application_request_quit(validation.quit)
	case .Visibility_Armed:
		activity := alicorn.motion_activity(rt)
		fmt.println("motion_validation", "active_for_visibility", "active_owners", activity.active_owners,
			"active_properties", activity.active_properties, "unestablished_deadlines", activity.unestablished_deadlines)
		host.application_diagnostic_event(validation.diagnostics, "motion.validation.active_for_visibility", u64(max(activity.active_owners, 0)))
		validation.phase = .Settled_Check
		validation.hidden_checkpoint_pending = validation.lifecycle
		_ = host.application_schedule_after(validation.scheduler, .Frequent, 2_000_000_000)
	case .Settled_Check:
		activity := alicorn.motion_activity(rt)
		checkpoint_name := "settled_checkpoint"
		if validation.hidden_checkpoint_pending {
			checkpoint_name = "hidden_checkpoint"
			validation.hidden_checkpoint_pending = false
		}
		fmt.println("motion_validation", checkpoint_name, "active_owners", activity.active_owners,
			"active_properties", activity.active_properties, "unestablished_deadlines", activity.unestablished_deadlines)
		host.application_diagnostic_event(
			validation.diagnostics,
			fmt.tprintf("motion.validation.%s", checkpoint_name),
			u64(max(activity.active_owners, 0)),
		)
		if activity.active_owners == 0 {
			validation.phase = .Idle_Check
			_ = host.application_schedule_after(validation.scheduler, .Frequent, 1_000_000_000)
		} else {
			_ = host.application_schedule_after(validation.scheduler, .Frequent, 250_000_000)
		}
	case .Idle_Check:
		activity := alicorn.motion_activity(rt)
		fmt.println("motion_validation", "idle_checkpoint", "active_owners", activity.active_owners,
			"active_properties", activity.active_properties, "unestablished_deadlines", activity.unestablished_deadlines)
		host.application_diagnostic_event(validation.diagnostics, "motion.validation.idle_checkpoint")
		validation.phase = .Done
	case .None, .Done:
	}
}
