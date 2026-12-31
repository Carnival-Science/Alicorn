package alicorn

import "core:fmt"
import "core:sync"

// Retained motion binds analytic responses to a live retained identity. The
// runtime owns only targets and sampled presentation values; application
// state and geometry negotiation remain authoritative outside this sidecar.

// The first native scheduler prototype deliberately exercises the runtime at
// 1, 100, and 1,000 simultaneously active retained records. Keep that capacity
// bounded, but large enough to cover the 1,000-record acceptance workload.
MOTION_RETAINED_MAX_OWNERS :: 1024
MOTION_F32_MAX :: f64(3.4028234663852886e38)
MOTION_DIAGNOSTIC_EVENT_CAPACITY :: 128
// Divide the representable GPU translation range across the maximum retained
// owner count so a fully nested path remains finite in f32 composition.
MOTION_TRANSLATION_COMPONENT_MAX :: MOTION_F32_MAX / f64(MOTION_RETAINED_MAX_OWNERS*2)

@(private)
motion_runtime_identity_sequence: u64

Motion_Owner_Handle :: struct {
	runtime_identity: u64,
	node: Node_ID,
	generation: u64,
}

Motion_Runtime_Status :: enum {
	Ok,
	Invalid_Runtime,
	Invalid_Owner,
	Owner_Not_Retained,
	Stale_Owner,
	Owner_Limit,
	Runtime_Identity_Limit,
	Invalid_Value,
	Invalid_Configuration,
	Unsupported_Property,
	Time_Rewound,
	Clock_Unavailable,
	Interactive_Reveal_Unsupported,
	Description_Required,
	Owner_Not_Described,
	Numeric_Overflow,
}

// The host tags timestamps explicitly so diagnostics can distinguish injected
// replay time from the native monotonic clock. No predicted-frame clock exists
// in this scheduler yet; native samples are actual host timestamps.
Motion_Clock_Source :: enum { Unknown, Injected, Native_Monotonic }

Motion_Diagnostic_Kind :: enum {
	Target_Declared,
	Retarget,
	Mode_Change,
	Unchanged_Target,
	Reveal,
	Reduced_Motion_Rewrite,
	Release,
	Owner_Retired,
	Settled,
	Host_Suspended,
	Hidden_Gap_Fast_Forward,
	Opacity_Clamp,
	Bounded_Snap,
	Style_Transition_Retarget,
	Style_Transition_Settled,
	Style_Transition_Snap,
	Failure,
	Continuity_Shift,
	Continuity_Snap,
	Presence_Entered,
	Exit_Started,
}

Motion_Diagnostic_Reason :: enum {
	None,
	Reduced_Opacity_Fade_Exceeded_Bound,
	Style_Transition_Interaction_State,
	Style_Transition_Style_Changed,
	Style_Transition_Accessibility_Preference,
	Style_Transition_No_Clock,
	Style_Transition_Invalid_Policy,
	Continuity_Size_Changed,
	Continuity_Retained_Layout,
	Continuity_Viewport_Changed,
	Continuity_Direct_Manipulation,
	Continuity_Reduced_Motion,
	Continuity_Disabled,
	Continuity_Reidentified,
	Continuity_Scope_Ended,
	Continuity_Cut,
}

Motion_Property_Snapshot :: struct {
	has_value: bool,
	active: bool,
	deadline_established: bool,
	mode: Motion_Mode,
	config: Motion_Config,
	target: Motion_Vector2,
	presented: Motion_Vector2,
	residual: Motion_Vector2,
	velocity: Motion_Vector2,
	// sampled_at identifies the retained position sample shown above. Velocity
	// in the same snapshot is evaluated at this timestamp, not the runtime's
	// possibly newer clock-only value.
	sampled_at: Motion_Time,
	start_time: Motion_Time,
	settle_after_ns: u64,
}

// Motion_Diagnostic_Owner_Snapshot is a passive value copy. The inspector may
// format it without sampling the runtime, allocating retained records, or
// requesting a presentation frame.
Motion_Diagnostic_Owner_Snapshot :: struct {
	valid: bool,
	owner: Node_ID,
	generation: u64,
	intent: Motion_Intent,
	source: Source_Site,
	cause: Cause_Context,
	clock_source: Motion_Clock_Source,
	clock_time: Motion_Time,
	translation: Motion_Property_Snapshot,
	opacity: Motion_Property_Snapshot,
	surface_color: Motion_Color_Property_Snapshot,
}

Motion_Color_Property_Snapshot :: struct {
	has_value: bool,
	active: bool,
	deadline_established: bool,
	mode: Motion_Mode,
	config: Motion_Config,
	target: Color,
	presented: Color,
	velocity: [3]f64,
	raw_presented: [3]f64,
	sampled_at: Motion_Time,
	start_time: Motion_Time,
	settle_after_ns: u64,
}

Motion_Diagnostic_Event :: struct {
	sequence: u64,
	time: Motion_Time,
	clock_source: Motion_Clock_Source,
	kind: Motion_Diagnostic_Kind,
	reason: Motion_Diagnostic_Reason,
	owner: Motion_Diagnostic_Owner_Snapshot,
	status: Motion_Runtime_Status,
	elapsed_ns: u64,
	detail_value: Motion_Vector2,
	style_transition_sample: bool,
	style_transition_mix: f64,
	style_transition_target_hovered: bool,
	style_transition_duration_ns: u64,
	repeat_count: u64,
	style_transition_property: Style_Transition_Property,
	style_transition_response: Style_Transition_Response,
	style_transition_visual_state: Button_Visual_State,
}

Motion_Diagnostic_Stats :: struct {
	intent_declarations: u64,
	declarations_coalesced: u64,
	unchanged_target_noops: u64,
	retargets: u64,
	mode_changes: u64,
	reveals: u64,
	reduced_motion_rewrites: u64,
	releases: u64,
	owners_retired: u64,
	settlements: u64,
	host_suspends: u64,
	hidden_gap_fast_forwards: u64,
	opacity_clamps: u64,
	bounded_snaps: u64,
	failures: u64,
	style_transition_retargets: u64,
	style_transition_settlements: u64,
	style_transition_snaps: u64,
	continuity_shifts: u64,
	continuity_snaps: u64,
	sample_ticks: u64,
	owner_visits: u64,
	property_samples: u64,
	presentation_requests: u64,
	presentation_requests_coalesced: u64,
	presentation_submissions: u64,
	trace_evictions: u64,
}

Motion_Diagnostics :: struct {
	events: [MOTION_DIAGNOSTIC_EVENT_CAPACITY]Motion_Diagnostic_Event,
	next: int,
	count: int,
	sequence: u64,
	revision: u64,
	stats: Motion_Diagnostic_Stats,
}

// Motion_Presentation is the compositor-facing snapshot for a retained
// owner. Translation is in parent-local logical units. Hit testing,
// accessibility bounds and target layout continue to use target geometry.
Motion_Presentation :: struct {
	target_translation: Motion_Vector2,
	presented_translation: [2]f32,
	target_opacity: f64,
	presented_opacity: f32,
	target_surface_color: Color,
	presented_surface_color: Color,
	has_translation: bool,
	has_opacity: bool,
	has_surface_color: bool,
	active: bool,
	deadline_established: bool,
	status: Motion_Runtime_Status,
}

Motion_Tick_Result :: struct {
	active_properties: int,
	active_owners: int,
	unestablished_deadlines: int,
	changed_owners: int,
	status: Motion_Runtime_Status,
}

// Motion_Activity is a read-only view used by the native host to decide
// whether a window needs another presentation opportunity. It does not sample
// responses or request work.
Motion_Activity :: struct {
	active_properties: int,
	active_owners: int,
	unestablished_deadlines: int,
}

Motion_Retained_Owner :: struct {
	generation: u64,
	intent: Motion_Intent,
	clip_policy: Motion_Clip_Policy,
	source: Source_Site,
	cause: Cause_Context,
	has_translation: bool,
	translation: Motion_Translation_Response,
	presented_translation: [2]f32,
	translation_sampled_at: Motion_Time,
	translation_active: bool,
	translation_deadline_established: bool,
	has_opacity: bool,
	opacity: Motion_Scalar_Response,
	presented_opacity: f32,
	opacity_sampled_at: Motion_Time,
	opacity_active: bool,
	opacity_deadline_established: bool,
	opacity_clamped: bool,
	has_surface_color: bool,
	surface_color: Motion_Color_Response,
	presented_surface_color: Color,
	surface_color_sampled_at: Motion_Time,
	surface_color_active: bool,
	surface_color_deadline_established: bool,
	// Optional Button styling state is allocated only for owners whose recipes
	// opt into state transitions. It shares this owner's retirement, activity
	// accounting, scheduler, and paint invalidation without charging every
	// explicit-motion owner for the full transition payload.
	style_transition: ^Style_Transition_Owner,
	// Layout continuity (motion_continuity.odin) borrows the translation
	// property. These remember what to restore when its movement ends.
	continuity: bool,
	continuity_owned: bool,
	continuity_clip_policy: Motion_Clip_Policy,
	// An entrance (motion_presence.odin) that has not come to rest yet.
	presence, presence_owned: bool,
}

// Motion_Intent_Request keeps the ordinary UI wrapper declarative: a request
// made during description is applied after reconciliation, when the retained
// owner and its complete subtree have their current interaction/style state.
Motion_Intent_Request :: struct {
	owner: Node_ID,
	target: Motion_Target,
	intent: Motion_Intent,
	reveal_offset: Motion_Vector2,
	source: Source_Site,
	cause: Cause_Context,
}

Motion_Composition_Values :: struct {
	translation: [2]f32,
	// The translation is still changing, here or in an ancestor.
	translating: bool,
	opacity: f32,
	surface_color: Color,
	has_surface_color: bool,
	clip_policy: Motion_Clip_Policy,
}

motion_runtime_status :: proc(status: Motion_Status) -> Motion_Runtime_Status {
	switch status {
	case .Ok: return .Ok
	case .Invalid_Response: return .Invalid_Owner
	case .Invalid_Configuration: return .Invalid_Configuration
	case .Invalid_Value: return .Invalid_Value
	case .Time_Rewound: return .Time_Rewound
	case .Numeric_Overflow: return .Numeric_Overflow
	}
	return .Invalid_Value
}

motion_surface_color_is_valid :: proc(color: Color) -> bool {
	return semantic_surface_color_is_valid(color)
}

motion_color_response_share_deadline :: proc(response: ^Motion_Color_Response) {
	if response == nil { return }
	established := response.r.deadline_established && response.g.deadline_established && response.b.deadline_established
	if !established {
		response.r.deadline_established = false
		response.g.deadline_established = false
		response.b.deadline_established = false
		response.r.settle_after_ns, response.g.settle_after_ns, response.b.settle_after_ns = 0, 0, 0
		return
	}
	deadline := max(response.r.settle_after_ns, max(response.g.settle_after_ns, response.b.settle_after_ns))
	response.r.settle_after_ns, response.g.settle_after_ns, response.b.settle_after_ns = deadline, deadline, deadline
}

motion_color_response_set_target :: proc(
	response: Motion_Color_Response,
	initialized: bool,
	base, target: Color,
	config: Motion_Config,
	mode: Motion_Mode,
	at: Motion_Time,
) -> (next: Motion_Color_Response, status: Motion_Status) {
	if !motion_surface_color_is_valid(base) || !motion_surface_color_is_valid(target) || base.a != target.a {
		return response, .Invalid_Value
	}
	var_status := Motion_Status.Ok
	next.r, var_status = motion_scalar_set_target(response.r, initialized, f64(base.r), f64(target.r), config, mode, at)
	if var_status != .Ok { return response, var_status }
	next.g, var_status = motion_scalar_set_target(response.g, initialized, f64(base.g), f64(target.g), config, mode, at)
	if var_status != .Ok { return response, var_status }
	next.b, var_status = motion_scalar_set_target(response.b, initialized, f64(base.b), f64(target.b), config, mode, at)
	if var_status != .Ok { return response, var_status }
	motion_color_response_share_deadline(&next)
	return next, .Ok
}

motion_color_response_sample :: proc(response: Motion_Color_Response, alpha: f32, at: Motion_Time) -> Motion_Color_Sample {
	r := motion_scalar_sample(response.r, at)
	if r.status != .Ok { return Motion_Color_Sample{status=r.status} }
	g := motion_scalar_sample(response.g, at)
	if g.status != .Ok { return Motion_Color_Sample{status=g.status} }
	b := motion_scalar_sample(response.b, at)
	if b.status != .Ok { return Motion_Color_Sample{status=b.status} }
	active := r.active || g.active || b.active
	return Motion_Color_Sample{
		value=Color{f32(clamp(r.value, f64(0), f64(1))), f32(clamp(g.value, f64(0), f64(1))), f32(clamp(b.value, f64(0), f64(1))), alpha},
		raw=[3]f64{r.value, g.value, b.value},
		velocity=[3]f64{r.velocity, g.velocity, b.velocity},
		active=active,
		settled=!active,
		deadline_established=r.deadline_established && g.deadline_established && b.deadline_established,
		status=.Ok,
	}
}

motion_surface_color_base :: proc(rt: ^Runtime, owner: Node_ID) -> (base: Color, supported: bool) {
	if rt == nil { return {}, false }
	node, node_found := rt.nodes[owner]
	style, style_found := rt.semantic_surfaces[owner]
	if !node_found || node == nil || !node.active || !style_found || !style.defined || style.gradient.axis != .None {
		return {}, false
	}
	resolved := style_semantic_surface_resolve_retained(rt, node, style)
	if !motion_surface_color_is_valid(resolved.fill) { return {}, false }
	return resolved.fill, true
}

motion_surface_color_cancel :: proc(rt: ^Runtime, owner: Node_ID, reason: string) {
	if rt == nil || rt.motion_owners == nil { return }
	state, found := rt.motion_owners[owner]
	if !found || !state.has_surface_color { return }
	state.has_surface_color = false
	state.surface_color_active = false
	state.surface_color_deadline_established = true
	state.surface_color = Motion_Color_Response{}
	state.presented_surface_color = Color{}
	rt.motion_owners[owner] = state
	motion_request_presentation(rt, reason, owner)
}

// A semantic fill can be removed or replaced by a gradient while a color
// response is retained. Cancel only that property so translation/opacity on
// the same owner remain independent.
motion_surface_color_reconcile :: proc(rt: ^Runtime, owner: Node_ID) {
	if rt == nil || rt.motion_owners == nil { return }
	state, found := rt.motion_owners[owner]
	if !found || !state.has_surface_color { return }
	base, supported := motion_surface_color_base(rt, owner)
	if !supported || base.a != state.presented_surface_color.a {
		motion_surface_color_cancel(rt, owner, "semantic surface color binding changed")
	}
}

// A parent-local presentation has no well-defined value after reparenting.
// Drop the owner's complete sidecar; a same-frame declarative intent may
// acquire a fresh generation after reconciliation and establish new targets.
motion_owner_snap_reparented :: proc(rt: ^Runtime, owner: Node_ID) {
	if rt == nil || rt.motion_owners == nil { return }
	state, found := rt.motion_owners[owner]
	if !found { return }
	visible_change := state.presented_translation != [2]f32{} ||
		(state.has_opacity && state.presented_opacity != 1) || state.has_surface_color ||
		style_transition_visible_change(style_transition_owner_value(state))
	style_transition_owner_storage_release(rt, owner)
	delete_key(&rt.motion_owners, owner)
	if visible_change { motion_request_presentation(rt, "retained motion owner reparented", owner) }
}

motion_diagnostics_ensure :: proc(rt: ^Runtime) -> ^Motion_Diagnostics {
	if rt == nil { return nil }
	if rt.motion_diagnostics == nil {
		rt.motion_diagnostics = new(Motion_Diagnostics, allocator=rt.persistent_allocator)
	}
	return rt.motion_diagnostics
}

motion_diagnostics_owner_snapshot :: proc(rt: ^Runtime, owner: Node_ID) -> Motion_Diagnostic_Owner_Snapshot {
	if rt == nil { return {} }
	if rt.motion_owners == nil { return {} }
	state, found := rt.motion_owners[owner]
	if !found { return Motion_Diagnostic_Owner_Snapshot{owner=owner} }
	snapshot := Motion_Diagnostic_Owner_Snapshot{
		valid=true,
		owner=owner,
		generation=state.generation,
		intent=state.intent,
		source=state.source,
		cause=state.cause,
		clock_source=rt.motion_clock_source,
		clock_time=rt.motion_time,
	}
	if state.has_translation {
		sample := motion_translation_sample(state.translation, state.translation_sampled_at)
		target := Motion_Vector2{state.translation.x.target, state.translation.y.target}
		presented := Motion_Vector2{f64(state.presented_translation[0]), f64(state.presented_translation[1])}
		snapshot.translation = Motion_Property_Snapshot{
			has_value=true,
			active=state.translation_active,
			deadline_established=state.translation_deadline_established,
			mode=state.translation.x.mode,
			config=state.translation.x.config,
			target=target,
			presented=presented,
			residual=Motion_Vector2{presented.x-target.x, presented.y-target.y},
			velocity=sample.velocity,
			sampled_at=state.translation_sampled_at,
			start_time=state.translation.x.start_time,
			settle_after_ns=state.translation.x.settle_after_ns,
		}
	}
	if state.has_opacity {
		sample := motion_scalar_sample(state.opacity, state.opacity_sampled_at)
		target := Motion_Vector2{state.opacity.target, 0}
		presented := Motion_Vector2{f64(state.presented_opacity), 0}
		snapshot.opacity = Motion_Property_Snapshot{
			has_value=true,
			active=state.opacity_active,
			deadline_established=state.opacity_deadline_established,
			mode=state.opacity.mode,
			config=state.opacity.config,
			target=target,
			presented=presented,
			residual=Motion_Vector2{presented.x-target.x, 0},
			velocity=Motion_Vector2{sample.velocity, 0},
			sampled_at=state.opacity_sampled_at,
			start_time=state.opacity.start_time,
			settle_after_ns=state.opacity.settle_after_ns,
		}
	}
	if state.has_surface_color {
		sample := motion_color_response_sample(state.surface_color, state.presented_surface_color.a, state.surface_color_sampled_at)
		snapshot.surface_color = Motion_Color_Property_Snapshot{
			has_value=true,
			active=state.surface_color_active,
			deadline_established=state.surface_color_deadline_established,
			mode=state.surface_color.r.mode,
			config=state.surface_color.r.config,
			target=Color{
				f32(state.surface_color.r.target), f32(state.surface_color.g.target),
				f32(state.surface_color.b.target), state.presented_surface_color.a,
			},
			presented=state.presented_surface_color,
			velocity=sample.velocity,
			raw_presented=sample.raw,
			sampled_at=state.surface_color_sampled_at,
			start_time=state.surface_color.r.start_time,
			settle_after_ns=state.surface_color.r.settle_after_ns,
		}
	}
	return snapshot
}

motion_diagnostics_event_count :: proc(rt: ^Runtime) -> int {
	if rt == nil || rt.motion_diagnostics == nil { return 0 }
	return rt.motion_diagnostics.count
}

// newest_index is zero for the newest record. Returned values contain only
// stable scalar data and borrowed call-site strings; reading them is passive.
motion_diagnostics_event_recent :: proc(rt: ^Runtime, newest_index: int) -> (event: Motion_Diagnostic_Event, found: bool) {
	if rt == nil || rt.motion_diagnostics == nil || newest_index < 0 || newest_index >= rt.motion_diagnostics.count {
		return {}, false
	}
	diagnostics := rt.motion_diagnostics
	index := (diagnostics.next-1-newest_index+MOTION_DIAGNOSTIC_EVENT_CAPACITY) % MOTION_DIAGNOSTIC_EVENT_CAPACITY
	return diagnostics.events[index], true
}

motion_diagnostics_stats :: proc(rt: ^Runtime) -> Motion_Diagnostic_Stats {
	if rt == nil || rt.motion_diagnostics == nil { return {} }
	return rt.motion_diagnostics.stats
}

motion_diagnostic_failure :: proc(
	rt: ^Runtime,
	owner: Node_ID,
	status: Motion_Runtime_Status,
	source: Source_Site = {},
	cause: Cause_Context = {},
	component: string = "motion",
	loc := #caller_location,
) -> Motion_Runtime_Status {
	if rt != nil {
		resolved_source := source
		if resolved_source.file == "" && resolved_source.line == 0 {
			resolved_source = Source_Site{loc.file_path, int(loc.line), int(loc.column), component}
		}
		motion_diagnostic_record(rt, .Failure, owner, status, resolved_source, cause, coalesce=true)
	}
	return status
}

motion_diagnostic_record :: proc(
	rt: ^Runtime,
	kind: Motion_Diagnostic_Kind,
	owner: Node_ID = 0,
	status: Motion_Runtime_Status = .Ok,
	source: Source_Site = {},
	cause: Cause_Context = {},
	elapsed_ns: u64 = 0,
	detail_value: Motion_Vector2 = {},
	reason: Motion_Diagnostic_Reason = .None,
	coalesce: bool = false,
	time_override: Motion_Time = Motion_Time(0),
	override_time := false,
) {
	diagnostics := motion_diagnostics_ensure(rt)
	if diagnostics == nil { return }
	diagnostics.revision += 1
	event := Motion_Diagnostic_Event{
		time=time_override if override_time else rt.motion_time,
		clock_source=rt.motion_clock_source,
		kind=kind,
		reason=reason,
		owner=motion_diagnostics_owner_snapshot(rt, owner),
		status=status,
		elapsed_ns=elapsed_ns,
		detail_value=detail_value,
		repeat_count=1,
	}
	if source.file != "" || source.line != 0 { event.owner.source = source }
	if source.file != "" || source.line != 0 || cause.id != 0 || cause.action_id != Action_ID(0) {
		event.owner.cause = cause
	}
	if coalesce && diagnostics.count > 0 {
		last_index := (diagnostics.next-1+MOTION_DIAGNOSTIC_EVENT_CAPACITY) % MOTION_DIAGNOSTIC_EVENT_CAPACITY
		last := &diagnostics.events[last_index]
		same_targets := last.owner.translation.has_value == event.owner.translation.has_value &&
			last.owner.translation.target == event.owner.translation.target &&
			last.owner.translation.mode == event.owner.translation.mode &&
			last.owner.translation.config == event.owner.translation.config &&
			last.owner.opacity.has_value == event.owner.opacity.has_value &&
			last.owner.opacity.target == event.owner.opacity.target &&
			last.owner.opacity.mode == event.owner.opacity.mode &&
			last.owner.opacity.config == event.owner.opacity.config &&
			last.owner.surface_color.has_value == event.owner.surface_color.has_value &&
			last.owner.surface_color.target == event.owner.surface_color.target &&
			last.owner.surface_color.mode == event.owner.surface_color.mode &&
			last.owner.surface_color.config == event.owner.surface_color.config
		if last.kind == event.kind && last.reason == event.reason && last.clock_source == event.clock_source &&
			last.owner.owner == event.owner.owner &&
			last.status == event.status && last.owner.cause == event.owner.cause &&
			last.owner.source.file == event.owner.source.file && last.owner.source.line == event.owner.source.line &&
			last.owner.source.column == event.owner.source.column && last.owner.intent == event.owner.intent &&
			same_targets {
			last.repeat_count += 1
			if kind == .Unchanged_Target { diagnostics.stats.unchanged_target_noops += 1 }
			if kind == .Failure { diagnostics.stats.failures += 1 }
			if kind == .Continuity_Snap { diagnostics.stats.continuity_snaps += 1 }
			return
		}
	}
	diagnostics.sequence += 1
	event.sequence = diagnostics.sequence
	diagnostics.events[diagnostics.next] = event
	diagnostics.next = (diagnostics.next+1) % MOTION_DIAGNOSTIC_EVENT_CAPACITY
	if diagnostics.count < MOTION_DIAGNOSTIC_EVENT_CAPACITY { diagnostics.count += 1 }
	else { diagnostics.stats.trace_evictions += 1 }
	switch kind {
	case .Target_Declared: diagnostics.stats.intent_declarations += 1
	case .Retarget: diagnostics.stats.retargets += 1
	case .Mode_Change: diagnostics.stats.mode_changes += 1
	case .Unchanged_Target: diagnostics.stats.unchanged_target_noops += 1
	case .Reveal: diagnostics.stats.reveals += 1
	case .Reduced_Motion_Rewrite: diagnostics.stats.reduced_motion_rewrites += 1
	case .Release: diagnostics.stats.releases += 1
	case .Owner_Retired: diagnostics.stats.owners_retired += 1
	case .Settled: diagnostics.stats.settlements += 1
	case .Host_Suspended: diagnostics.stats.host_suspends += 1
	case .Hidden_Gap_Fast_Forward: diagnostics.stats.hidden_gap_fast_forwards += 1
	case .Opacity_Clamp: diagnostics.stats.opacity_clamps += 1
	case .Bounded_Snap: diagnostics.stats.bounded_snaps += 1
	case .Style_Transition_Retarget: diagnostics.stats.style_transition_retargets += 1
	case .Style_Transition_Settled: diagnostics.stats.style_transition_settlements += 1
	case .Style_Transition_Snap: diagnostics.stats.style_transition_snaps += 1
	case .Failure: diagnostics.stats.failures += 1
	case .Continuity_Shift: diagnostics.stats.continuity_shifts += 1
	case .Continuity_Snap: diagnostics.stats.continuity_snaps += 1
	case .Presence_Entered, .Exit_Started: // counted by motion_exit_stats
	}
}

motion_diagnostic_host_event :: proc(
	rt: ^Runtime,
	kind: Motion_Diagnostic_Kind,
	at: Motion_Time,
	elapsed_ns: u64 = 0,
	source: Motion_Clock_Source = .Native_Monotonic,
) {
	if rt == nil { return }
	rt.motion_clock_source = source
	motion_diagnostic_record(rt, kind, elapsed_ns=elapsed_ns, time_override=at, override_time=true)
}

// Each runtime lifetime receives one process-unique identity, assigned lazily
// when it first creates a motion owner. Relaxed atomic ordering is sufficient:
// the counter only allocates distinct scalar IDs and publishes no other state.
motion_runtime_identity_next :: proc() -> (identity: u64, valid: bool) {
	current := sync.atomic_load_explicit(&motion_runtime_identity_sequence, .Relaxed)
	for {
		if current == u64(0xffffffffffffffff) { return 0, false }
		previous, exchanged := sync.atomic_compare_exchange_strong_explicit(
			&motion_runtime_identity_sequence,
			current,
			current+1,
			.Relaxed,
			.Relaxed,
		)
		if exchanged { return current+1, true }
		current = previous
	}
}

// motion_clock_set_time is the host bridge for intent-based authoring. It
// records a monotonic timestamp without sampling or requesting presentation;
// native hosts call it immediately before an application description, while
// deterministic tests may inject their own value.
motion_clock_set_time :: proc(
	rt: ^Runtime,
	at: Motion_Time,
	source: Motion_Clock_Source = .Injected,
) -> Motion_Runtime_Status {
	if rt == nil { return .Invalid_Runtime }
	if rt.motion_clock_initialized && i64(at) < i64(rt.motion_time) { return .Time_Rewound }
	rt.motion_time = at
	rt.motion_clock_initialized = true
	rt.motion_clock_source = source
	rt.monotonic_now_ns = u64(max(i64(at), 0))
	return .Ok
}

// motion_intent_queue accepts one declarative motion request for a node emitted
// in the current description. A repeated request for the same node replaces
// the earlier request; intent application is deferred until end_frame has
// reconciled the current subtree.
motion_intent_queue :: proc(
	rt: ^Runtime,
	owner: Node_ID,
	target: Motion_Target,
	intent: Motion_Intent = .Settle,
	reveal_offset: Motion_Vector2 = {},
	loc := #caller_location,
) -> Motion_Runtime_Status {
	if rt == nil { return .Invalid_Runtime }
	source := Source_Site{loc.file_path, int(loc.line), int(loc.column), "ui.motion"}
	cause := trace_current_cause(rt)
	if !rt.frame_open {
		motion_diagnostic_record(rt, .Failure, owner, .Description_Required, source, cause, coalesce=true)
		return .Description_Required
	}
	if owner == 0 {
		motion_diagnostic_record(rt, .Failure, owner, .Invalid_Owner, source, cause, coalesce=true)
		return .Invalid_Owner
	}
	if intent != .Settle && intent != .Direct && intent != .Snap && intent != .Reveal {
		motion_diagnostic_record(rt, .Failure, owner, .Invalid_Value, source, cause, coalesce=true)
		return .Invalid_Value
	}
	if !number_is_finite(reveal_offset.x) || !number_is_finite(reveal_offset.y) ||
		abs(reveal_offset.x) > MOTION_TRANSLATION_COMPONENT_MAX ||
		abs(reveal_offset.y) > MOTION_TRANSLATION_COMPONENT_MAX {
		motion_diagnostic_record(rt, .Failure, owner, .Invalid_Value, source, cause, coalesce=true)
		return .Invalid_Value
	}
	if target.has_opacity && (!number_is_finite(target.opacity) || target.opacity < 0 || target.opacity > 1) {
		motion_diagnostic_record(rt, .Failure, owner, .Invalid_Value, source, cause, coalesce=true)
		return .Invalid_Value
	}
	if target.has_translation && (!number_is_finite(target.translation.x) || !number_is_finite(target.translation.y) ||
		abs(target.translation.x) > MOTION_TRANSLATION_COMPONENT_MAX ||
		abs(target.translation.y) > MOTION_TRANSLATION_COMPONENT_MAX) {
		motion_diagnostic_record(rt, .Failure, owner, .Invalid_Value, source, cause, coalesce=true)
		return .Invalid_Value
	}
	if target.has_surface_color && !motion_surface_color_is_valid(target.surface_color) {
		motion_diagnostic_record(rt, .Failure, owner, .Invalid_Value, source, cause, coalesce=true)
		return .Invalid_Value
	}
	if target.interaction_policy != .Target_Static {
		motion_diagnostic_record(rt, .Failure, owner, .Unsupported_Property, source, cause, coalesce=true)
		return .Unsupported_Property
	}
	if target.clip_policy != .Static && target.clip_policy != .Follow_Visual {
		motion_diagnostic_record(rt, .Failure, owner, .Invalid_Value, source, cause, coalesce=true)
		return .Invalid_Value
	}
	if !target.has_translation && !target.has_opacity && !target.has_surface_color && target.clip_policy == .Static { return .Ok }
	if _, described := rt.seen[owner]; !described {
		motion_diagnostic_record(rt, .Failure, owner, .Owner_Not_Described, source, cause, coalesce=true)
		return .Owner_Not_Described
	}
	if rt.motion_intent_request_indices == nil {
		rt.motion_intent_request_indices = make(map[Node_ID]int, allocator=rt.persistent_allocator)
	}
	request := Motion_Intent_Request{
		owner=owner,
		target=target,
		intent=intent,
		reveal_offset=reveal_offset,
		source=source,
		cause=cause,
	}
	if index, exists := rt.motion_intent_request_indices[owner]; exists {
		rt.motion_intent_requests[index] = request
		motion_diagnostics_ensure(rt).stats.declarations_coalesced += 1
	} else {
		append(&rt.motion_intent_requests, request)
		rt.motion_intent_request_indices[owner] = len(rt.motion_intent_requests)-1
	}
	return .Ok
}

motion_intent_requests_apply :: proc(rt: ^Runtime) {
	if rt == nil || len(rt.motion_intent_requests) == 0 { return }
	for request, index in rt.motion_intent_requests {
		// The description this came from was discarded, and its owner did not
		// survive the input.
		if index < rt.description_turn.carried_motion { if _, described := rt.seen[request.owner]; !described { continue } }
		status := motion_apply_intent(
			rt, request.owner, request.target, request.intent, request.reveal_offset,
			source=request.source, cause=request.cause,
		)
		if status != .Ok {
			file, line, column := request.source.file, request.source.line, request.source.column
			motion_diagnostic_record(rt, .Failure, request.owner, status, request.source, request.cause, coalesce=true)
			append_diagnostic(rt, trace_format(rt,
				"motion intent for node %d declared at %s:%d:%d was not applied: %v",
				request.owner, file, line, column, status,
			))
		}
	}
	clear(&rt.motion_intent_requests)
	clear(&rt.motion_intent_request_indices)
	rt.description_turn.carried_motion = 0
}

motion_owner_begin :: proc(rt: ^Runtime, owner: Node_ID, loc := #caller_location) -> (handle: Motion_Owner_Handle, status: Motion_Runtime_Status) {
	if rt == nil { return {}, .Invalid_Runtime }
	source := Source_Site{loc.file_path, int(loc.line), int(loc.column), "motion owner"}
	if owner == 0 {
		motion_diagnostic_record(rt, .Failure, owner, .Invalid_Owner, source, trace_current_cause(rt), coalesce=true)
		return {}, .Invalid_Owner
	}
	if node, found := rt.nodes[owner]; !found || node == nil || !node.active {
		motion_diagnostic_record(rt, .Failure, owner, .Owner_Not_Retained, source, trace_current_cause(rt), coalesce=true)
		return {}, .Owner_Not_Retained
	}
	if rt.motion_runtime_identity == 0 {
		identity, valid := motion_runtime_identity_next()
		if !valid {
			motion_diagnostic_record(rt, .Failure, owner, .Runtime_Identity_Limit, source, trace_current_cause(rt), coalesce=true)
			return {}, .Runtime_Identity_Limit
		}
		rt.motion_runtime_identity = identity
	}
	if rt.motion_owners == nil {
		rt.motion_owners = make(map[Node_ID]Motion_Retained_Owner, allocator=rt.persistent_allocator)
	}
	if current, found := rt.motion_owners[owner]; found {
		// Another caller now holds this record, so continuity must not release it.
		if current.continuity_owned || current.presence_owned {
			current.continuity_owned, current.presence_owned = false, false
			rt.motion_owners[owner] = current
		}
		return Motion_Owner_Handle{rt.motion_runtime_identity, owner, current.generation}, .Ok
	}
	if len(rt.motion_owners) >= MOTION_RETAINED_MAX_OWNERS || rt.motion_generation_sequence == u64(0xffffffffffffffff) {
		motion_diagnostic_record(rt, .Failure, owner, .Owner_Limit, source, trace_current_cause(rt), coalesce=true)
		return {}, .Owner_Limit
	}
	rt.motion_generation_sequence += 1
	if rt.motion_generation_sequence == 0 {
		motion_diagnostic_record(rt, .Failure, owner, .Owner_Limit, source, trace_current_cause(rt), coalesce=true)
		return {}, .Owner_Limit
	}
	state := Motion_Retained_Owner{
		generation=rt.motion_generation_sequence,
		presented_opacity=1,
		opacity_deadline_established=true,
		translation_deadline_established=true,
	}
	rt.motion_owners[owner] = state
	return Motion_Owner_Handle{rt.motion_runtime_identity, owner, state.generation}, .Ok
}

@(private)
motion_reveal_subtree_is_noninteractive :: proc(rt: ^Runtime, owner: Node_ID) -> bool {
	if rt == nil { return false }
	MOTION_REVEAL_SUBTREE_SCAN_LIMIT :: 4096
	stack: [MOTION_REVEAL_SUBTREE_SCAN_LIMIT]Node_ID
	stack[0] = owner
	count := 1
	for count > 0 {
		count -= 1
		id := stack[count]
		node, found := rt.nodes[id]
		if !found || node == nil || !node.active { return false }
		if node.focusable || node.text_input_target || node.surface_interaction != .Inert ||
			node.drag_source_type != Drag_Type(0) || node.drop_target_type != Drag_Type(0) ||
			node.id in rt.file_drag_sources {
			return false
		}
		// Disabled controls and currently unfocusable navigation containers can
		// still become interactive while an opacity reveal is active. Restrict
		// Reveal to structurally passive node kinds, not just current focus flags.
		switch node.kind {
		case .Root, .Container, .Grid, .Text, .Image:
		case .Custom_Surface:
			if node.surface_interaction != .Inert { return false }
		case .Modal_Overlay, .Context_Menu_Overlay, .Context_Menu_Panel,
			.Button, .Tab, .Tab_Close, .Checkbox, .Slider, .Text_Field,
			.Text_Composition, .Virtual_List, .Virtual_Row, .Scroll_Region,
			.Split, .Split_Handle:
			return false
		}
		if len(node.children) > MOTION_REVEAL_SUBTREE_SCAN_LIMIT-count { return false }
		for child in node.children {
			stack[count] = child
			count += 1
		}
	}
	return true
}

@(private)
motion_intent_mode_resolve :: proc(
	intent: Motion_Intent,
	reduced_motion, disabled, opacity_property, surface_color_property: bool,
	policy: Motion_Theme_Policy,
) -> (mode: Motion_Mode, config: Motion_Config) {
	config = policy.translation
	if opacity_property { config = policy.opacity }
	if surface_color_property { config = policy.surface_color }
	if disabled || intent == .Snap { return .Snap, config }
	if intent == .Direct { return .Direct, config }
	if reduced_motion {
		if opacity_property && policy.reduced_motion == .Opacity_Fade {
			return .Settle, policy.reduced_opacity
		}
		return .Snap, config
	}
	return .Settle, config
}

motion_owner_is_current :: proc(rt: ^Runtime, handle: Motion_Owner_Handle) -> bool {
	if rt == nil || rt.motion_owners == nil || rt.motion_runtime_identity == 0 ||
		handle.runtime_identity != rt.motion_runtime_identity || handle.node == 0 || handle.generation == 0 {
		return false
	}
	state, found := rt.motion_owners[handle.node]
	if !found || state.generation != handle.generation { return false }
	node, node_found := rt.nodes[handle.node]
	return node_found && node != nil && node.active
}

// A request may coalesce several samples before the next presentation.
motion_queue_composition :: proc(rt: ^Runtime, owner: Node_ID) {
	if rt.composition_rebuild { return }
	if rt.motion_composition_roots == nil {
		rt.motion_composition_roots = make([dynamic]Node_ID, 0, 4, rt.persistent_allocator)
	}
	roots := rt.motion_composition_roots[:]
	if len(roots) == 0 || roots[len(roots)-1] != owner {
		append(&rt.motion_composition_roots, owner)
	}
}

motion_request_presentation :: proc(rt: ^Runtime, reason: string, owner: Node_ID = 0) {
	diagnostics := motion_diagnostics_ensure(rt)
	if diagnostics != nil {
		diagnostics.stats.presentation_requests += 1
		if rt.presentation_pending { diagnostics.stats.presentation_requests_coalesced += 1 }
	}
	rt.presentation_pending = true
	rt.motion_frame_pending = true
	if owner != 0 { motion_queue_composition(rt, owner) }
	when APP_MUTATION_DIAGNOSTICS_ENABLED {
		application_mutation_note_request(rt, .Presentation)
	}
	record_trace_literal(rt, .Invalidation, 0, reason)
	note_pending_work_cause(rt, trace_current_cause(rt))
}

motion_clamp_opacity :: proc(value: f64) -> f32 {
	return f32(clamp(value, f64(0), f64(1)))
}

motion_value_to_f32 :: proc(value: f64) -> (result: f32, ok: bool) {
	if !number_is_finite(value) || abs(value) > MOTION_F32_MAX { return 0, false }
	result = f32(value)
	return result, number_is_finite(f64(result))
}

motion_mode_valid :: proc(mode: Motion_Mode) -> bool {
	return mode == .Settle || mode == .Direct || mode == .Snap
}

motion_composition_values :: proc(rt: ^Runtime, owner: Node_ID) -> Motion_Composition_Values {
	result := Motion_Composition_Values{opacity=1}
	if rt == nil { return result }
	follower_opacity := f32(1)
	if rt.motion_follow != nil { result.translation[0] = rt.motion_follow.follows[owner].offset }
	if len(rt.canvas_followers) > 0 {
		follower, follows := rt.canvas_followers[owner]
		result.translation += follower.offset
		if follows { follower_opacity = follower.opacity }
		result.translating = follower.active
		// Its own clip goes with it; those around it stay.
		if follower.active { result.clip_policy = .Follow_Visual }
	}
	result.opacity = follower_opacity
	if rt.motion_owners == nil { return result }
	state, found := rt.motion_owners[owner]
	if !found { return result }
	if state.has_translation {
		result.translation += state.presented_translation
		result.translating ||= state.translation_active
	}
	if state.has_opacity { result.opacity *= state.presented_opacity }
	if state.has_surface_color {
		result.surface_color = state.presented_surface_color
		result.has_surface_color = true
	}
	style := style_transition_owner_value(state)
	if style.opacity_mode == .Immediate || style.opacity_mode == .Timed {
		result.opacity *= f32(clamp(style.opacity.presented, f64(0), f64(1)))
	}
	if style.translation_mode == .Immediate || style.translation_mode == .Timed {
		x, x_ok := motion_value_to_f32(style.translation.presented.x)
		y, y_ok := motion_value_to_f32(style.translation.presented.y)
		if x_ok && y_ok {
			result.translation[0] += x
			result.translation[1] += y
			result.translating ||= style.translation_mode == .Timed && style.translation.active
		}
	}
	if state.clip_policy == .Follow_Visual { result.clip_policy = .Follow_Visual }
	return result
}

motion_presentation :: proc(rt: ^Runtime, handle: Motion_Owner_Handle) -> Motion_Presentation {
	if rt == nil { return Motion_Presentation{status=.Invalid_Runtime} }
	if !motion_owner_is_current(rt, handle) { return Motion_Presentation{status=.Stale_Owner} }
	state := rt.motion_owners[handle.node]
	active := state.translation_active || state.opacity_active || state.surface_color_active ||
		style_transition_activity(style_transition_owner_value(state)) > 0
	deadline_established := (!state.translation_active || state.translation_deadline_established) &&
		(!state.opacity_active || state.opacity_deadline_established) &&
		(!state.surface_color_active || state.surface_color_deadline_established)
	return Motion_Presentation{
		target_translation=Motion_Vector2{
			state.translation.x.target if state.has_translation else 0,
			state.translation.y.target if state.has_translation else 0,
		},
		presented_translation=state.presented_translation,
		target_opacity=state.opacity.target if state.has_opacity else 1,
		presented_opacity=state.presented_opacity if state.has_opacity else 1,
		target_surface_color=Color{
			f32(state.surface_color.r.target) if state.has_surface_color else 0,
			f32(state.surface_color.g.target) if state.has_surface_color else 0,
			f32(state.surface_color.b.target) if state.has_surface_color else 0,
			state.presented_surface_color.a if state.has_surface_color else 1,
		},
		presented_surface_color=state.presented_surface_color,
		has_translation=state.has_translation,
		has_opacity=state.has_opacity,
		has_surface_color=state.has_surface_color,
		active=active,
		deadline_established=deadline_established,
		status=.Ok,
	}
}

motion_scalar_set_target :: proc(
	response: Motion_Scalar_Response,
	initialized: bool,
	base, target: f64,
	config: Motion_Config,
	mode: Motion_Mode,
	at: Motion_Time,
) -> (next: Motion_Scalar_Response, status: Motion_Status) {
	if !number_is_finite(target) { return response, .Invalid_Value }
	if !motion_config_valid(config) { return response, .Invalid_Configuration }
	if !motion_mode_valid(mode) { return response, .Invalid_Value }
	if !initialized {
		next, status = motion_scalar_create(base, target, 0, config, at)
		if status != .Ok { return response, status }
		switch mode {
		case .Settle:
			return next, .Ok
		case .Direct:
			return motion_scalar_direct(next, target, at)
		case .Snap:
			return motion_scalar_snap(next, target, at)
		}
	}
	if response.config != config {
		// A configuration change is a response replacement. Preserve the
		// currently presented position and velocity under the new policy.
		current := motion_scalar_sample(response, at)
		if current.status != .Ok { return response, current.status }
		next, status = motion_scalar_create(current.value, target, current.velocity, config, at)
		if status != .Ok { return response, status }
		switch mode {
		case .Settle: return next, .Ok
		case .Direct: return motion_scalar_direct(next, target, at)
		case .Snap: return motion_scalar_snap(next, target, at)
		}
	}
	switch mode {
	case .Settle: return motion_scalar_settle(response, target, at)
	case .Direct: return motion_scalar_direct(response, target, at)
	case .Snap: return motion_scalar_snap(response, target, at)
	}
	return response, .Invalid_Value
}

motion_translation_set_target :: proc(
	response: Motion_Translation_Response,
	initialized: bool,
	base, target: Motion_Vector2,
	config: Motion_Config,
	mode: Motion_Mode,
	at: Motion_Time,
) -> (next: Motion_Translation_Response, status: Motion_Status) {
	if !number_is_finite(target.x) || !number_is_finite(target.y) { return response, .Invalid_Value }
	if !motion_config_valid(config) { return response, .Invalid_Configuration }
	if !motion_mode_valid(mode) { return response, .Invalid_Value }
	if !initialized {
		next, status = motion_translation_create(base, target, {}, config, at)
		if status != .Ok { return response, status }
		switch mode {
		case .Settle: return next, .Ok
		case .Direct: return motion_translation_direct(next, target, at)
		case .Snap: return motion_translation_snap(next, target, at)
		}
	}
	if response.x.config != config {
		current := motion_translation_sample(response, at)
		if current.status != .Ok { return response, current.status }
		next, status = motion_translation_create(current.value, target, current.velocity, config, at)
		if status != .Ok { return response, status }
		switch mode {
		case .Settle: return next, .Ok
		case .Direct: return motion_translation_direct(next, target, at)
		case .Snap: return motion_translation_snap(next, target, at)
		}
	}
	switch mode {
	case .Settle: return motion_translation_settle(response, target, at)
	case .Direct: return motion_translation_direct(response, target, at)
	case .Snap: return motion_translation_snap(response, target, at)
	}
	return response, .Invalid_Value
}

motion_target_opacity :: proc(
	rt: ^Runtime,
	handle: Motion_Owner_Handle,
	target: f64,
	config: Motion_Config,
	mode: Motion_Mode,
	at: Motion_Time,
	source: Source_Site = {},
	cause: Cause_Context = {},
	record_diagnostics := true,
	loc := #caller_location,
) -> Motion_Runtime_Status {
	if rt == nil { return .Invalid_Runtime }
	event_source := source
	if event_source.file == "" { event_source = Source_Site{loc.file_path, int(loc.line), int(loc.column), "motion opacity"} }
	if target < 0 || target > 1 || !number_is_finite(target) {
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, .Invalid_Value, event_source, cause, "motion opacity") }
		return .Invalid_Value
	}
	if !motion_config_valid(config) {
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, .Invalid_Configuration, event_source, cause, "motion opacity") }
		return .Invalid_Configuration
	}
	if !motion_mode_valid(mode) {
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, .Invalid_Value, event_source, cause, "motion opacity") }
		return .Invalid_Value
	}
	if !motion_owner_is_current(rt, handle) {
		if record_diagnostics { motion_diagnostic_record(rt, .Failure, handle.node, .Stale_Owner, event_source, cause, coalesce=true) }
		return .Stale_Owner
	}
	if rt.motion_clock_initialized && i64(at) < i64(rt.motion_time) {
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, .Time_Rewound, event_source, cause, "motion opacity") }
		return .Time_Rewound
	}
	preflight := motion_sample_once(rt, at)
	if preflight.status != .Ok {
		if record_diagnostics && preflight.status == .Time_Rewound {
			return motion_diagnostic_failure(rt, handle.node, preflight.status, event_source, cause, "motion opacity")
		}
		return preflight.status
	}
	state := rt.motion_owners[handle.node]
	before := state
	next, kernel_status := motion_scalar_set_target(
		state.opacity, state.has_opacity, 1, target, config, mode, at,
	)
	if kernel_status != .Ok {
		status := motion_runtime_status(kernel_status)
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, status, event_source, cause, "motion opacity") }
		return status
	}
	changed := !state.has_opacity || state.opacity != next
	if !changed {
		if record_diagnostics { motion_diagnostic_record(rt, .Unchanged_Target, handle.node, source=event_source, cause=cause, coalesce=true) }
		return .Ok
	}
	sample := motion_scalar_sample(next, at)
	if sample.status != .Ok {
		status := motion_runtime_status(sample.status)
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, status, event_source, cause, "motion opacity") }
		return status
	}
	state.opacity = next
	state.has_opacity = true
	state.presented_opacity = motion_clamp_opacity(sample.value)
	state.opacity_sampled_at = at
	state.opacity_active = sample.active
	state.opacity_deadline_established = sample.deadline_established
	if record_diagnostics {
		state.intent = .Settle if mode == .Settle else (.Direct if mode == .Direct else .Snap)
		state.source = event_source
		state.cause = cause
	}
	rt.motion_owners[handle.node] = state
	style_transition_explicit_motion_relinquish(rt, handle.node, .Opacity)
	motion_request_presentation(rt, "retained motion opacity target changed", handle.node)
	if record_diagnostics {
		kind: Motion_Diagnostic_Kind = .Target_Declared
		if before.has_opacity { kind = .Retarget }
		if before.has_opacity && before.opacity.mode != state.opacity.mode { kind = .Mode_Change }
		motion_diagnostic_record(rt, kind, handle.node, source=event_source, cause=cause)
	}
	return .Ok
}

// motion_target_surface_color animates the fill of a retained semantic
// surface. It is an explicit paint property, not a renderer-independent
// promise that changing color avoids paint/upload work. RGB is sRGB-encoded;
// alpha must match the current fill and remains constant for the response.
motion_target_surface_color :: proc(
	rt: ^Runtime,
	handle: Motion_Owner_Handle,
	target: Color,
	config: Motion_Config,
	mode: Motion_Mode,
	at: Motion_Time,
	source: Source_Site = {},
	cause: Cause_Context = {},
	record_diagnostics := true,
	loc := #caller_location,
) -> Motion_Runtime_Status {
	if rt == nil { return .Invalid_Runtime }
	event_source := source
	if event_source.file == "" { event_source = Source_Site{loc.file_path, int(loc.line), int(loc.column), "motion surface color"} }
	if !motion_surface_color_is_valid(target) {
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, .Invalid_Value, event_source, cause, "motion surface color") }
		return .Invalid_Value
	}
	if !motion_config_valid(config) {
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, .Invalid_Configuration, event_source, cause, "motion surface color") }
		return .Invalid_Configuration
	}
	if !motion_mode_valid(mode) {
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, .Invalid_Value, event_source, cause, "motion surface color") }
		return .Invalid_Value
	}
	if !motion_owner_is_current(rt, handle) {
		if record_diagnostics { motion_diagnostic_record(rt, .Failure, handle.node, .Stale_Owner, event_source, cause, coalesce=true) }
		return .Stale_Owner
	}
	base, supported := motion_surface_color_base(rt, handle.node)
	if !supported {
		motion_surface_color_cancel(rt, handle.node, "unsupported semantic surface color binding removed")
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, .Unsupported_Property, event_source, cause, "motion surface color requires a solid semantic surface") }
		return .Unsupported_Property
	}
	if base.a != target.a {
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, .Invalid_Value, event_source, cause, "motion surface color alpha must remain constant") }
		return .Invalid_Value
	}
	if rt.motion_clock_initialized && i64(at) < i64(rt.motion_time) {
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, .Time_Rewound, event_source, cause, "motion surface color") }
		return .Time_Rewound
	}
	preflight := motion_sample_once(rt, at)
	if preflight.status != .Ok {
		if record_diagnostics && preflight.status == .Time_Rewound {
			return motion_diagnostic_failure(rt, handle.node, preflight.status, event_source, cause, "motion surface color")
		}
		return preflight.status
	}
	state := rt.motion_owners[handle.node]
	before := state
	if state.has_surface_color { base = state.presented_surface_color }
	next, kernel_status := motion_color_response_set_target(
		state.surface_color, state.has_surface_color, base, target, config, mode, at,
	)
	if kernel_status != .Ok {
		status := motion_runtime_status(kernel_status)
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, status, event_source, cause, "motion surface color") }
		return status
	}
	if state.has_surface_color && state.surface_color == next {
		if record_diagnostics { motion_diagnostic_record(rt, .Unchanged_Target, handle.node, source=event_source, cause=cause, coalesce=true) }
		return .Ok
	}
	sample := motion_color_response_sample(next, target.a, at)
	if sample.status != .Ok {
		status := motion_runtime_status(sample.status)
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, status, event_source, cause, "motion surface color") }
		return status
	}
	state.surface_color = next
	state.has_surface_color = true
	state.presented_surface_color = sample.value
	state.surface_color_sampled_at = at
	state.surface_color_active = sample.active
	state.surface_color_deadline_established = sample.deadline_established
	if record_diagnostics {
		state.intent = .Settle if mode == .Settle else (.Direct if mode == .Direct else .Snap)
		state.source = event_source
		state.cause = cause
	}
	rt.motion_owners[handle.node] = state
	style_transition_explicit_motion_relinquish(rt, handle.node, .Surface)
	motion_request_presentation(rt, "retained semantic surface color target changed", handle.node)
	if record_diagnostics {
		kind: Motion_Diagnostic_Kind = .Target_Declared
		if before.has_surface_color { kind = .Retarget }
		if before.has_surface_color && before.surface_color.r.mode != state.surface_color.r.mode { kind = .Mode_Change }
		motion_diagnostic_record(rt, kind, handle.node, source=event_source, cause=cause)
	}
	return .Ok
}

motion_target_translation :: proc(
	rt: ^Runtime,
	handle: Motion_Owner_Handle,
	target: Motion_Vector2,
	config: Motion_Config,
	mode: Motion_Mode,
	at: Motion_Time,
	source: Source_Site = {},
	cause: Cause_Context = {},
	record_diagnostics := true,
	loc := #caller_location,
) -> Motion_Runtime_Status {
	if rt == nil { return .Invalid_Runtime }
	event_source := source
	if event_source.file == "" { event_source = Source_Site{loc.file_path, int(loc.line), int(loc.column), "motion translation"} }
	if !number_is_finite(target.x) || !number_is_finite(target.y) ||
		abs(target.x) > MOTION_TRANSLATION_COMPONENT_MAX || abs(target.y) > MOTION_TRANSLATION_COMPONENT_MAX {
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, .Invalid_Value, event_source, cause, "motion translation") }
		return .Invalid_Value
	}
	if !motion_config_valid(config) {
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, .Invalid_Configuration, event_source, cause, "motion translation") }
		return .Invalid_Configuration
	}
	if !motion_mode_valid(mode) {
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, .Invalid_Value, event_source, cause, "motion translation") }
		return .Invalid_Value
	}
	if !motion_owner_is_current(rt, handle) {
		if record_diagnostics { motion_diagnostic_record(rt, .Failure, handle.node, .Stale_Owner, event_source, cause, coalesce=true) }
		return .Stale_Owner
	}
	if rt.motion_clock_initialized && i64(at) < i64(rt.motion_time) {
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, .Time_Rewound, event_source, cause, "motion translation") }
		return .Time_Rewound
	}
	preflight := motion_sample_once(rt, at)
	if preflight.status != .Ok {
		if record_diagnostics && preflight.status == .Time_Rewound {
			return motion_diagnostic_failure(rt, handle.node, preflight.status, event_source, cause, "motion translation")
		}
		return preflight.status
	}
	state := rt.motion_owners[handle.node]
	before := state
	next, kernel_status := motion_translation_set_target(
		state.translation, state.has_translation, {}, target, config, mode, at,
	)
	if kernel_status != .Ok {
		status := motion_runtime_status(kernel_status)
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, status, event_source, cause, "motion translation") }
		return status
	}
	if state.has_translation && state.translation == next {
		if record_diagnostics { motion_diagnostic_record(rt, .Unchanged_Target, handle.node, source=event_source, cause=cause, coalesce=true) }
		return .Ok
	}
	sample := motion_translation_sample(next, at)
	if sample.status != .Ok {
		status := motion_runtime_status(sample.status)
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, status, event_source, cause, "motion translation") }
		return status
	}
	x, x_ok := motion_value_to_f32(sample.value.x)
	y, y_ok := motion_value_to_f32(sample.value.y)
	if !x_ok || !y_ok {
		if record_diagnostics { return motion_diagnostic_failure(rt, handle.node, .Numeric_Overflow, event_source, cause, "motion translation") }
		return .Numeric_Overflow
	}
	state.translation = next
	state.has_translation = true
	state.presented_translation = [2]f32{x, y}
	state.translation_sampled_at = at
	state.translation_active = sample.active
	state.translation_deadline_established = sample.deadline_established
	if record_diagnostics {
		state.intent = .Settle if mode == .Settle else (.Direct if mode == .Direct else .Snap)
		state.source = event_source
		state.cause = cause
	}
	// A Direct or Snap retarget ends any layout continuity on this owner now,
	// because an inactive response receives no further host tick.
	if !state.translation_active { _ = motion_continuity_conclude(&state) }
	rt.motion_owners[handle.node] = state
	style_transition_explicit_motion_relinquish(rt, handle.node, .Translation)
	motion_request_presentation(rt, "retained motion translation target changed", handle.node)
	if record_diagnostics {
		kind: Motion_Diagnostic_Kind = .Target_Declared
		if before.has_translation { kind = .Retarget }
		if before.has_translation && before.translation.x.mode != state.translation.x.mode { kind = .Mode_Change }
		motion_diagnostic_record(rt, kind, handle.node, source=event_source, cause=cause)
	}
	return .Ok
}

// motion_apply_intent is the ordinary application path: logical selection or
// visibility changes once, and the runtime owns the retained record, clock,
// retargeting and presentation policy. Reveal initializes only fresh retained
// properties. Target layout, hit testing and accessibility remain authoritative
// immediately; therefore interactive descendants are rejected for Reveal.
motion_apply_intent :: proc(
	rt: ^Runtime,
	owner: Node_ID,
	target: Motion_Target,
	intent: Motion_Intent = .Settle,
	reveal_offset: Motion_Vector2 = {},
	source: Source_Site = {},
	cause: Cause_Context = {},
	loc := #caller_location,
) -> Motion_Runtime_Status {
	if rt == nil { return .Invalid_Runtime }
	if intent != .Settle && intent != .Direct && intent != .Snap && intent != .Reveal {
		return .Invalid_Value
	}
	if !number_is_finite(reveal_offset.x) || !number_is_finite(reveal_offset.y) ||
		abs(reveal_offset.x) > MOTION_TRANSLATION_COMPONENT_MAX ||
		abs(reveal_offset.y) > MOTION_TRANSLATION_COMPONENT_MAX {
		return .Invalid_Value
	}
	if target.has_opacity && (!number_is_finite(target.opacity) || target.opacity < 0 || target.opacity > 1) {
		return .Invalid_Value
	}
	if target.has_translation && (!number_is_finite(target.translation.x) || !number_is_finite(target.translation.y) ||
		abs(target.translation.x) > MOTION_TRANSLATION_COMPONENT_MAX ||
		abs(target.translation.y) > MOTION_TRANSLATION_COMPONENT_MAX) {
		return .Invalid_Value
	}
	if target.has_surface_color && !motion_surface_color_is_valid(target.surface_color) { return .Invalid_Value }
	if target.clip_policy != .Static && target.clip_policy != .Follow_Visual {
		return .Invalid_Value
	}
	if target.interaction_policy != .Target_Static { return .Unsupported_Property }
	if !target.has_translation && !target.has_opacity && !target.has_surface_color && target.clip_policy == .Static { return .Ok }
	if !rt.motion_clock_initialized { return .Clock_Unavailable }
	event_source := source
	node, found := rt.nodes[owner]
	if !found || node == nil || !node.active { return .Owner_Not_Retained }
	if intent == .Reveal && !motion_reveal_subtree_is_noninteractive(rt, owner) {
		return .Interactive_Reveal_Unsupported
	}
	if target.has_surface_color {
		base, supported := motion_surface_color_base(rt, owner)
		if !supported { return .Unsupported_Property }
		if target.surface_color.a != base.a { return .Invalid_Value }
	}
	if event_source.file == "" {
		event_source = Source_Site{loc.file_path, int(loc.line), int(loc.column), "motion intent"}
	}
	policy := style_theme_motion_policy(rt, node.style_environment.theme)
	if !motion_theme_policy_valid(policy) { return .Invalid_Configuration }
	handle, owner_status := motion_owner_begin(rt, owner)
	if owner_status != .Ok { return owner_status }
	before := rt.motion_owners[owner]
	current := motion_presentation(rt, handle)
	if current.status != .Ok { return current.status }
	reduced := node.style_environment.accessibility.reduce_motion
	translation_mode, translation_config := motion_intent_mode_resolve(
		intent, reduced, node.disabled, false, false, policy,
	)
	opacity_mode, opacity_config := motion_intent_mode_resolve(
		intent, reduced, node.disabled, true, false, policy,
	)
	color_mode, color_config := motion_intent_mode_resolve(
		intent, reduced, node.disabled, false, true, policy,
	)
	if intent == .Reveal {
		// The fresh frame is paint-only hidden/offset before the response starts.
		// Reduced motion skips spatial displacement; an opted-in opacity fade may
		// still begin at zero and converge under its shorter theme policy.
		if target.has_translation && !current.has_translation && !reduced && !node.disabled {
			initial := Motion_Vector2{
				target.translation.x+reveal_offset.x,
				target.translation.y+reveal_offset.y,
			}
			if status := motion_target_translation(rt, handle, initial, policy.translation, .Snap, rt.motion_time,
				source=event_source, cause=cause, record_diagnostics=false); status != .Ok {
				return status
			}
		}
		if target.has_opacity && !current.has_opacity && !node.disabled &&
			(!reduced || policy.reduced_motion == .Opacity_Fade) {
			if status := motion_target_opacity(rt, handle, 0, policy.opacity, .Snap, rt.motion_time,
				source=event_source, cause=cause, record_diagnostics=false); status != .Ok {
				return status
			}
		}
	}
	if target.has_translation {
		if status := motion_target_translation(rt, handle, target.translation, translation_config, translation_mode, rt.motion_time,
			source=event_source, cause=cause, record_diagnostics=false); status != .Ok {
			return status
		}
	}
	if target.has_opacity {
		if status := motion_target_opacity(rt, handle, target.opacity, opacity_config, opacity_mode, rt.motion_time,
			source=event_source, cause=cause, record_diagnostics=false); status != .Ok {
			return status
		}
	}
	if target.has_surface_color {
		if status := motion_target_surface_color(rt, handle, target.surface_color, color_config, color_mode, rt.motion_time,
			source=event_source, cause=cause, record_diagnostics=false); status != .Ok {
			return status
		}
	}
	reduced_opacity_bounded_snap := false
	if reduced && policy.reduced_motion == .Opacity_Fade && target.has_opacity && opacity_mode == .Settle {
		candidate := rt.motion_owners[owner].opacity
		if !candidate.deadline_established || candidate.settle_after_ns > MOTION_REDUCED_OPACITY_MAX_NS {
			// The initial settle request has not been submitted yet. Replace its
			// response at the same injected time so no intermediate fade is shown.
			snapped, snap_status := motion_scalar_snap(candidate, target.opacity, rt.motion_time)
			if snap_status != .Ok { return motion_runtime_status(snap_status) }
			state := rt.motion_owners[owner]
			state.opacity = snapped
			state.has_opacity = true
			state.presented_opacity = motion_clamp_opacity(target.opacity)
			state.opacity_sampled_at = rt.motion_time
			state.opacity_active = false
			state.opacity_deadline_established = true
			rt.motion_owners[owner] = state
			opacity_mode = .Snap
			reduced_opacity_bounded_snap = true
		}
	}
	state := rt.motion_owners[owner]
	translation_changed := target.has_translation &&
		(!before.has_translation || before.translation != state.translation)
	opacity_changed := target.has_opacity &&
		(!before.has_opacity || before.opacity != state.opacity)
	color_changed := target.has_surface_color &&
		(!before.has_surface_color || before.surface_color != state.surface_color)
	clip_policy_changed := before.clip_policy != target.clip_policy
	state.clip_policy = target.clip_policy
	translation_mode_changed := before.has_translation && target.has_translation &&
		before.translation.x.mode != state.translation.x.mode
	opacity_mode_changed := before.has_opacity && target.has_opacity && before.opacity.mode != state.opacity.mode
	color_mode_changed := before.has_surface_color && target.has_surface_color && before.surface_color.r.mode != state.surface_color.r.mode
	if translation_changed || opacity_changed || color_changed || clip_policy_changed {
		state.intent = intent
		state.source = event_source
		state.cause = cause
		rt.motion_owners[owner] = state
	}
	diagnostics := motion_diagnostics_ensure(rt)
	diagnostics.stats.intent_declarations += 1
	if translation_changed || opacity_changed || color_changed {
		if translation_mode_changed || opacity_mode_changed || color_mode_changed {
			motion_diagnostic_record(rt, .Mode_Change, owner, source=event_source, cause=cause)
		} else if before.has_translation || before.has_opacity || before.has_surface_color {
			motion_diagnostic_record(rt, .Retarget, owner, source=event_source, cause=cause)
		} else {
			motion_diagnostic_record(rt, .Target_Declared, owner, source=event_source, cause=cause)
		}
	} else {
		motion_diagnostic_record(rt, .Unchanged_Target, owner, source=event_source, cause=cause, coalesce=true)
	}
	if clip_policy_changed && !translation_changed && !opacity_changed && !color_changed {
		motion_request_presentation(rt, "motion clip policy changed", owner)
	}
	if intent == .Reveal && ((!before.has_translation && target.has_translation) || (!before.has_opacity && target.has_opacity) ||
		(!before.has_surface_color && target.has_surface_color)) {
		motion_diagnostic_record(rt, .Reveal, owner, source=event_source, cause=cause, coalesce=true)
	}
	if reduced && intent != .Direct && intent != .Snap &&
		((target.has_translation && translation_mode == .Snap) || (target.has_opacity && opacity_mode == .Snap) ||
		 (target.has_surface_color && color_mode == .Snap)) {
		reason := Motion_Diagnostic_Reason(.None)
		if reduced_opacity_bounded_snap { reason = .Reduced_Opacity_Fade_Exceeded_Bound }
		motion_diagnostic_record(rt, .Reduced_Motion_Rewrite, owner, source=event_source, cause=cause, reason=reason, coalesce=true)
	}
	return .Ok
}

motion_sample_validate :: proc(state: Motion_Retained_Owner, at: Motion_Time) -> Motion_Runtime_Status {
	if state.has_opacity {
		sample := motion_scalar_sample(state.opacity, at)
		if sample.status != .Ok { return motion_runtime_status(sample.status) }
	}
	if state.has_translation {
		sample := motion_translation_sample(state.translation, at)
		if sample.status != .Ok { return motion_runtime_status(sample.status) }
		_, x_ok := motion_value_to_f32(sample.value.x)
		_, y_ok := motion_value_to_f32(sample.value.y)
		if !x_ok || !y_ok { return .Numeric_Overflow }
	}
	if state.has_surface_color {
		sample := motion_color_response_sample(state.surface_color, state.presented_surface_color.a, at)
		if sample.status != .Ok { return motion_runtime_status(sample.status) }
		for channel in sample.raw {
			if !number_is_finite(channel) { return .Numeric_Overflow }
		}
	}
	return .Ok
}

// motion_sample_once brings every response up to `at` before a retarget. A
// timestamp that has already been sampled is not sampled again: otherwise each
// retarget would revisit every owner, so declaring many targets in one
// description, or dragging while other motion runs, would scale with the
// product of the two.
@(private)
motion_sample_once :: proc(rt: ^Runtime, at: Motion_Time) -> Motion_Tick_Result {
	if rt != nil && rt.motion_sampled && rt.motion_sampled_at == at && rt.motion_time == at {
		return Motion_Tick_Result{status=.Ok}
	}
	return motion_tick(rt, at)
}

// motion_tick samples every active retained response at one injected time.
// It is all-or-nothing on errors, schedules a presentation-only frame when a
// visible value changes, and reports active responses without certified
// deadlines so a future scheduler can apply an explicit bounded policy.
motion_tick :: proc(rt: ^Runtime, at: Motion_Time) -> Motion_Tick_Result {
	if rt == nil { return Motion_Tick_Result{status=.Invalid_Runtime} }
	if rt.motion_clock_initialized && i64(at) < i64(rt.motion_time) {
		return Motion_Tick_Result{status=.Time_Rewound}
	}
	if rt.motion_owners == nil {
		rt.motion_time = at
		rt.motion_clock_initialized = true
		result := Motion_Tick_Result{status=.Ok}
		motion_follow_tick(rt, at, &result)
		motion_travel_tick(rt, at, &result)
		canvas_motion_tick(rt, at, &result)
		motion_exits_tick(rt, at, &result)
		return result
	}
	if rt.motion_diagnostics != nil {
		rt.motion_diagnostics.stats.sample_ticks += 1
		if rt.motion_owners != nil {
			rt.motion_diagnostics.stats.owner_visits += u64(len(rt.motion_owners))
			for _, state in rt.motion_owners {
				if state.has_translation { rt.motion_diagnostics.stats.property_samples += 1 }
				if state.has_opacity { rt.motion_diagnostics.stats.property_samples += 1 }
				if state.has_surface_color { rt.motion_diagnostics.stats.property_samples += 1 }
				rt.motion_diagnostics.stats.property_samples += u64(
					style_transition_activity(style_transition_owner_value(state)),
				)
			}
		}
	}
	if rt.motion_owners != nil {
		for owner, state in rt.motion_owners {
			status := motion_sample_validate(state, at)
			if status != .Ok {
				motion_diagnostic_record(rt, .Failure, owner, status, coalesce=true)
				return Motion_Tick_Result{status=status}
			}
			if status := style_transition_validate_sample(style_transition_owner_value(state), at); status != .Ok {
				motion_diagnostic_record(rt, .Failure, owner, status, coalesce=true)
				return Motion_Tick_Result{status=status}
			}
		}
	}
	result := Motion_Tick_Result{status=.Ok}
	rt.motion_time = at
	rt.motion_clock_initialized = true
	rt.motion_sampled = true
	rt.motion_sampled_at = at
	released: [MOTION_RETAINED_MAX_OWNERS]Node_ID
	released_count := 0
	if rt.motion_owners != nil {
	for owner, &state in rt.motion_owners {
		changed := false
		owner_active := false
		settled := false
		clamped_now := false
		if state.has_opacity {
			sample := motion_scalar_sample(state.opacity, at)
			clamped_now = sample.value < 0 || sample.value > 1
			if state.opacity_active && !sample.active { settled = true }
			newly_clamped := clamped_now && !state.opacity_clamped
			state.opacity_clamped = clamped_now
			presented := motion_clamp_opacity(sample.value)
			if presented != state.presented_opacity { changed = true }
			state.presented_opacity = presented
			state.opacity_sampled_at = at
			state.opacity_active = sample.active
			state.opacity_deadline_established = sample.deadline_established
			if sample.active {
				result.active_properties += 1
				owner_active = true
				if !sample.deadline_established { result.unestablished_deadlines += 1 }
			}
			if newly_clamped {
				motion_diagnostic_record(rt, .Opacity_Clamp, owner, detail_value=Motion_Vector2{sample.value, 0})
			}
		}
		if state.has_translation {
			sample := motion_translation_sample(state.translation, at)
			if state.translation_active && !sample.active { settled = true }
			x, _ := motion_value_to_f32(sample.value.x)
			y, _ := motion_value_to_f32(sample.value.y)
			presented := [2]f32{x, y}
			// Coming to rest rounds the translation to device pixels, which can
			// show even when the last sample did not move.
			if presented != state.presented_translation || state.translation_active && !sample.active &&
				translation_snap(presented, rt.presentation_scale_x, rt.presentation_scale_y) != presented { changed = true }
			state.presented_translation = presented
			state.translation_sampled_at = at
			state.translation_active = sample.active
			state.translation_deadline_established = sample.deadline_established
			if sample.active {
				result.active_properties += 1
				owner_active = true
				if !sample.deadline_established { result.unestablished_deadlines += 1 }
			}
		}
		if state.has_surface_color {
			sample := motion_color_response_sample(state.surface_color, state.presented_surface_color.a, at)
			if state.surface_color_active && !sample.active { settled = true }
			if sample.value != state.presented_surface_color { changed = true }
			state.presented_surface_color = sample.value
			state.surface_color_sampled_at = at
			state.surface_color_active = sample.active
			state.surface_color_deadline_established = sample.deadline_established
			if sample.active {
				result.active_properties += 1
				owner_active = true
				if !sample.deadline_established { result.unestablished_deadlines += 1 }
			}
		}
		style_active := 0
		style_settled := false
		settled_property := Style_Transition_Property.None
		style_mix := f64(1)
		if state.style_transition != nil {
			style_surface_before := state.style_transition.surface.presented
			style_surface_timed := state.style_transition.surface_mode == .Timed &&
				state.style_transition.surface.active
			style_changed, sampled_active, sampled_settled, sampled_property, sampled_mix :=
				style_transition_sample(state.style_transition, at)
			style_active, style_settled = sampled_active, sampled_settled
			settled_property, style_mix = sampled_property, sampled_mix
			if style_changed { changed = true }
			if style_surface_timed && state.style_transition.surface.presented != style_surface_before {
				style_transition_request_owner_paint(rt, owner)
			}
		}
		if style_active > 0 {
			owner_active = true
			result.active_properties += style_active
		}
		if style_settled {
			style_transition_diagnostic_record(
				rt, owner, .Style_Transition_Settled, .None, style_mix,
				state.style_transition.visual_state, settled_property, .Timed,
			)
			settled = true
		}
		if owner_active { result.active_owners += 1 }
		if settled { motion_diagnostic_record(rt, .Settled, owner) }
		if state.continuity && !state.translation_active {
			// Restoring the clip policy changes composition even when the final
			// position equals the previous sample.
			changed = true
			if motion_continuity_conclude(&state) {
				released[released_count] = owner
				released_count += 1
			}
		}
		if state.presence && motion_presence_conclude(&state) {
			changed = true
			released[released_count] = owner
			released_count += 1
		}
		if changed {
			motion_queue_composition(rt, owner)
			result.changed_owners += 1
			presentation_output_mark_node_dirty(rt, owner)
		}
	}
	}
	for owner in released[:released_count] { delete_key(&rt.motion_owners, owner) }
	if result.changed_owners > 0 {
		motion_request_presentation(rt, "retained motion presentation sampled")
	}
	motion_follow_tick(rt, at, &result)
	motion_travel_tick(rt, at, &result)
	canvas_motion_tick(rt, at, &result)
	motion_exits_tick(rt, at, &result)
	return result
}

motion_retained_owner_is_active :: proc(rt: ^Runtime, owner: Node_ID) -> bool {
	if rt == nil || rt.motion_owners == nil { return false }
	state, found := rt.motion_owners[owner]
	return found && (state.opacity_active || state.translation_active || state.surface_color_active ||
		style_transition_activity(style_transition_owner_value(state)) > 0)
}

motion_activity :: proc(rt: ^Runtime) -> Motion_Activity {
	result := Motion_Activity{}
	if rt == nil { return result }
	if rt.motion_owners != nil {
	for _, state in rt.motion_owners {
		owner_active := false
		if state.opacity_active {
			result.active_properties += 1
			owner_active = true
			if !state.opacity_deadline_established { result.unestablished_deadlines += 1 }
		}
		if state.translation_active {
			result.active_properties += 1
			owner_active = true
			if !state.translation_deadline_established { result.unestablished_deadlines += 1 }
		}
		if state.surface_color_active {
			result.active_properties += 1
			owner_active = true
			if !state.surface_color_deadline_established { result.unestablished_deadlines += 1 }
		}
		style_properties := style_transition_activity(style_transition_owner_value(state))
		result.active_properties += style_properties
		if style_properties > 0 { owner_active = true }
		if owner_active { result.active_owners += 1 }
	}
	}
	motion_exits_activity(rt, &result.active_owners, &result.active_properties)
	motion_follow_activity(rt, &result)
	motion_travel_activity(rt, &result)
	canvas_motion_activity(rt, &result)
	return result
}

// motion_snap_unestablished applies the host's bounded policy to active
// responses whose conservative settlement deadline could not be certified.
// Certified responses are untouched. The operation preflights all affected
// values before mutation and requests at most one presentation update.
motion_snap_unestablished :: proc(rt: ^Runtime, at: Motion_Time) -> Motion_Tick_Result {
	if rt == nil { return Motion_Tick_Result{status=.Invalid_Runtime} }
	if rt.motion_clock_initialized && i64(at) < i64(rt.motion_time) {
		return Motion_Tick_Result{status=.Time_Rewound}
	}
	if rt.motion_owners == nil {
		rt.motion_time = at
		rt.motion_clock_initialized = true
		return Motion_Tick_Result{status=.Ok}
	}
	for owner, state in rt.motion_owners {
		if state.opacity_active && !state.opacity_deadline_established {
			if status := motion_sample_validate(state, at); status != .Ok {
				motion_diagnostic_record(rt, .Failure, owner, status, coalesce=true)
				return Motion_Tick_Result{status=status}
			}
		}
		if state.translation_active && !state.translation_deadline_established {
			if status := motion_sample_validate(state, at); status != .Ok {
				motion_diagnostic_record(rt, .Failure, owner, status, coalesce=true)
				return Motion_Tick_Result{status=status}
			}
		}
		if state.surface_color_active && !state.surface_color_deadline_established {
			if status := motion_sample_validate(state, at); status != .Ok {
				motion_diagnostic_record(rt, .Failure, owner, status, coalesce=true)
				return Motion_Tick_Result{status=status}
			}
		}
	}
	result := Motion_Tick_Result{status=.Ok}
	rt.motion_time = at
	rt.motion_clock_initialized = true
	released: [MOTION_RETAINED_MAX_OWNERS]Node_ID
	released_count := 0
	for owner, &state in rt.motion_owners {
		changed := false
		snapped := false
		if state.opacity_active && !state.opacity_deadline_established {
			next, status := motion_scalar_snap(state.opacity, state.opacity.target, at)
			if status != .Ok { return Motion_Tick_Result{status=motion_runtime_status(status)} }
			presented := motion_clamp_opacity(next.target)
			changed = changed || presented != state.presented_opacity
			state.opacity = next
			state.presented_opacity = presented
			state.opacity_sampled_at = at
			state.opacity_active = false
			state.opacity_deadline_established = true
			snapped = true
		}
		if state.translation_active && !state.translation_deadline_established {
			target := Motion_Vector2{state.translation.x.target, state.translation.y.target}
			next, status := motion_translation_snap(state.translation, target, at)
			if status != .Ok { return Motion_Tick_Result{status=motion_runtime_status(status)} }
			x, x_ok := motion_value_to_f32(target.x)
			y, y_ok := motion_value_to_f32(target.y)
			if !x_ok || !y_ok { return Motion_Tick_Result{status=.Numeric_Overflow} }
			presented := [2]f32{x, y}
			changed = changed || presented != state.presented_translation ||
				translation_snap(presented, rt.presentation_scale_x, rt.presentation_scale_y) != presented
			state.translation = next
			state.presented_translation = presented
			state.translation_sampled_at = at
			state.translation_active = false
			state.translation_deadline_established = true
			snapped = true
		}
		if state.surface_color_active && !state.surface_color_deadline_established {
			target := Color{
				f32(state.surface_color.r.target), f32(state.surface_color.g.target),
				f32(state.surface_color.b.target), state.presented_surface_color.a,
			}
			next, status := motion_color_response_set_target(
				state.surface_color, true, state.presented_surface_color, target,
				state.surface_color.r.config, .Snap, at,
			)
			if status != .Ok { return Motion_Tick_Result{status=motion_runtime_status(status)} }
			sample := motion_color_response_sample(next, target.a, at)
			if sample.status != .Ok { return Motion_Tick_Result{status=motion_runtime_status(sample.status)} }
			changed = changed || sample.value != state.presented_surface_color
			state.surface_color = next
			state.presented_surface_color = sample.value
			state.surface_color_sampled_at = at
			state.surface_color_active = false
			state.surface_color_deadline_established = true
			snapped = true
		}
		if snapped { motion_diagnostic_record(rt, .Bounded_Snap, owner) }
		if state.continuity && !state.translation_active {
			changed = true
			if motion_continuity_conclude(&state) {
				released[released_count] = owner
				released_count += 1
			}
		}
		if state.presence && motion_presence_conclude(&state) {
			changed = true
			released[released_count] = owner
			released_count += 1
		}
		if changed {
			motion_queue_composition(rt, owner)
			result.changed_owners += 1
		}
	}
	for owner in released[:released_count] { delete_key(&rt.motion_owners, owner) }
	if result.changed_owners > 0 {
		motion_request_presentation(rt, "uncertified retained motion reached host duration limit")
	}
	activity := motion_activity(rt)
	result.active_properties = activity.active_properties
	result.active_owners = activity.active_owners
	result.unestablished_deadlines = activity.unestablished_deadlines
	return result
}

motion_retire_owner :: proc(rt: ^Runtime, owner: Node_ID) {
	if rt == nil || rt.motion_owners == nil { return }
	if state, found := rt.motion_owners[owner]; found {
		source := Source_Site{}
		if node, node_found := rt.nodes[owner]; node_found && node != nil { source = node.site }
		motion_diagnostic_record(rt, .Owner_Retired, owner, source=source, cause=trace_current_cause(rt))
		_ = state
	}
	style_transition_owner_storage_release(rt, owner)
	delete_key(&rt.motion_owners, owner)
}

// motion_owner_release cancels an owner's current motion, removes its sidecar
// record, and leaves the retained node alive. Releasing resets its presentation
// to neutral translation/opacity and restores style-resolved semantic fill on
// the next composition; callers that need another resting presentation should
// commit that state before releasing.
motion_owner_release :: proc(rt: ^Runtime, handle: Motion_Owner_Handle, loc := #caller_location) -> Motion_Runtime_Status {
	if rt == nil { return .Invalid_Runtime }
	source := Source_Site{loc.file_path, int(loc.line), int(loc.column), "motion release"}
	if !motion_owner_is_current(rt, handle) {
		motion_diagnostic_record(rt, .Failure, handle.node, .Stale_Owner, source, trace_current_cause(rt), coalesce=true)
		return .Stale_Owner
	}
	state := rt.motion_owners[handle.node]
	visible_change := state.presented_translation != [2]f32{} || state.has_surface_color ||
		(state.has_opacity && state.presented_opacity != 1) ||
		style_transition_visible_change(style_transition_owner_value(state))
	style_transition_owner_storage_release(rt, handle.node)
	motion_diagnostic_record(rt, .Release, handle.node, source=source, cause=trace_current_cause(rt))
	delete_key(&rt.motion_owners, handle.node)
	if visible_change { motion_request_presentation(rt, "retained motion owner released", handle.node) }
	return .Ok
}

// Motion geometry is paint-only. Ancestor translation is accumulated through
// retained hierarchy; clips, hit regions and accessibility target bounds stay
// at their logical target geometry by design in this first integration.
motion_compose_subtree :: proc(
	rt: ^Runtime,
	owner: Node_ID,
	inherited_translation: [2]f32,
	inherited_opacity: f32,
	inherited_translating: bool,
) -> Motion_Composition_Values {
	local := motion_composition_values(rt, owner)
	return Motion_Composition_Values{
		translation=[2]f32{
			inherited_translation[0]+local.translation[0],
			inherited_translation[1]+local.translation[1],
		},
		translating=inherited_translating || local.translating,
		opacity=clamp(inherited_opacity*local.opacity, f32(0), f32(1)),
		surface_color=local.surface_color,
		has_surface_color=local.has_surface_color,
		clip_policy=local.clip_policy,
	}
}
