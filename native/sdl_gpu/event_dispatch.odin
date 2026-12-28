package alicorn_sdl_gpu

import "core:fmt"
import alicorn "../../runtime"
import "vendor:sdl3"
import sdl_host "alicorn:host/sdl3/input"
import host_bindings "alicorn:host/bindings"

native_scroll_event_from_sdl :: proc(wheel: sdl3.MouseWheelEvent, modifiers: alicorn.Input_Modifiers) -> alicorn.Scroll_Event {
	return sdl_host.scroll_event_from_sdl(wheel, modifiers)
}

// native_binding_dispatch delivers one resolved application binding under the
// same native-command cause and enabled gate as a menu accelerator. Command
// identity stays application-owned: Action_ID needs no new enum case.
native_binding_dispatch :: proc(data: rawptr, rt: ^alicorn.Runtime, command: alicorn.Action_ID) -> bool {
	application := cast(^Application)data
	if application == nil || application.on_command == nil { return false }
	if !alicorn.menu_command_enabled(application.menus, rt, command) { return false }
	cause := alicorn.cause_begin(rt, .Native_Command, "application command binding", command)
	application.on_command(application.state, rt, command)
	alicorn.invalidate_root(rt, "application command binding")
	alicorn.cause_end(rt, cause)
	return true
}

native_drag_autoscroll_update :: proc(rt: ^alicorn.Runtime, deadline_ns: ^u64, now_ns: u64) {
	if deadline_ns == nil { return }
	if rt == nil || !alicorn.drag_autoscroll_can_step(rt) {
		deadline_ns^ = 0
		return
	}
	if deadline_ns^ == 0 {
		deadline_ns^ = now_ns+NATIVE_DRAG_AUTOSCROLL_INTERVAL_NS
		return
	}
	if now_ns < deadline_ns^ { return }
	_ = alicorn.drag_autoscroll_step(rt, NATIVE_DRAG_AUTOSCROLL_INTERVAL_NS)
	if alicorn.drag_autoscroll_can_step(rt) {
		deadline_ns^ = now_ns+NATIVE_DRAG_AUTOSCROLL_INTERVAL_NS
	} else {
		deadline_ns^ = 0
	}
}

pump_events :: proc(
	window: ^sdl3.Window,
	rt: ^alicorn.Runtime,
	metrics: ^Window_Metrics,
	quit_requested: ^bool,
	logical_resize_events, pixel_resize_events, scale_events: ^int,
	text_input_events, composition_events: ^int,
	app_text: ^string,
	manual_log := false,
	application: ^Application = nil,
	diagnostics_capture_requested: ^bool = nil,
	debug_bounds: ^bool = nil,
	telemetry: ^Native_Text_Event_Telemetry = nil,
	wake_event: sdl3.EventType = .FIRST,
	wake_event_enabled := false,
	application_waker: ^Native_Application_Waker = nil,
	host_wake_event: sdl3.EventType = .FIRST,
	host_wake_event_enabled := false,
	wait_for_event := false,
	event_waits: ^u64 = nil,
	event_wait_event_returns: ^u64 = nil,
	event_wait_timeouts: ^u64 = nil,
	event_wait_timeout_zero_ms: ^u64 = nil,
	event_wait_timeout_one_ms: ^u64 = nil,
	event_wait_timeout_two_plus_ms: ^u64 = nil,
	event_wait_indefinite: ^u64 = nil,
	event_wait_elapsed_ns: ^u64 = nil,
	event_wait_elapsed_max_ns: ^u64 = nil,
	event_wait_elapsed_under_100us: ^u64 = nil,
	event_wait_elapsed_under_500us: ^u64 = nil,
	event_wait_elapsed_under_1ms: ^u64 = nil,
	wake_events: ^u64 = nil,
	native_host_wake_events: ^u64 = nil,
	wait_timeout_ms: sdl3.Sint32 = -1,
	wait_timed_out: ^bool = nil,
	native_menu: ^Native_Menu_Runtime = nil,
	last_user_interaction_ns: ^u64 = nil,
	text_input_state: ^Native_Text_Input_State = nil,
	text_input_coordinator: ^Native_Text_Input_Coordinator = nil,
	pointer_modifier_state: ^sdl3.Keymod = nil,
	pointer_button_state: ^Native_Pointer_Button_State = nil,
	devtools_hud: ^Native_DevTools_HUD = nil,
	devtools_hud_redraw_pending: ^bool = nil,
	devtools_last_cause: ^alicorn.Cause_Context = nil,
	inspector: ^Native_Inspector_Overlay = nil,
	accessibility: ^Native_Accessibility_Host = nil,
	appearance_monitor: ^Native_Appearance_Monitor = nil,
	flight_recorder: ^Native_Flight_Recorder = nil,
	secondary_manager: ^Native_Secondary_Window_Manager = nil,
	secondary_child: ^Native_Secondary_Window = nil,
	replay_secondary_events := false,
	motion_scheduler_state: ^Native_Motion_Scheduler_State = nil,
	motion_host_gpu_submissions: u64 = 0,
	motion_breadcrumbs: ^Native_Breadcrumb_Recorder = nil,
	bindings: ^host_bindings.Binding_Service = nil,
) {
	if replay_secondary_events {
		defer native_secondary_window_replay_event_clear(secondary_child)
	}
	if telemetry != nil { telemetry.events_this_pump = 0 }
	// Leave the next SDL event pending until the application loop replays the
	// bounded child queue at its existing safe point. Do not wait while full.
	if !replay_secondary_events && native_secondary_window_event_queue_full(secondary_manager) { return }
	mod_state := sdl3.GetModState()
	if pointer_modifier_state != nil { mod_state = pointer_modifier_state^ }
	event: sdl3.Event
	when ODIN_OS == .Darwin {
		pump_platform_events()
	}
	has_event := false
	if wait_for_event {
		wait_started_ns: u64 = 0
		if event_wait_elapsed_ns != nil { wait_started_ns = u64(sdl3.GetTicksNS()) }
		if event_waits != nil { event_waits^ += 1 }
		if wait_timeout_ms >= 0 {
			if wait_timeout_ms == 0 && event_wait_timeout_zero_ms != nil { event_wait_timeout_zero_ms^ += 1 }
			else if wait_timeout_ms == 1 && event_wait_timeout_one_ms != nil { event_wait_timeout_one_ms^ += 1 }
			else if wait_timeout_ms >= 2 && event_wait_timeout_two_plus_ms != nil { event_wait_timeout_two_plus_ms^ += 1 }
			has_event = sdl3.WaitEventTimeout(&event, wait_timeout_ms)
		} else {
			if event_wait_indefinite != nil { event_wait_indefinite^ += 1 }
			has_event = sdl3.WaitEvent(&event)
		}
		if has_event {
			if event_wait_event_returns != nil { event_wait_event_returns^ += 1 }
		} else {
			if wait_timeout_ms >= 0 && event_wait_timeouts != nil { event_wait_timeouts^ += 1 }
			if wait_timed_out != nil { wait_timed_out^ = true }
		}
		if event_wait_elapsed_ns != nil {
			wait_finished_ns := u64(sdl3.GetTicksNS())
			wait_elapsed_ns := wait_finished_ns-wait_started_ns if wait_finished_ns >= wait_started_ns else 0
			event_wait_elapsed_ns^ += wait_elapsed_ns
			if event_wait_elapsed_max_ns != nil { event_wait_elapsed_max_ns^ = max(event_wait_elapsed_max_ns^, wait_elapsed_ns) }
			if wait_elapsed_ns < 100_000 && event_wait_elapsed_under_100us != nil {
				event_wait_elapsed_under_100us^ += 1
			} else if wait_elapsed_ns < 500_000 && event_wait_elapsed_under_500us != nil {
				event_wait_elapsed_under_500us^ += 1
			} else if wait_elapsed_ns < 1_000_000 && event_wait_elapsed_under_1ms != nil {
				event_wait_elapsed_under_1ms^ += 1
			}
		}
	} else {
		has_event = native_event_next(&event, secondary_child, replay_secondary_events)
	}
	for has_event {
		// Keep the public Runtime clock query in the host's monotonic domain
		// for application callbacks dispatched directly from this event batch.
		if rt != nil { _ = native_motion_clock_set_current_time(rt) }
		if secondary_manager != nil && !replay_secondary_events && secondary_manager.child != nil {
			event_window := native_event_window_id(event)
			if native_secondary_window_routes_event(secondary_manager, event) {
				if !native_secondary_window_enqueue_event(secondary_manager, event) {
					// A dropped wake must not leave its flag set, or every later
					// request would coalesce into an event that no longer exists.
					if event.type == secondary_manager.child.wake_state.event_type {
						_ = native_application_wake_take(&secondary_manager.child.wake_state)
					}
					fmt.println("secondary_window", "event_delivery_failed", "window", secondary_manager.child.window_id,
						"event", event.type, "payload copy or queue allocation failed")
				}
				if native_secondary_window_event_queue_full(secondary_manager) { break }
				has_event = native_event_next(&event, secondary_child, replay_secondary_events)
				continue
			}
			if event_window != 0 && event_window != sdl3.GetWindowID(window) {
				has_event = native_event_next(&event, secondary_child, replay_secondary_events)
				continue
			}
		}
		if secondary_child != nil && replay_secondary_events {
			event_window := native_event_window_id(event)
			if event_window != 0 && event_window != sdl3.GetWindowID(window) {
				has_event = native_event_next(&event, secondary_child, true)
				continue
			}
		}
		// The primary window is polled before the child queue is replayed at the
		// ordinary application safe point. Before accepting primary focus, drain
		// earlier child events in order so a queued Japanese commit is delivered
		// before the child's focus-loss event retires Cocoa's shared editor.
		if secondary_manager != nil {
			if child := secondary_manager.child; child != nil &&
				native_text_input_should_replay_child_before_primary_focus(
					event.type,
					replay_secondary_events,
					len(child.event_queue)-child.event_queue_read,
				) {
				pump_events(
				child.window, child.runtime, &child.metrics, &child.quit_requested,
				&child.logical_resize_events, &child.pixel_resize_events, &child.scale_events,
				&child.text_input_events, &child.composition_events, &child.platform_text,
				application=&child.application,
				diagnostics_capture_requested=diagnostics_capture_requested,
				wake_event=child.wake_state.event_type,
				wake_event_enabled=true,
				application_waker=&child.wake_state,
				host_wake_event=child.host_wake_state.event_type,
				host_wake_event_enabled=true,
				native_host_wake_events=&child.timing.native_host_wake_events,
				native_menu=&child.native_menu,
				last_user_interaction_ns=&child.last_user_interaction_ns,
				text_input_state=&child.text_input_state,
				text_input_coordinator=text_input_coordinator,
				pointer_modifier_state=&child.pointer_modifier_state,
				pointer_button_state=&child.pointer_button_state,
				accessibility=&child.accessibility_host,
				appearance_monitor=&child.appearance_monitor,
				flight_recorder=&child.flight_recorder,
				secondary_manager=secondary_manager,
				secondary_child=child,
				replay_secondary_events=true,
				)
			}
		}
		// This event only returns the sleeping host loop to its compositor. It
		// must not enter application callbacks, pointer routing, or interaction
		// telemetry. Application producers use the distinct wake_event below.
		if host_wake_event_enabled && event.type == host_wake_event {
			if native_host_wake_events != nil { native_host_wake_events^ += 1 }
			if appearance_monitor != nil {
				_ = native_appearance_monitor_refresh(appearance_monitor, rt)
				if native_menu != nil {
					native_menu_accessibility_appearance_changed(
						native_menu,
						appearance_monitor.snapshot.preferences.increased_contrast,
					)
				}
			}
			// AccessKit action callbacks can arrive off the window thread. They
			// enqueue immutable requests and use this host-only wake to route them
			// through Alicorn's semantic action path on the UI thread.
			// Application-owned requests then reach on_wake here, as on every host.
			if accessibility != nil { native_accessibility_drain_actions(accessibility, rt) }
			if alicorn.semantic_requests_undelivered(rt) {
				native_application_deliver_wake(application, rt, application_waker, devtools_last_cause)
			}
			has_event = native_event_next(&event, secondary_child, replay_secondary_events)
			continue
		}
		// SDL mouse-button events carry no modifier snapshot. Track keyboard
		// snapshots in queue order; GetModState seeds the pump and focus gain.
		pointer_modifier_state_update(pointer_modifier_state, event)
		if event.type == .KEY_DOWN || event.type == .KEY_UP ||
			event.type == .WINDOW_FOCUS_LOST || event.type == .WINDOW_FOCUS_GAINED {
			if pointer_modifier_state != nil { mod_state = pointer_modifier_state^ }
		}
		pointer, pointer_ok := pointer_from_sdl_with_modifiers(event, mod_state, pointer_button_state)
		is_pointer_event := event.type == .MOUSE_MOTION || event.type == .MOUSE_BUTTON_DOWN || event.type == .MOUSE_BUTTON_UP
		when ODIN_OS == .Darwin {
			if pointer_ok && is_pointer_event {
				pointer = native_darwin_titlebar_translate_pointer(native_menu, pointer, event)
			}
		}
		pointer_window_x, pointer_window_y := pointer.x, pointer.y
		pointer_in_application := true
		wheel_in_application := true
		when ODIN_OS == .Darwin {
		}
		if native_menu != nil {
			inset_top := native_menu.content_inset_top
			if text_input_state != nil { text_input_state.content_inset_top = inset_top }
			if inset_top > 0 && pointer_ok {
				mapped_x, mapped_y, in_app := native_application_point_from_window(
					native_content_transform_make(f32(metrics.window_logical_height), inset_top), pointer.x, pointer.y,
				)
				pointer_in_application = in_app
				pointer_ok = in_app
				if in_app {
					pointer.x, pointer.y = mapped_x, mapped_y
				} else if alicorn.pointer_capture_owner(rt) != 0 {
					// Preserve the captured interaction until native chrome takes
					// ownership; a later nonclient event sends its explicit Cancel.
					pointer.y = 0
					pointer_ok = true
				}
			}
			if inset_top > 0 && event.type == .MOUSE_WHEEL {
				mapped_x, mapped_y, in_app := native_application_point_from_window(
					native_content_transform_make(f32(metrics.window_logical_height), inset_top),
					event.wheel.mouse_x, event.wheel.mouse_y,
				)
				wheel_in_application = in_app
				if in_app {
					event.wheel.mouse_x = mapped_x
					event.wheel.mouse_y = mapped_y
				}
			}
		}
		if telemetry != nil { telemetry.events_received_sequence += 1 }
		if last_user_interaction_ns != nil && native_event_is_user_interaction(event.type) {
			last_user_interaction_ns^ = u64(sdl3.GetTicksNS())
		}
		menu_key_handled := false
		when ODIN_OS == .Windows {
			if event.type == .KEY_DOWN && event.key.down {
				menu_key_handled = native_menu_handle_keydown(native_menu, int(event.key.key), event.key.mod)
			}
		}
		if menu_key_handled {
			has_event = native_event_next(&event, secondary_child, replay_secondary_events)
			continue
		}
		event_inside_app := true
		if event.type == .MOUSE_MOTION || event.type == .MOUSE_BUTTON_DOWN || event.type == .MOUSE_BUTTON_UP {
			event_inside_app = pointer_in_application && pointer_ok
		} else if event.type == .MOUSE_WHEEL {
			event_inside_app = wheel_in_application
		}
		if event_inside_app && native_inspector_route_event(
			inspector, rt, event, mod_state, application, text_input_state, window,
			text_input_coordinator,
			translated_pointer=pointer, translated_pointer_ok=pointer_ok,
		) {
			// Host diagnostics are available while the inspector owns input. Do
			// not pass these keys through app shortcut or text routing first.
			if event.type == .KEY_DOWN && event.key.down && !event.key.repeat {
				if event.key.key == sdl3.K_F12 && diagnostics_capture_requested != nil { diagnostics_capture_requested^ = true }
				if event.key.key == sdl3.K_F11 && debug_bounds != nil {
					debug_bounds^ = !debug_bounds^
					if inspector != nil { inspector.redraw_pending = true }
				}
				if event.key.key == sdl3.K_F10 && !native_text_modifier(event.key.mod, sdl3.KMOD_SHIFT) && devtools_hud != nil {
					native_devtools_hud_toggle(devtools_hud)
					if devtools_hud_redraw_pending != nil { devtools_hud_redraw_pending^ = true }
				}
			}
			has_event = native_event_next(&event, secondary_child, replay_secondary_events)
			continue
		}
		if telemetry != nil {
			event_timestamp: u64 = 0
			#partial switch event.type {
			case .KEY_DOWN, .KEY_UP: event_timestamp = u64(event.key.timestamp)
			case .TEXT_INPUT: event_timestamp = u64(event.text.timestamp)
			case .TEXT_EDITING: event_timestamp = u64(event.edit.timestamp)
			case .MOUSE_MOTION: event_timestamp = u64(event.motion.timestamp)
			case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP: event_timestamp = u64(event.button.timestamp)
			case .MOUSE_WHEEL: event_timestamp = u64(event.wheel.timestamp)
			}
			if event_timestamp != 0 { native_note_input_event(telemetry, event_timestamp) }
		}
		if manual_log {
			if event.type == .WINDOW_FOCUS_GAINED {
				fmt.println("sdl_event", "WINDOW_FOCUS_GAINED")
			} else if event.type == .WINDOW_FOCUS_LOST {
				fmt.println("sdl_event", "WINDOW_FOCUS_LOST")
			} else if event.type == .MOUSE_BUTTON_DOWN || event.type == .MOUSE_BUTTON_UP {
				fmt.println("sdl_event", "MOUSE_BUTTON", "x", event.button.x, "y", event.button.y, "button", event.button.button, "down", event.button.down)
			}
		}
		if event.type == .QUIT || event.type == .WINDOW_CLOSE_REQUESTED {
			close_result := Application_Close_Result.Allow
			if application != nil {
				close_result = alicorn.application_close_request_deliver(
					rt, application.state, application.on_close_requested, application.wake_update_policy,
				)
			}
			if close_result == .Allow { quit_requested^ = true }
		}
		if event.type == .WINDOW_MOVED { native_accessibility_window_bounds_update(accessibility) }
		if event.type == .WINDOW_FOCUS_LOST {
			when ODIN_OS == .Darwin {
				if native_menu != nil { native_darwin_titlebar_cancel_gesture(native_menu) }
			}
			native_accessibility_focus_changed(accessibility, false)
			alicorn.context_menu_close(rt)
			alicorn.tooltip_dismiss(rt)
			if bindings != nil { _ = host_bindings.binding_service_cancel(bindings) }
			alicorn.text_caret_blink_set_window_active(rt, false)
			if text_input_state != nil {
				text_input_state.window_focused = false
				native_cancel_current_text_composition(application, rt, text_input_state, "window focus lost")
			}
			// SDL releases its automatic mouse capture when focus leaves the
			// window. Drop the matching retained press/drag state as well so a
			// later motion cannot resume an abandoned scrollbar or split drag.
			captured := alicorn.pointer_capture_owner(rt)
			scope_captured := alicorn.interaction_pointer_capture_owner(rt) != 0 ||
				alicorn.interaction_pointer_capture_pending(rt)
			cancel_cause := alicorn.pointer_cause_begin(rt, .Cancel)
			if devtools_last_cause != nil { devtools_last_cause^ = cancel_cause.cause }
			_ = alicorn.cancel_pointer_capture(rt)
			_ = native_dispatch_drag_event(application, rt)
			if application != nil && application.on_pointer != nil && !scope_captured {
				cancelled_pointer := alicorn.Pointer_Event{kind=.Cancel}
				if key, key_ok := alicorn.node_identity_key(rt, captured); key_ok {
					cancelled_pointer.target_key = key
				}
				application.on_pointer(application.state, rt, cancelled_pointer, captured)
			}
			alicorn.cause_end(rt, cancel_cause)
		}
		if event.type == .WINDOW_MOUSE_LEAVE {
			alicorn.tooltip_dismiss(rt)
		}
		if event.type == .WINDOW_FOCUS_GAINED && text_input_state != nil {
			text_input_state.window_focused = true
		}
		if event.type == .WINDOW_FOCUS_GAINED {
			alicorn.text_caret_blink_set_window_active(rt, true)
		}
		if event.type == .WINDOW_FOCUS_GAINED {
			native_accessibility_focus_changed(accessibility, true)
		}
		// One bounded turn: every wake delivered in this event batch shares the
		// single description the host builds after the batch (#304). Draining
		// accessibility actions first lets one on_wake serve them as well (#309).
		// The flag is consumed even without an on_wake, so later requests still
		// wake the loop.
		if wake_event_enabled && event.type == wake_event && native_application_wake_take(application_waker) &&
			application != nil && application.on_wake != nil {
			if wake_events != nil { wake_events^ += 1 }
			if accessibility != nil { native_accessibility_drain_actions(accessibility, rt) }
			native_application_deliver_wake(application, rt, application_waker, devtools_last_cause)
		}
		pointer_target := alicorn.Node_ID(0)
		pointer_cause_id: u64 = 0
		captured_before := rt.captured_node
		captured_before_info, captured_before_valid := alicorn.node_info(rt, captured_before)
		split_owner_before, split_position_before, split_dragging_before, split_before_valid :=
			native_flight_pointer_split_state(rt, captured_before)
		captured_split_move := pointer.kind == .Move && captured_before_valid && captured_before_info.kind == .Split_Handle
		callback_available := application != nil &&
			(application.on_pointer != nil || alicorn.interaction_scope_has_input(rt))
		callback_called := false
		callback_blocked_by_context_menu := false
		callback_blocked_by_drag := false
		if pointer_ok {
			if pointer.kind == .Down && bindings != nil {
				_ = host_bindings.binding_service_cancel(bindings)
			}
			pointer_cause := alicorn.pointer_cause_begin(rt, pointer.kind)
			pointer_cause_id = pointer_cause.cause.id
			if devtools_last_cause != nil { devtools_last_cause^ = pointer_cause.cause }
			pointer_target = alicorn.process_pointer(rt, pointer)
			if key, key_ok := alicorn.node_identity_key(rt, pointer_target); key_ok {
				pointer.target_key = key
			}
			drag_event_dispatched := native_dispatch_drag_event(application, rt)
			drag_consumed := drag_event_dispatched || alicorn.drag_is_active(rt)
			callback_blocked_by_context_menu = alicorn.context_menu_pointer_consumed(rt)
			// A captured split must keep its app callback: virtualized/wrapped
			// children may need their application-owned measurement refreshed as
			// the runtime updates the retained split geometry.
			callback_blocked_by_drag = drag_consumed && !captured_split_move &&
				alicorn.interaction_pointer_capture_owner(rt) == 0 &&
				!alicorn.interaction_pointer_capture_pending(rt)
			callback_called = callback_available && !callback_blocked_by_context_menu && !callback_blocked_by_drag
			if callback_called {
				_ = alicorn.application_dispatch_pointer(rt, application.state, application.on_pointer, pointer, pointer_target)
			}
			_ = alicorn.text_menu_offer_pointer(rt, pointer, pointer_target)
			alicorn.cause_end(rt, pointer_cause)
		}
		if is_pointer_event && flight_recorder != nil {
			captured_after := rt.captured_node
			target_info, target_valid := alicorn.node_info(rt, pointer_target)
			captured_after_info, captured_after_valid := alicorn.node_info(rt, captured_after)
			split_candidate := captured_before
			if split_candidate == 0 { split_candidate = captured_after }
			if split_candidate == 0 { split_candidate = pointer_target }
			split_owner_after, split_position_after, split_dragging_after, split_after_valid := native_flight_pointer_split_state(rt, split_candidate)
			split_owner := split_owner_before
			split_state_valid := split_before_valid && split_after_valid && split_owner_before == split_owner_after
			if !split_before_valid && split_after_valid {
				split_owner = split_owner_after
				split_position_before = split_position_after
				split_dragging_before = false if pointer.kind == .Down else split_dragging_after
				split_state_valid = true
			}
			flight_recorder_sample := Native_Pointer_Event_Sample{
				timestamp_ns=u64(sdl3.GetTicksNS()),
				cause_id=pointer_cause_id,
				kind=pointer.kind,
				window_x=pointer_window_x,
				window_y=pointer_window_y,
				x=pointer.x,
				y=pointer.y,
				inside_application=pointer_in_application && pointer_ok,
				button=pointer.button,
				target=pointer_target,
				target_kind=target_info.kind,
				target_valid=target_valid,
				captured_before=captured_before,
				captured_after=captured_after,
				captured_before_kind=captured_before_info.kind,
				captured_after_kind=captured_after_info.kind,
				captured_before_valid=captured_before_valid,
				captured_after_valid=captured_after_valid,
				split_owner=split_owner,
				split_position_before=split_position_before,
				split_position_after=split_position_after,
				split_dragging_before=split_dragging_before,
				split_dragging_after=split_dragging_after,
				split_state_valid=split_state_valid,
				callback_available=callback_available,
				callback_called=callback_called,
				pointer_dispatched=pointer_ok,
				callback_blocked_by_context_menu=callback_blocked_by_context_menu,
				callback_blocked_by_drag=callback_blocked_by_drag,
				invalidated=rt.invalidated,
				layout_pending=alicorn.layout_is_pending(rt),
				presentation_pending=alicorn.presentation_needs_frame(rt),
				presentation_revision=rt.presentation_revision,
				submitted_revision=rt.submitted_revision,
			}
			native_flight_pointer_record(flight_recorder, flight_recorder_sample)
		}
		if application != nil && event.type == .MOUSE_WHEEL { alicorn.tooltip_dismiss(rt) }
		if application != nil && event.type == .MOUSE_WHEEL && wheel_in_application {
			scroll_cause := alicorn.cause_begin(rt, .Scroll, "mouse wheel")
			if devtools_last_cause != nil { devtools_last_cause^ = scroll_cause.cause }
			scroll_event := native_scroll_event_from_sdl(event.wheel, pointer_modifiers_from_sdl(sdl3.GetModState()))
			_ = alicorn.application_dispatch_scroll(rt, application.state, scroll_event, application.on_scroll_capture, application.on_scroll)
			alicorn.cause_end(rt, scroll_cause)
		}
		if event.type == .KEY_DOWN && event.key.down {
			alicorn.tooltip_dismiss(rt)
			key_cause := alicorn.cause_begin(rt, .Keyboard, "SDL key down")
			if devtools_last_cause != nil { devtools_last_cause^ = key_cause.cause }
			context_key := native_context_menu_key_from_sdl(event.key.key)
			context_menu_handled := alicorn.application_dispatch_overlay_key(
				rt, context_key, is_tab=event.key.key == sdl3.K_TAB,
				reverse_tab=native_text_modifier(event.key.mod, sdl3.KMOD_SHIFT),
				repeat=event.key.repeat,
			)
			drag_cancelled := false
			if !context_menu_handled && event.key.key == sdl3.K_ESCAPE && alicorn.drag_is_active(rt) {
				_ = alicorn.drag_cancel(rt)
				_ = native_dispatch_drag_event(application, rt)
				drag_cancelled = true
			}
			menu_shortcut_handled := !context_menu_handled && !drag_cancelled &&
				!native_text_composition_active(rt, text_input_state) &&
				native_menu_try_shortcut(native_menu, int(event.key.key), event.key.mod, event.key.repeat)
			devtools_hotkey_handled := false
			if !menu_shortcut_handled && event.key.key == sdl3.K_F10 &&
				!native_text_modifier(event.key.mod, sdl3.KMOD_SHIFT) && !event.key.repeat && devtools_hud != nil {
				native_devtools_hud_toggle(devtools_hud)
				if devtools_hud_redraw_pending != nil { devtools_hud_redraw_pending^ = true }
				devtools_hotkey_handled = true
			}
			// Application-owned bindings run after native menu accelerators and
			// host diagnostics, and before the built-in Application_Key routing.
			// A miss is additive: the existing path below is unchanged.
			binding_handled := false
			if !context_menu_handled && !drag_cancelled && !menu_shortcut_handled &&
				!devtools_hotkey_handled && bindings != nil &&
				host_bindings.binding_service_active(bindings) {
				binding_text_focused := native_current_text_input_owner(rt, text_input_state) != 0
				binding_composition := false
				if node, ok := rt.nodes[rt.focused]; ok {
					binding_composition = node.composition.active
				}
				if text_input_state != nil && text_input_state.composition_owner == rt.focused {
					binding_composition = true
				}
				key_event := sdl_host.key_event_from_sdl(
					event.key, binding_text_focused, binding_composition,
				)
				binding_handled = host_bindings.binding_service_resolve(
					bindings, rt, key_event, u64(sdl3.GetTicksNS()),
				)
			}
			runtime_key_handled := context_menu_handled || drag_cancelled || menu_shortcut_handled ||
				devtools_hotkey_handled || binding_handled
			if !runtime_key_handled {
				runtime_key_handled = native_dispatch_application_tab_navigation(
					application,
					rt,
					event.key.key,
					event.key.mod,
				)
			}
			if !runtime_key_handled && !event.key.repeat && application != nil &&
				(event.key.key == sdl3.K_APPLICATION ||
				 (event.key.key == sdl3.K_F10 && native_text_modifier(event.key.mod, sdl3.KMOD_SHIFT))) {
				runtime_key_handled = alicorn.application_dispatch_key(
					rt, application.state, application.on_key, .Context_Menu,
					modifiers=pointer_modifiers_from_sdl(event.key.mod),
				)
			}
			// Let transient application UI intercept navigation and dismissal
			// while a text-input owner has focus. Returning false preserves the
			// normal caret/composition behavior below.
			if !runtime_key_handled && application != nil &&
				(application.on_key != nil || alicorn.interaction_scope_has_input(rt)) {
				text_input_focused := native_current_text_input_owner(rt, text_input_state) != 0
				composition_active := false
				if node, ok := rt.nodes[rt.focused]; ok {
					composition_active = node.composition.active
				}
				if text_input_state != nil && text_input_state.composition_owner == rt.focused {
					composition_active = true
				}
				if text_input_focused {
					application_key: Application_Key
					mapped := true
					switch event.key.key {
					case sdl3.K_LEFT: application_key = .Left
					case sdl3.K_RIGHT: application_key = .Right
					case sdl3.K_UP: application_key = .Up
					case sdl3.K_DOWN: application_key = .Down
					case sdl3.K_HOME: application_key = .Home
					case sdl3.K_END: application_key = .End
					case sdl3.K_PAGEUP: application_key = .Page_Up
					case sdl3.K_PAGEDOWN: application_key = .Page_Down
					case sdl3.K_SPACE: application_key = .Toggle
					case sdl3.K_ESCAPE: application_key = .Escape
					case sdl3.K_RETURN, sdl3.K_KP_ENTER:
						application_key = native_text_field_return_key(native_text_modifier(event.key.mod, sdl3.KMOD_SHIFT))
					case sdl3.K_O:
						if len(application.menus) == 0 && native_text_primary_modifier(event.key.mod) { application_key = .Open_Repository }
						else { mapped = false }
					case sdl3.K_P:
						if len(application.menus) == 0 && native_text_primary_modifier(event.key.mod) && native_text_modifier(event.key.mod, sdl3.KMOD_SHIFT) {
							application_key = .Open_Command_Palette
						} else { mapped = false }
					case sdl3.K_F:
						if native_text_primary_modifier(event.key.mod) {
							application_key = .Workspace_Search if native_text_modifier(event.key.mod, sdl3.KMOD_SHIFT) else .Find
						} else { mapped = false }
					case sdl3.K_F2: application_key = .Workspace_Rename
					case sdl3.K_F3:
						application_key = .Find_Previous if native_text_modifier(event.key.mod, sdl3.KMOD_SHIFT) else .Find_Next
					case sdl3.K_EQUALS, sdl3.K_PLUS, sdl3.K_KP_PLUS:
						if native_text_primary_modifier(event.key.mod) { application_key = .Zoom_In }
						else { mapped = false }
					case sdl3.K_MINUS, sdl3.K_KP_MINUS:
						if native_text_primary_modifier(event.key.mod) { application_key = .Zoom_Out }
						else { mapped = false }
					case sdl3.K_0, sdl3.K_KP_0:
						if native_text_primary_modifier(event.key.mod) { application_key = .Zoom_Reset }
						else { mapped = false }
					case: mapped = false
					}
					if mapped && alicorn.application_dispatch_key(
						rt, application.state, application.on_key, application_key,
						text_input_focused=true, composition_active=composition_active,
						modifiers=pointer_modifiers_from_sdl(event.key.mod), repeat=event.key.repeat,
					) {
						runtime_key_handled = true
					}
				}
			}
			if !runtime_key_handled {
				runtime_key_handled = native_dispatch_application_text_key_or_focus_traverse(
					application,
					rt,
					event.key.key,
					event.key.mod,
				)
			}
			composition_active := false
			if node, found := rt.nodes[rt.focused]; found { composition_active = node.composition.active }
			if text_input_state != nil && text_input_state.composition_owner == rt.focused { composition_active = true }
			if !runtime_key_handled && native_text_field_submit_on_key(
				rt,
				event.key.key,
				event.key.repeat,
				native_text_modifier(event.key.mod, sdl3.KMOD_SHIFT|sdl3.KMOD_CTRL|sdl3.KMOD_ALT|sdl3.KMOD_GUI),
				composition_active,
			) {
				runtime_key_handled = true
			}
			if event.key.key == sdl3.K_F12 && diagnostics_capture_requested != nil {
				diagnostics_capture_requested^ = true
				fmt.println("alicorn_diagnostics", "capture_requested", "F12")
			}
			if event.key.key == sdl3.K_F11 && debug_bounds != nil {
				debug_bounds^ = !debug_bounds^
				alicorn.request_presentation(rt)
				fmt.println("alicorn_diagnostics", "debug_bounds", debug_bounds^)
			}
			modifier_key := false
			switch event.key.key {
			case sdl3.K_LCTRL, sdl3.K_LSHIFT, sdl3.K_LALT, sdl3.K_LGUI,
				sdl3.K_RCTRL, sdl3.K_RSHIFT, sdl3.K_RALT, sdl3.K_RGUI:
				modifier_key = true
			}
			if manual_log && (!event.key.repeat || !modifier_key) {
				composition_active := false
				if node, ok := rt.nodes[rt.focused]; ok {
					composition_active = node.composition.active
				}
				fmt.println(
					"sdl_event", "KEY_DOWN", "key", event.key.key, "scancode", event.key.scancode,
					"mod", event.key.mod, "repeat", event.key.repeat, "window_id", event.key.windowID,
					"composition_active", composition_active,
				)
			}
			if !runtime_key_handled {
				runtime_key_handled = native_route_focused_control_key(rt, event.key.key, event.key.mod, event.key.repeat)
			}
			if !runtime_key_handled && event.key.key == sdl3.K_ESCAPE {
				if alicorn.cancel_text_composition(rt, rt.focused, "Escape canceled text composition") {
					if !sdl3.ClearComposition(window) { fail("SDL_ClearComposition failed for Escape") }
					runtime_key_handled = true
				} else if text_input_state != nil && text_input_state.composition_owner == rt.focused {
					native_cancel_application_text_composition(application, rt, text_input_state)
					if !sdl3.ClearComposition(window) { fail("SDL_ClearComposition failed for Escape") }
					runtime_key_handled = true
				}
			} else if !runtime_key_handled {
				if node, ok := rt.nodes[rt.focused]; ok && node.active && node.kind == .Text_Field && !node.composition.active {
					handled := native_text_apply_key(rt, rt.focused, event.key.key, event.key.mod, app_text, application, telemetry)
					if manual_log && handled {
						fmt.println("alicorn_key_handled", "key", event.key.key, "text", app_text^)
					}
				}
			}
			when ODIN_OS == .Darwin {
				if !runtime_key_handled && event.key.key == sdl3.K_ESCAPE && !event.key.repeat {
					runtime_key_handled = native_darwin_titlebar_exit_fullscreen(native_menu)
				}
			}
			if application != nil && !runtime_key_handled {
				text_input_focused := native_current_text_input_owner(rt, text_input_state) != 0
				if !text_input_focused {
					application_key: Application_Key
					handled := true
					switch event.key.key {
					case sdl3.K_LEFT: application_key = .Left
					case sdl3.K_RIGHT: application_key = .Right
					case sdl3.K_UP: application_key = .Up
					case sdl3.K_DOWN: application_key = .Down
					case sdl3.K_PAGEUP: application_key = .Page_Up
					case sdl3.K_PAGEDOWN: application_key = .Page_Down
					case sdl3.K_HOME: application_key = .Home
					case sdl3.K_END: application_key = .End
					case sdl3.K_1: application_key = .Command_1
					case sdl3.K_2: application_key = .Command_2
					case sdl3.K_3: application_key = .Command_3
					case sdl3.K_SPACE: application_key = .Toggle
					case sdl3.K_ESCAPE: application_key = .Escape
					case sdl3.K_RETURN, sdl3.K_KP_ENTER: application_key = .Return
					case sdl3.K_P:
						if len(application.menus) == 0 && native_text_primary_modifier(event.key.mod) && native_text_modifier(event.key.mod, sdl3.KMOD_SHIFT) {
							application_key = .Open_Command_Palette
						} else { handled = false }
					case sdl3.K_F:
						if native_text_primary_modifier(event.key.mod) {
							application_key = .Workspace_Search if native_text_modifier(event.key.mod, sdl3.KMOD_SHIFT) else .Find
						} else {
							application_key = .Fit_Selection
						}
					case sdl3.K_F3:
						application_key = .Find_Previous if native_text_modifier(event.key.mod, sdl3.KMOD_SHIFT) else .Find_Next
					case sdl3.K_EQUALS, sdl3.K_PLUS, sdl3.K_KP_PLUS:
						if native_text_primary_modifier(event.key.mod) { application_key = .Zoom_In }
						else { handled = false }
					case sdl3.K_MINUS, sdl3.K_KP_MINUS:
						if native_text_primary_modifier(event.key.mod) { application_key = .Zoom_Out }
						else { handled = false }
					case sdl3.K_0, sdl3.K_KP_0:
						if native_text_primary_modifier(event.key.mod) { application_key = .Zoom_Reset }
						else { handled = false }
					case sdl3.K_F2: application_key = .Workspace_Rename
					case sdl3.K_O:
						if len(application.menus) == 0 && native_text_primary_modifier(event.key.mod) {
							application_key = .Open_Repository
						} else {
							handled = false
						}
					case: handled = false
					}
					if handled {
						_ = alicorn.application_dispatch_key(
							rt, application.state, application.on_key, application_key,
							modifiers=pointer_modifiers_from_sdl(event.key.mod),
						)
					}
				}
			}
			alicorn.cause_end(rt, key_cause)
		}

		#partial switch event.type {
		case .WINDOW_HIDDEN, .WINDOW_MINIMIZED:
			if motion_scheduler_state != nil && event.window.windowID == sdl3.GetWindowID(window) {
				activity := alicorn.motion_activity(rt)
				now_ns := u64(sdl3.GetTicksNS())
				flags := sdl3.GetWindowFlags(window)
				native_minimized := native_motion_window_native_minimized(window)
				_ = native_motion_scheduler_prepare(motion_scheduler_state, activity.active_owners, false, now_ns)
				native_motion_scheduler_record_suspension(
					motion_scheduler_state, rt, activity, now_ns, flags, native_minimized, event.window.windowID,
					motion_host_gpu_submissions, false, motion_breadcrumbs,
				)
				if event.type == .WINDOW_MINIMIZED {
					native_breadcrumb_motion_window_state(
						motion_breadcrumbs, "motion.window.minimized", event.window.windowID,
						flags, false, native_minimized, motion_host_gpu_submissions,
						motion_scheduler_state, rt, activity,
					)
				}
			}
		case .DROP_FILE:
			if application != nil && application.on_file_drop != nil && event.drop.data != nil {
				drop_cause := alicorn.cause_begin(rt, .Host_Event, "SDL file drop")
				if devtools_last_cause != nil { devtools_last_cause^ = drop_cause.cause }
				application.on_file_drop(application.state, rt, string(event.drop.data))
				alicorn.invalidate_root(rt, "application file drop")
				alicorn.cause_end(rt, drop_cause)
			}
		case .WINDOW_HIT_TEST:
			when ODIN_OS == .Darwin {
				if native_menu != nil {
					native_darwin_titlebar_note_consumed_event(native_menu)
					if manual_log && native_menu.platform_data != nil {
						fixture := cast(^Darwin_Menu_State)native_menu.platform_data
						if fixture.titlebar.active {
							fmt.println("macos_titlebar_input_consumed", "SDL_EVENT_WINDOW_HIT_TEST", "Cocoa owned the current mouse transition")
						}
					}
				}
			}
		case .WINDOW_RESIZED:
			host_cause := alicorn.cause_begin(rt, .Host_Event, "window resized")
			if devtools_last_cause != nil { devtools_last_cause^ = host_cause.cause }
			logical_resize_events^ += 1
			alicorn.cause_end(rt, host_cause)
		case .WINDOW_PIXEL_SIZE_CHANGED, .WINDOW_METAL_VIEW_RESIZED:
			host_cause := alicorn.cause_begin(rt, .Host_Event, "drawable size changed")
			if devtools_last_cause != nil { devtools_last_cause^ = host_cause.cause }
			pixel_resize_events^ += 1
			alicorn.cause_end(rt, host_cause)
		case .WINDOW_DISPLAY_SCALE_CHANGED:
			host_cause := alicorn.cause_begin(rt, .Host_Event, "display scale changed")
			if devtools_last_cause != nil { devtools_last_cause^ = host_cause.cause }
			scale_events^ += 1
			alicorn.cause_end(rt, host_cause)
		case .TEXT_INPUT:
			text_cause := alicorn.cause_begin(rt, .Text_Input, "SDL text input")
			if bindings != nil { _ = host_bindings.binding_service_cancel(bindings) }
			if devtools_last_cause != nil { devtools_last_cause^ = text_cause.cause }
			text_input_events^ += 1
			if manual_log {
				raw_text := ""
				if event.text.text != nil { raw_text = string(event.text.text) }
				fmt.println("sdl_event", "TEXT_INPUT", "text", raw_text)
			}
			if event.text.text != nil {
				if !alicorn.select_typeahead(rt, string(event.text.text)) {
					owner := native_current_text_input_owner(rt, text_input_state)
					if node, ok := rt.nodes[owner]; ok && node.active && node.kind == .Text_Field {
						change := alicorn.process_text_input(rt, owner, string(event.text.text))
						native_dispatch_text_change(app_text, application, rt, change, telemetry)
						if manual_log && application == nil { fmt.println("alicorn_after_TEXT_INPUT", "text", app_text^) }
					} else if alicorn.text_input_target_is_active(rt, owner) {
						_ = native_dispatch_generic_text_input_event(application, rt, text_input_state,
							Application_Text_Input_Event{kind=.Commit, text=string(event.text.text)})
					}
				}
			}
			alicorn.cause_end(rt, text_cause)
		case .TEXT_EDITING:
			composition_cause := alicorn.cause_begin(rt, .Text_Composition, "SDL text composition")
			if bindings != nil { _ = host_bindings.binding_service_cancel(bindings) }
			if devtools_last_cause != nil { devtools_last_cause^ = composition_cause.cause }
			composition_events^ += 1
			if manual_log {
				raw_text := ""
				if event.edit.text != nil { raw_text = string(event.edit.text) }
				fmt.println("sdl_event", "TEXT_EDITING", "text", raw_text, "start_chars", event.edit.start, "length_chars", event.edit.length)
			}
			if event.edit.text != nil {
				owner := native_current_text_input_owner(rt, text_input_state)
				preedit := string(event.edit.text)
				if node, ok := rt.nodes[owner]; ok && node.active && node.kind == .Text_Field {
					alicorn.process_text_editing(rt, owner, preedit, int(event.edit.start), int(event.edit.length))
					if manual_log {
						if field, found := rt.nodes[owner]; found {
							fmt.println(
								"alicorn_after_TEXT_EDITING",
								"preedit", field.composition.text,
								"selection_bytes", field.composition.selection_start, field.composition.selection_end,
							)
						}
					}
				} else if alicorn.text_input_target_is_active(rt, owner) {
					if len(preedit) == 0 {
						_ = native_dispatch_generic_text_input_event(application, rt, text_input_state,
							Application_Text_Input_Event{kind=.Cancel})
					} else {
						start_byte := alicorn.utf8_character_index_to_byte_offset(preedit, int(event.edit.start))
						end_byte := start_byte
						if event.edit.start < 0 {
							start_byte, end_byte = len(preedit), len(preedit)
						} else if event.edit.length >= 0 {
							start_char, length_char := int(event.edit.start), int(event.edit.length)
							end_byte = alicorn.utf8_character_index_to_byte_offset(preedit, start_char+length_char)
						}
						_ = native_dispatch_generic_text_input_event(application, rt, text_input_state, Application_Text_Input_Event{
							kind=.Preedit, text=preedit,
							selection_start_byte=start_byte, selection_end_byte=end_byte,
						})
					}
				}
			}
			alicorn.cause_end(rt, composition_cause)
		}

		window_metrics_event := event.type == .WINDOW_RESIZED ||
			event.type == .WINDOW_PIXEL_SIZE_CHANGED ||
			event.type == .WINDOW_METAL_VIEW_RESIZED ||
			event.type == .WINDOW_DISPLAY_SCALE_CHANGED
		when ODIN_OS == .Darwin {
			window_metrics_event = window_metrics_event ||
				event.type == .WINDOW_DISPLAY_CHANGED ||
				event.type == .WINDOW_SAFE_AREA_CHANGED ||
				event.type == .WINDOW_ENTER_FULLSCREEN ||
				event.type == .WINDOW_LEAVE_FULLSCREEN
		}
		if window_metrics_event {
			inset_top := f32(0)
			if native_menu != nil { inset_top = native_menu.content_inset_top }
			when ODIN_OS == .Darwin {
				if native_menu != nil {
					fullscreen_transition := event.type == .WINDOW_ENTER_FULLSCREEN || event.type == .WINDOW_LEAVE_FULLSCREEN
					_ = native_darwin_titlebar_refresh(
						native_menu,
						allow_style_mask_change=!fullscreen_transition,
					)
				}
			}
			current_metrics: Window_Metrics
			if !read_window_metrics(window, &current_metrics, inset_top) {
				fail("window metrics became unavailable after a window event")
			}
			reason := "SDL host content viewport changed"
			if event.type == .WINDOW_DISPLAY_SCALE_CHANGED { reason = "SDL display scale changed" }
			_ = native_window_metrics_apply(rt, metrics, current_metrics, reason)
		}
		if text_input_state != nil {
			if native_menu != nil { text_input_state.content_inset_top = native_menu.content_inset_top }
			sync_text_input_focus(window, rt, text_input_state, application, text_input_coordinator)
		}
		has_event = native_event_next(&event, secondary_child, replay_secondary_events)
	}
	// A full/filtered SDL queue can reject the coalesced native wake. Any event
	// that did wake the loop still provides a safe point to consume that pending
	// preference snapshot before application work resumes.
	if native_appearance_monitor_pending(appearance_monitor) {
		_ = native_appearance_monitor_refresh(appearance_monitor, rt)
		if native_menu != nil {
			native_menu_accessibility_appearance_changed(
				native_menu,
				appearance_monitor.snapshot.preferences.increased_contrast,
			)
		}
	}
	_ = native_color_scheme_refresh(rt, sdl3.GetSystemTheme())
	native_inspector_finish_input_pump(inspector, text_input_state)
	if telemetry != nil { native_finish_input_pump(telemetry) }
}
