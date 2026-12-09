package alicorn

// Text field caret blink.
//
// A focused Text_Field's caret alternates between visible and hidden on a
// fixed half period, the way a native text box does. The runtime owns only the
// phase and one deadline; hosts own the clock and the waiting, exactly as they
// do for tooltips and notices:
//
//   - caret_blink_next_deadline reports the single timestamp at which the
//     phase next flips, or zero when nothing blinks. A host includes it in its
//     event wait, so an idle focused field wakes at the blink cadence and an
//     unfocused window does not wake for it at all.
//   - caret_blink_advance flips a due phase and invalidates the focused
//     field's paint only. It never requests an application description, layout
//     or text shaping.
//
// The caret is solid, with no deadline armed, while the field has a selection
// (a range of bytes; the two ends may differ only in affinity)
// or an active IME composition, while the app's accessibility appearance asks
// for reduced motion, while the host reports its window inactive, and when the
// platform preference disables blinking. Any edit, caret move, selection
// change, pointer press or focus change shows the caret and restarts the
// cycle.

CARET_BLINK_DEFAULT_HALF_PERIOD_NS :: u64(530_000_000)

Caret_Blink_State :: struct {
	// node and rect identify the caret last painted; a change in either is an
	// edit, move or focus change and restarts the cycle with the caret visible.
	node: Node_ID,
	rect: Rect,
	// hidden is the off phase. Zero value is visible so a new runtime paints a
	// caret before any host has armed a deadline.
	hidden: bool,
	deadline_ns: u64,
	// half_period_ns zero selects the default; solid disables blinking.
	half_period_ns: u64,
	solid: bool,
	window_inactive: bool,
}

// text_caret_blink_configure applies the platform's caret preference. A zero
// half period keeps the default; enabled=false keeps the caret solid.
text_caret_blink_configure :: proc(rt: ^Runtime, half_period_ns: u64, enabled: bool) {
	if rt == nil { return }
	state := &rt.caret_blink
	if state.half_period_ns == half_period_ns && state.solid == !enabled { return }
	state.half_period_ns = half_period_ns
	state.solid = !enabled
	state.deadline_ns = 0
}

// text_caret_blink_set_window_active tells the runtime whether its host window
// has input focus. An inactive window leaves the caret solid and arms nothing.
text_caret_blink_set_window_active :: proc(rt: ^Runtime, active: bool) {
	if rt == nil || rt.caret_blink.window_inactive == !active { return }
	rt.caret_blink.window_inactive = !active
	rt.caret_blink.deadline_ns = 0
}

@(private)
caret_blink_half_period :: proc(rt: ^Runtime) -> u64 {
	if rt.caret_blink.half_period_ns == 0 { return CARET_BLINK_DEFAULT_HALF_PERIOD_NS }
	return rt.caret_blink.half_period_ns
}

@(private)
caret_blink_node_blinks :: proc(rt: ^Runtime, node: ^Node) -> bool {
	state := &rt.caret_blink
	return node != nil && node.kind == .Text_Field && node.active && rt.focused == node.id &&
		!state.solid && !state.window_inactive &&
		!node.composition.active && node.selection_anchor.byte == node.selection_focus.byte &&
		!node.style_environment.accessibility.reduce_motion
}

// caret_blink_paint is called as a focused field's caret is painted. It returns
// whether the caret is visible in the current phase.
@(private)
caret_blink_paint :: proc(rt: ^Runtime, node: ^Node, rect: Rect) -> bool {
	state := &rt.caret_blink
	if state.node != node.id || state.rect != rect {
		state.node = node.id
		state.rect = rect
		state.hidden = false
		state.deadline_ns = 0
	}
	return !state.hidden || !caret_blink_node_blinks(rt, node)
}

// caret_blink_note_activity restarts the cycle with the caret visible. It is
// called for input that may not move the caret (a no-op edit, a press on the
// caret's own position), which painting alone would not notice.
@(private)
caret_blink_note_activity :: proc(rt: ^Runtime) {
	state := &rt.caret_blink
	state.deadline_ns = 0
	if !state.hidden { return }
	state.hidden = false
	if state.node != 0 { invalidate_interaction_paint(rt, state.node, "caret blink restarted") }
}

// caret_blink_next_deadline returns the timestamp of the next phase flip, or
// zero when no caret should blink. It arms the first deadline from now_ns, so
// a host can call it after any event without tracking resets itself.
caret_blink_next_deadline :: proc(rt: ^Runtime, now_ns: u64) -> u64 {
	if rt == nil || rt.caret_blink.node == 0 { return 0 }
	state := &rt.caret_blink
	node, found := rt.nodes[state.node]
	if !found || !caret_blink_node_blinks(rt, node) { return 0 }
	if state.deadline_ns == 0 {
		deadline := now_ns + caret_blink_half_period(rt)
		if deadline == 0 { deadline = 1 }
		state.deadline_ns = deadline
	}
	return state.deadline_ns
}

// caret_blink_advance flips a due phase and repaints the focused field. It
// returns true when the phase changed. A caret that stopped blinking while
// hidden is shown again here.
caret_blink_advance :: proc(rt: ^Runtime, now_ns: u64) -> bool {
	if rt == nil || rt.caret_blink.node == 0 { return false }
	state := &rt.caret_blink
	node, found := rt.nodes[state.node]
	if !found || !caret_blink_node_blinks(rt, node) {
		state.deadline_ns = 0
		if state.hidden {
			state.hidden = false
			if found { invalidate_interaction_paint(rt, state.node, "caret blink stopped") }
			return true
		}
		return false
	}
	if state.deadline_ns == 0 || now_ns < state.deadline_ns { return false }
	state.hidden = !state.hidden
	half := caret_blink_half_period(rt)
	next := state.deadline_ns + half
	if next <= now_ns { next = now_ns + half }
	state.deadline_ns = next
	invalidate_interaction_paint(rt, state.node, "caret blink phase")
	return true
}
