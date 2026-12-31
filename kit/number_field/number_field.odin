package number_field

// Number Field is a number that is dragged, stepped or typed (#173).
//
// A press and a drag to the side changes it, with Shift ten times finer and with
// Ctrl in coarse steps. A double press, Return or Space opens it for typing, where
// a person may give a unit or a small sum. Escape takes back a drag or an entry.
//
// The application owns the value, its unit and what it means. State holds only what
// is going on: a drag, or the text being typed. It keeps nothing after that.
//
// number_field is the stock control. begin/end is the same behaviour with the
// caller's own drawing between them.

import "core:fmt"
import "core:math"
import "core:strings"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// A press that moves less than this is not a drag.
DRAG_THRESHOLD :: f32(3)
FINE :: 0.1
COARSE :: 10

Options :: struct {
	minimum, maximum: f64,
	// What an arrow key adds, and what a drag stops at. Zero is a hundredth of the
	// range.
	step: f64,
	// How much a drag of one logical unit adds. Zero crosses the range in 200.
	per_unit: f64,
	decimals: int,
	// Whole numbers only, also with Shift and when typed.
	integer: bool,
	// Shown after the number, and understood after one that is typed.
	unit: string,
	// Other units that are understood, with their worth in `unit`.
	units: []Unit,
	// Text for the value, for what a number and unit do not say. It must live until
	// the description ends, as ui text does.
	format: proc(value: f64, options: Options) -> string,
	disabled: bool,
}

Event_Kind :: enum {
	None,
	// The value changed and the gesture goes on.
	Changed,
	// A gesture, a key step or an entry is over. `before` is the value it began
	// from, so this is one step to undo.
	Committed,
	// It was taken back: value is what it was before.
	Cancelled,
}

Event :: struct {
	kind: Event_Kind,
	value, before: f64,
}

State :: struct {
	pressed, dragging: bool,
	last_x, start_x: f32,
	before, raw: f64, // of the drag; raw is not yet at a step

	editing: bool,
	closing: bool, // the entry is taken, and gone in the next description
	invalid: Parse_Status, // why the entry was not taken
	buffer:  ui.Text_Buffer,
	entry, owner: alicorn.Node_ID,
	entered: bool, // the entry has had the keyboard
	focus: enum { None, Entry, Owner },
	focus_registered: bool,
}

// Field is what begin found. Draw `text` where `drawing` is set; the entry draws
// itself.
Field :: struct {
	using event: Event,
	node:     alicorn.Node_ID,
	text:     string,
	fraction: f32, // of the range
	drawing, dragging, focused, editing: bool,
	invalid:  Parse_Status,
}

// destroy frees the text of an entry that is still open.
destroy :: proc(state: ^State) {
	if state == nil { return }
	entry_close(state)
	state^ = {}
}

options_valid :: proc(options: Options) -> bool {
	for value in ([?]f64{options.minimum, options.maximum, options.step, options.per_unit}) {
		if math.is_nan(value) || math.is_inf(value) || abs(value) > 1e15 { return false }
	}
	return options.maximum > options.minimum && options.step >= 0 && options.per_unit >= 0
}

// format_value is the number with its unit: "-3.0 dB".
format_value :: proc(value: f64, options: Options) -> string {
	if options.format != nil { return options.format(value, options) }
	number := format_number(value, options)
	if len(options.unit) == 0 { return number }
	return fmt.tprintf("%s%s%s", number, "" if options.unit == "%" else " ", options.unit)
}

@(private)
format_number :: proc(value: f64, options: Options) -> string {
	decimals := 0 if options.integer else clamp(options.decimals, 0, 9)
	text := fmt.tprintf("%.*f", decimals, value)
	// A little below zero is zero.
	if strings.has_prefix(text, "-") && strings.trim_left(text, "-0.") == "" { return text[1:] }
	return text
}

// step_of is what an arrow key adds.
step_of :: proc(options: Options) -> f64 {
	step := options.step if options.step > 0 else (options.maximum-options.minimum)/100
	return max(1, math.round(step)) if options.integer else step
}

// settle puts a value in the range, on a whole number of steps where there is one.
settle :: proc(value: f64, options: Options, step: f64) -> f64 {
	if value <= options.minimum { return options.minimum }
	if value >= options.maximum { return options.maximum }
	result := value
	if step > 0 {
		// 0.1 has no exact value, and a tenth of a step must not show as 0.30000000004.
		result = math.round(value/step)*step
		result = math.round(result*1e9)/1e9
	}
	if options.integer { result = math.round(result) }
	return clamp(result, options.minimum, options.maximum)
}

// modified_step is step_of with Shift for fine and Ctrl for coarse.
modified_step :: proc(options: Options, modifiers: alicorn.Input_Modifiers) -> f64 {
	step := step_of(options)
	if modifiers.shift { step = max(1, step*FINE) if options.integer else step*FINE }
	if modifiers.control { step *= COARSE }
	return step
}

@(private)
KEYS :: alicorn.Interaction_Key_Set{.Left, .Right, .Up, .Down, .Page_Up, .Page_Down, .Home, .End}

// begin describes the field and applies what was done to it. Pair it with end. The
// caller stores field.value whenever field.kind is not None.
begin :: proc(
	ctx: ^ui.UI, state: ^State, label: string, value: f64, options: Options,
	key: ui.UI_Key = alicorn.UI_Unkeyed{}, width: f32 = 88, height: f32 = 24, loc := #caller_location,
) -> (field: Field) {
	field.value, field.before = value, value
	if ctx == nil || state == nil || !options_valid(options) || math.is_nan(value) || math.is_inf(value) { return }
	outer := alicorn.container_begin(ctx, .Container, key=key, style=ui.layout_style(.Row, width=width, height=height), loc=loc)
	if outer == 0 { return }
	if options.disabled { entry_close(state); state.pressed, state.dragging = false, false }
	if state.closing { entry_close(state) }
	if state.editing {
		entry_describe(ctx, state, outer, label, options, &field, width, height)
		// Escape has closed it already, and what follows shows the number again.
		if state.editing { field.editing = true; return }
	}
	field.node, field.drawing = outer, true

	owner, activated := alicorn.button_begin(ctx, label, key="value", presentation=.Custom,
		style=ui.layout_style(.Row, width=width, height=height, align=.Center, justify=.Center),
		state=alicorn.Button_State{disabled=options.disabled})
	field.node, state.owner = owner, owner
	if owner == 0 { return }
	if !options.disabled {
		keys := KEYS
		// Escape is the application's while there is nothing to take back.
		if state.pressed { keys += {.Escape} }
		_ = ui.interaction_scope(ctx, owner, rawptr(state), {keys=keys, pointers={.Primary_Down}, semantic_actions={.Increment, .Decrement, .Set_Value}})
		opened := owner_input(ctx, state, owner, options, &field) || activated
		if opened { entry_open(state, field.value, options) }
	}
	field.dragging = state.dragging
	field.focused = alicorn.focused_node(ctx.runtime) == owner && ctx.runtime.focus_visible
	field.fraction = f32(clamp((field.value-options.minimum)/(options.maximum-options.minimum), 0, 1))
	field.text = format_value(field.value, options)
	// After the input, so that what is read out is what is shown.
	_ = alicorn.semantic_description(ctx, .Slider, label, description="Press Return to type a value.", value=field.text,
		states={.Disabled} if options.disabled else {}, actions={} if options.disabled else {.Focus, .Press})
	_ = alicorn.semantic_numeric_range(ctx, field.value, options.minimum, options.maximum, step_of(options))
	if state.focus == .Owner { focus_register(ctx, state) }
	return
}

end :: proc(ctx: ^ui.UI, field: Field) {
	if field.drawing && field.node != 0 { alicorn.button_end(ctx) }
	if field.drawing || field.editing { alicorn.container_end(ctx) }
}

// number_field is the stock look: the number over a bar that shows where it is in
// its range.
number_field :: proc(
	ctx: ^ui.UI, state: ^State, label: string, value: ^f64, options: Options,
	key: ui.UI_Key = alicorn.UI_Unkeyed{}, width: f32 = 88, height: f32 = 24, loc := #caller_location,
) -> Event {
	if value == nil { return {} }
	field := begin(ctx, state, label, value^, options, key, width, height, loc)
	defer end(ctx, field)
	if field.kind != .None { value^ = field.value }
	if !field.drawing { return field.event }
	shape := alicorn.Surface_Shape{kind=.Rounded_Rectangle, corner_radius=4}
	well := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Subtle_Surface), key="well", shape=shape,
		style=ui.layout_style(.Row, width=width, height=height, clip=true),
		stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Border), width=1}, stroke_placement=.Inside)
	if well != 0 {
		tint := alicorn.style_color(ctx, .Accent)
		tint.a = 0.35 if field.dragging else 0.2
		_ = ui.box(ctx, key="bar", width=field.fraction*width, height=height, fill=tint)
		alicorn.surface_end(ctx)
		_ = alicorn.position_child(ctx, well, alicorn.positioned(0, 0))
	}
	_ = ui.text(ctx, field.text, key="number", decorative=true,
		color=alicorn.style_color(ctx, .Muted_Text if options.disabled else .Text))
	focus := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Focus), key="focus", shape=shape,
		style=ui.layout_style(width=width, height=height), fill=alicorn.Color{},
		stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Focus), width=2}, stroke_placement=.Inside)
	if focus != 0 {
		alicorn.surface_end(ctx)
		_ = alicorn.position_child(ctx, focus, alicorn.positioned(0, 0))
		_ = alicorn.visual_part_attach(ctx, focus, field.node, alicorn.visual_part_core(.Focus_Indicator), .Owner_Focus_Visible)
	}
	return field.event
}

@(private)
owner_input :: proc(ctx: ^ui.UI, state: ^State, owner: alicorn.Node_ID, options: Options, field: ^Field) -> (open: bool) {
	put :: proc(field: ^Field, kind: Event_Kind, value, before: f64) {
		// One turn may carry several events: the undo step goes back to the first.
		field.event = {kind, value, before if field.kind != .Committed else field.before}
	}
	stepped :: proc(field: ^Field, options: Options, value, step: f64) {
		next := settle(value, options, step)
		if next != field.value { put(field, .Committed, next, field.value) }
	}
	for {
		event := ui.interaction_event_next(ctx, owner) or_break
		switch event.kind {
		case .Key:
			step := modified_step(options, event.modifiers)
			#partial switch event.key {
			case .Right, .Up: if !state.pressed { stepped(field, options, field.value+step, step) }
			case .Left, .Down: if !state.pressed { stepped(field, options, field.value-step, step) }
			case .Page_Up: if !state.pressed { stepped(field, options, field.value+step*COARSE, step) }
			case .Page_Down: if !state.pressed { stepped(field, options, field.value-step*COARSE, step) }
			case .Home: if !state.pressed { stepped(field, options, options.minimum, 0) }
			case .End: if !state.pressed { stepped(field, options, options.maximum, 0) }
			case .Escape:
				if state.pressed {
					_ = ui.pointer_capture_release(ctx, owner)
					if state.dragging { put(field, .Cancelled, state.before, state.before) }
					state.pressed, state.dragging = false, false
				}
			}
		case .Pointer:
			x := event.pointer.x
			#partial switch event.pointer.kind {
			case .Down:
				_ = alicorn.focus(ctx.runtime, owner)
				if event.pointer.click_count >= 2 { state.pressed, state.dragging, open = false, false, true; continue }
				if ui.pointer_capture_begin(ctx, owner) {
					state.pressed, state.dragging = true, false
					state.start_x, state.last_x, state.before, state.raw = x, x, field.value, field.value
				}
			case .Move:
				if !state.pressed { continue }
				if !state.dragging {
					if abs(x-state.start_x) < DRAG_THRESHOLD { continue }
					// It starts from here, not with a jump of the threshold.
					state.dragging, state.last_x = true, x
				}
				per_unit := options.per_unit if options.per_unit > 0 else (options.maximum-options.minimum)/200
				if event.pointer.modifiers.shift { per_unit *= FINE }
				// Added up move by move, so that Shift changes how fast it goes and not
				// where it is.
				state.raw = clamp(state.raw+f64(x-state.last_x)*per_unit, options.minimum, options.maximum)
				state.last_x = x
				next := settle(state.raw, options, modified_step(options, event.pointer.modifiers))
				if next != field.value { put(field, .Changed, next, state.before) }
			case .Up:
				if state.dragging { put(field, .Committed, field.value, state.before) }
				state.pressed, state.dragging = false, false
			case .Cancel:
				if state.dragging { put(field, .Cancelled, state.before, state.before) }
				state.pressed, state.dragging = false, false
			}
		}
	}
	for {
		request := ui.interaction_semantic_action_next(ctx, owner) or_break
		step := step_of(options)
		#partial switch request.action {
		case .Increment: stepped(field, options, field.value+step, step)
		case .Decrement: stepped(field, options, field.value-step, step)
		case .Set_Value: stepped(field, options, request.numeric_value, 0)
		}
	}
	return
}

@(private)
entry_open :: proc(state: ^State, value: f64, options: Options) {
	entry_close(state)
	// The number alone is what most people type over; the unit is understood anyway.
	buffer, ok := ui.text_buffer(format_number(value, options))
	if !ok { return }
	state.buffer = buffer
	state.editing, state.entered, state.invalid = true, false, .Ok
	state.focus = .Entry
}

@(private)
entry_close :: proc(state: ^State) {
	if state.editing { ui.text_buffer_destroy(&state.buffer) }
	state.editing, state.closing, state.entered, state.entry, state.invalid = false, false, false, 0, .Ok
}

@(private)
entry_describe :: proc(ctx: ^ui.UI, state: ^State, outer: alicorn.Node_ID, label: string, options: Options, field: ^Field, width, height: f32) {
	_ = ui.interaction_scope(ctx, outer, rawptr(state), {keys={.Escape}, text_preempt_keys={.Escape}})
	cancelled := false
	for {
		event := ui.interaction_event_next(ctx, outer) or_break
		if event.kind == .Key && event.key == .Escape { cancelled = true }
	}
	if cancelled {
		field.event = {.Cancelled, field.value, field.value}
		entry_close(state)
		state.focus = .Owner
		return
	}
	response := ui.text_field(ctx, label, &state.buffer, key="entry", width=width, height=height, label_visible=false)
	state.entry = response.node
	if response.changed { state.invalid = .Ok }
	focused := response.node != 0 && alicorn.focused_node(ctx.runtime) == response.node
	left := state.entered && !focused && state.focus == .None
	state.entered ||= focused
	if response.submitted || left {
		value, status := entry_parse(state.buffer.text, options)
		if status == .Ok {
			before := field.value
			field.event = {.Committed, value, before}
		} else if left {
			// It cannot ask again when the person has gone on to something else.
			field.event = {.Cancelled, field.value, field.value}
		}
		state.invalid = status
	}
	field.invalid = state.invalid
	if field.invalid != .Ok { _ = alicorn.semantic_augment(ctx, description=parse_explanation(field.invalid), states_add={.Invalid}) }
	if field.kind != .None {
		// The entry is described already, and its text with it.
		state.closing = true
		if response.submitted { state.focus = .Owner } else { ui.invalidate(ctx, "a number was entered by leaving its field") }
	}
	if state.focus == .Entry { focus_register(ctx, state) }
}

@(private)
entry_parse :: proc(text: string, options: Options) -> (value: f64, status: Parse_Status) {
	units := make([dynamic]Unit, 0, len(options.units)+1, context.temp_allocator)
	if len(options.unit) > 0 { append(&units, Unit{options.unit, 1}) }
	append(&units, ..options.units)
	value = parse(text, units[:]) or_return
	// What is typed is taken exactly, not at a step.
	return settle(value, options, 0), .Ok
}

parse_explanation :: proc(status: Parse_Status) -> string {
	switch status {
	case .Ok, .Empty: return "Type a number."
	case .Too_Long: return "That is too long for a number."
	case .Syntax: return "That is not a number or a sum."
	case .Unknown_Unit: return "That unit is not known here."
	case .Not_Finite: return "That sum has no value."
	}
	return ""
}

@(private)
focus_register :: proc(ctx: ^ui.UI, state: ^State) {
	if state.focus_registered { return }
	state.focus_registered = ui.after_frame(ctx, rawptr(state), proc(data: rawptr, rt: ^alicorn.Runtime) {
		state := cast(^State)data
		state.focus_registered = false
		switch state.focus {
		case .None:
		case .Entry:
			if state.entry == 0 { return }
			_ = alicorn.focus(rt, state.entry)
			_ = alicorn.set_text_selection(rt, state.entry, 0, len(state.buffer.text))
		case .Owner:
			_ = alicorn.focus(rt, state.owner)
		}
		state.focus = .None
	})
}
