package alicorn

// An application may read the focused node while it describes itself. The same
// frame can then move focus, because the control that had it is gone, hidden or
// disabled, or a menu opened. A later retained frame can move it too, as arrow
// keys do in a menu. The description was built from the old answer, so the
// Runtime asks for one more.
//
// focus() has always done this for focus that the application or the user
// moves. This covers the moves the Runtime makes itself, and only for an
// application that has read focus while describing.

// DESCRIBED_FOCUS_CORRECTION_LIMIT bounds corrections in a row. A description
// that moves the focus it reads never settles; it stops here, and the
// application stays idle until the next event.
DESCRIBED_FOCUS_CORRECTION_LIMIT :: 2

@(private)
Described_Focus :: struct {
	// node had focus when the last description began.
	node:        Node_ID,
	// read stays set: a reused region may hold an answer from long ago.
	read:        bool,
	// corrections counts those made since a frame last ended with focus where
	// the description saw it.
	corrections: int,
}

@(private)
described_focus_begin :: proc(rt: ^Runtime) {
	rt.described_focus.node = rt.focused
}

@(private)
described_focus_note :: proc(rt: ^Runtime) {
	if rt.frame_open { rt.described_focus.read = true }
}

// described_focus_settle runs when a frame has finished with its final focus.
@(private)
described_focus_settle :: proc(rt: ^Runtime) {
	state := &rt.described_focus
	if !state.read { return }
	if state.node == rt.focused {
		state.corrections = 0
		return
	}
	// A description is already on its way, so it will see the new focus.
	if rt.invalidated { return }
	if state.corrections >= DESCRIBED_FOCUS_CORRECTION_LIMIT {
		// Report one failure to settle, not one for every later frame.
		state.node = rt.focused
		state.corrections = 0
		rt.stats.described_focus_limit_hits += 1
		record_trace(rt, .Invalidation, 0, "describing the focused node keeps moving focus; left as described")
		return
	}
	state.corrections += 1
	rt.stats.described_focus_corrections += 1
	invalidate_window(rt, "focus moved after it was described")
}
