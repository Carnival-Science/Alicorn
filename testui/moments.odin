package testui

import "core:fmt"
import "core:math"
import "core:strings"
import "core:testing"
import "core:time"
import alicorn "alicorn:runtime"

// A moment is where everything is drawn right now: not where layout has put it, but
// where a transition shows it. Two moments of one window can be compared, so a test
// can say that a control stayed where it was while everything around it moved.

// PLACE_TOLERANCE is how far apart two places may be and still be the same one, in
// logical pixels. Motion ends within less.
PLACE_TOLERANCE :: f32(0.05)

FRAME :: time.Second/60

Moment_Part :: struct {
	node, parent: alicorn.Node_ID,
	// name is the key, or else the label or the source line. Empty for something
	// that is leaving: what it was called is known only from an earlier moment, see
	// moment_remember.
	name: string,
	// rect is the node as it is drawn, with everything that moves it. extent is all
	// that it and its contents draw.
	rect, extent: alicorn.Rect,
	opacity: f32,
	// leaving is still on screen and no longer described.
	leaving: bool,
	readable: bool,
	commands: []alicorn.Paint_Command,
}

Moment :: struct {
	time_ns, description: u64,
	parts: map[alicorn.Node_ID]Moment_Part,
	order: [dynamic]alicorn.Node_ID,
	focus: alicorn.Node_ID,
	// moving are the nodes that have not come to rest.
	moving: [dynamic]alicorn.Node_ID,
	work: Scheduled_Work,
}

moment_destroy :: proc(m: ^Moment) {
	for _, part in m.parts { delete(part.name); delete(part.commands) }
	delete(m.parts)
	delete(m.order)
	delete(m.moving)
	m^ = {}
}

// moment looks at the window. It runs nothing and lets no time pass. Destroy it with
// moment_destroy.
moment :: proc(handle: ^Test_Handle($T)) -> (m: Moment) {
	if handle == nil || handle.runtime == nil { return }
	rt := handle.runtime
	m = moment_of(rt)
	m.time_ns, m.description, m.work = handle.now_ns, handle.description_epoch, scheduled_work(handle)
	return
}

// moment_remember names what is leaving in m as it was called in an earlier moment.
moment_remember :: proc(m: ^Moment, earlier: Moment) {
	for id, &part in m.parts {
		if part.name != "" { continue }
		if before, ok := earlier.parts[id]; ok && before.name != "" { part.name = strings.clone(before.name) }
	}
}

@(private)
moment_of :: proc(rt: ^alicorn.Runtime) -> (m: Moment) {
	view, ok := alicorn.paint_display_list(rt)
	if !ok { return }
	scratch := context.temp_allocator
	m.parts = make(map[alicorn.Node_ID]Moment_Part)
	m.focus = alicorn.focused_node(rt)
	own := make(map[alicorn.Node_ID][dynamic]alicorn.Paint_Command, scratch)
	extents := make(map[alicorn.Node_ID]alicorn.Rect, scratch)
	for command in view.commands {
		owner := command.owner
		if exit := moment_exit(rt, owner); exit != nil { owner = exit.node }
		list, known := own[owner]
		if !known { list = make([dynamic]alicorn.Paint_Command, scratch) }
		append(&list, command)
		own[owner] = list
		if command.opacity <= 0 { continue }
		rect := command_rect(command)
		for id := owner; id != 0; {
			if have, some := extents[id]; some { extents[id] = rect_around(have, rect) } else { extents[id] = rect }
			node, live := rt.nodes[id]
			if !live { break }
			id = node.parent
		}
	}
	readable := make(map[alicorn.Node_ID]bool, scratch)
	snapshot := alicorn.semantic_snapshot_borrow(rt, scratch)
	for node in snapshot.nodes { if node.visual_node != 0 { readable[node.visual_node] = true } }

	Place :: struct { translation: [2]f32, opacity: f32 }
	places := make(map[alicorn.Node_ID]Place, scratch)
	overlay := alicorn.inspector_overlay_make(scratch)
	for row in alicorn.inspector_overlay_tree_rows(&overlay, rt, scratch) {
		node := rt.nodes[row.id]
		// Parents come first, so theirs is known.
		around, inside := places[node.parent]
		if !inside { around.opacity = 1 }
		values := alicorn.motion_composition_values(rt, row.id)
		place := Place{around.translation+values.translation, around.opacity*values.opacity}
		bounds := alicorn.layout_node_finalized_geometry(rt, row.id).bounds
		part := Moment_Part{node=row.id, parent=node.parent, extent=extents[row.id], readable=readable[row.id]}
		part.name = part_name(rt, node)
		if list := own[row.id]; len(list) > 0 {
			part.commands = make([]alicorn.Paint_Command, len(list))
			copy(part.commands, list[:])
			// What was drawn is the better witness.
			place = {list[0].translation, 0}
			for command in list {
				place.opacity = max(place.opacity, command.opacity)
				geometry, drawing := command.payload.(alicorn.Geometry_Paint)
				if drawing && geometry.stretch != {} && command.opacity > 0 {
					place.translation = command.translation
					bounds.w *= geometry.stretch.x
					bounds.h *= geometry.stretch.y
				}
			}
			places[row.id] = {around.translation+values.translation, around.opacity*values.opacity}
		} else {
			places[row.id] = place
		}
		part.opacity = place.opacity
		part.rect = {bounds.x+place.translation.x, bounds.y+place.translation.y, bounds.w, bounds.h}
		m.parts[row.id] = part
		append(&m.order, row.id)
	}
	if rt.motion_presence != nil {
		for exit in rt.motion_presence.exits {
			if _, live := m.parts[exit.node]; live { continue }
			part := Moment_Part{node=exit.node, parent=exit.parent, leaving=true, opacity=exit.presented_opacity*exit.base_opacity, extent=extents[exit.node]}
			part.rect = part.extent
			m.parts[exit.node] = part
			append(&m.order, exit.node)
			append(&m.moving, exit.node)
		}
	}
	for id in m.order {
		if owner, found := rt.motion_owners[id]; found {
			if owner.translation_active || owner.opacity_active || owner.surface_color_active || moment_style_active(owner) { append(&m.moving, id) }
		}
		if _, _, active, found := alicorn.motion_follow_state(rt, id); found && active { append(&m.moving, id) }
		if alicorn.canvas_moving(rt, id) || rt.canvas_followers[id].active { append(&m.moving, id) }
	}
	if rt.motion_travel != nil { for travel in rt.motion_travel.travels { append(&m.moving, travel.node) } }
	return
}

@(private="file")
moment_style_active :: proc(owner: alicorn.Motion_Retained_Owner) -> bool {
	return owner.style_transition != nil && alicorn.style_transition_activity(owner.style_transition^) > 0
}

@(private="file")
moment_exit :: proc(rt: ^alicorn.Runtime, owner: alicorn.Node_ID) -> ^alicorn.Motion_Exit {
	if rt.motion_presence == nil { return nil }
	resource := rt.motion_presence.resources[owner]
	return resource.exit if resource != nil else nil
}

@(private="file")
command_rect :: proc(command: alicorn.Paint_Command) -> alicorn.Rect {
	rect := command.bounds
	if geometry, ok := command.payload.(alicorn.Geometry_Paint); ok && geometry.stretch != {} { rect.w *= geometry.stretch.x; rect.h *= geometry.stretch.y }
	return {rect.x+command.translation.x, rect.y+command.translation.y, rect.w, rect.h}
}

@(private="file")
rect_around :: proc(a, b: alicorn.Rect) -> alicorn.Rect {
	left, top := min(a.x, b.x), min(a.y, b.y)
	return {left, top, max(a.x+a.w, b.x+b.w)-left, max(a.y+a.h, b.y+b.h)-top}
}

@(private="file")
part_name :: proc(rt: ^alicorn.Runtime, node: ^alicorn.Node) -> string {
	if key, ok := alicorn.node_identity_key(rt, node.id); ok {
		switch value in key {
		case alicorn.UI_Unkeyed:
		case string: if value != "" { return strings.clone(value) }
		case u64: return fmt.aprintf("%v %d", node.kind, value)
		case alicorn.UI_Key_Pair: return fmt.aprintf("%v %d,%d", node.kind, value.first, value.second)
		}
	}
	if node.label != "" { return fmt.aprintf("%v %q", node.kind, node.label) }
	file := node.site.file
	if at := strings.last_index_any(file, "/\\"); at >= 0 { file = file[at+1:] }
	return fmt.aprintf("%v at %s:%d", node.kind, file, node.site.line)
}

// moment_find is the part with that key, or that name as it is reported.
moment_find :: proc(m: Moment, name: string) -> (part: Moment_Part, matches: int) {
	for id in m.order {
		if m.parts[id].name != name { continue }
		if matches == 0 { part = m.parts[id] }
		matches += 1
	}
	return
}

@(private="file")
moment_named :: proc(id: alicorn.Node_ID, a, b: Moment) -> string {
	if part, ok := b.parts[id]; ok && part.name != "" { return part.name }
	if part, ok := a.parts[id]; ok && part.name != "" { return part.name }
	return "something that is leaving"
}

Change_Kind :: enum {
	Appeared,
	// It is no longer described and still on screen, fading or sliding away.
	Leaving,
	Gone,
	Moved,
	Resized,
	Faded,
	// Its own drawing is another one: text, colors or geometry, and not only a place.
	Repainted,
}

Change :: struct {
	node: alicorn.Node_ID,
	// name is borrowed from the two moments.
	name: string,
	kinds: bit_set[Change_Kind],
	by, size: [2]f32,
	opacity: f32,
	// inside is set when the same happened to what it is in, so it says nothing new.
	inside: bool,
}

// moment_compare lists what differs in b, in the order of the window. Two equal
// moments give an empty list. The list borrows names from both.
moment_compare :: proc(a, b: Moment, allocator := context.allocator) -> (changes: [dynamic]Change) {
	changes = make([dynamic]Change, allocator)
	found := make(map[alicorn.Node_ID]Change, context.temp_allocator)
	add :: proc(changes: ^[dynamic]Change, found: ^map[alicorn.Node_ID]Change, parent: alicorn.Node_ID, change: Change) {
		change := change
		if above, ok := found[parent]; ok {
			change.inside = above.kinds >= change.kinds && within(above.by, change.by) && (.Faded not_in change.kinds || abs(above.opacity-change.opacity) < 0.01) && change.kinds & {.Resized, .Repainted} == {}
			if above.kinds & {.Gone, .Leaving} != {} && .Gone in change.kinds { change.inside = true }
			if .Appeared in above.kinds && .Appeared in change.kinds { change.inside = true }
		}
		found[change.node] = change
		append(changes, change)
	}
	for id in b.order {
		now := b.parts[id]
		change := Change{node=id, name=moment_named(id, a, b), opacity=now.opacity, size={now.rect.w, now.rect.h}}
		before, known := a.parts[id]
		if !known {
			change.kinds = {.Leaving} if now.leaving else {.Appeared}
			add(&changes, &found, now.parent, change)
			continue
		}
		if now.leaving && !before.leaving { change.kinds += {.Leaving} }
		if before.leaving && !now.leaving { change.kinds += {.Appeared} }
		from, to := before.rect, now.rect
		if now.leaving || before.leaving { from, to = before.extent, now.extent }
		change.by = {to.x-from.x, to.y-from.y}
		if !within(change.by, {}) { change.kinds += {.Moved} }
		if now.leaving == before.leaving {
			if !within({to.w, to.h}, {from.w, from.h}) { change.kinds += {.Resized} }
			if !now.leaving && !same_paint(before, now) { change.kinds += {.Repainted} }
		}
		if abs(before.opacity-now.opacity) > 0.002 { change.kinds += {.Faded} }
		if change.kinds != {} { add(&changes, &found, now.parent, change) }
	}
	for id in a.order {
		if _, still := b.parts[id]; still { continue }
		add(&changes, &found, a.parts[id].parent, Change{node=id, name=moment_named(id, a, b), kinds={.Gone}})
	}
	return
}

@(private="file")
within :: proc(a, b: [2]f32) -> bool { return abs(a.x-b.x) <= PLACE_TOLERANCE && abs(a.y-b.y) <= PLACE_TOLERANCE }

@(private="file")
same_paint :: proc(a, b: Moment_Part) -> bool {
	if len(a.commands) != len(b.commands) {
		// A drawing that travels is there twice, and once out of sight.
		if len(a.commands) == 0 || len(b.commands) == 0 { return false }
		for command in a.commands { if _, ok := command.payload.(alicorn.Geometry_Paint); !ok { return false } }
		for command in b.commands { if _, ok := command.payload.(alicorn.Geometry_Paint); !ok { return false } }
		return a.commands[0].payload.(alicorn.Geometry_Paint).geometry == b.commands[0].payload.(alicorn.Geometry_Paint).geometry
	}
	for command, index in a.commands {
		other := b.commands[index]
		switch x in command.payload {
		case alicorn.Surface_Paint: if y, ok := other.payload.(alicorn.Surface_Paint); !ok || x != y { return false }
		case alicorn.Backdrop_Effect_Paint: if y, ok := other.payload.(alicorn.Backdrop_Effect_Paint); !ok || x != y { return false }
		case alicorn.Lighting_Group_Paint: if y, ok := other.payload.(alicorn.Lighting_Group_Paint); !ok || x != y { return false }
		case alicorn.Icon_Paint: if y, ok := other.payload.(alicorn.Icon_Paint); !ok || x != y { return false }
		case alicorn.Image_Paint: if y, ok := other.payload.(alicorn.Image_Paint); !ok || x != y { return false }
		case alicorn.Text_Paint: if y, ok := other.payload.(alicorn.Text_Paint); !ok || x.run != y.run || x.color != y.color || len(x.spans) != len(y.spans) { return false }
		case alicorn.Geometry_Paint: if y, ok := other.payload.(alicorn.Geometry_Paint); !ok || x.geometry != y.geometry { return false }
		}
	}
	return true
}

// change_text says it in words: "waveform-playhead: moved (41.2, 0.0), not redrawn".
change_text :: proc(change: Change, allocator := context.temp_allocator) -> string {
	sb := strings.builder_make(allocator)
	fmt.sbprintf(&sb, "%s: ", change.name)
	first := true
	say :: proc(sb: ^strings.Builder, first: ^bool, format: string, arguments: ..any) {
		if !first^ { strings.write_string(sb, ", ") }
		first^ = false
		fmt.sbprintf(sb, format, ..arguments)
	}
	if .Appeared in change.kinds { say(&sb, &first, "appeared") }
	if .Leaving in change.kinds { say(&sb, &first, "is leaving") }
	if .Gone in change.kinds { say(&sb, &first, "gone") }
	if .Moved in change.kinds { say(&sb, &first, "moved (%.1f, %.1f)", change.by.x, change.by.y) }
	if .Resized in change.kinds { say(&sb, &first, "now %.1f by %.1f", change.size.x, change.size.y) }
	if .Faded in change.kinds { say(&sb, &first, "opacity now %.2f", change.opacity) }
	if .Repainted in change.kinds {
		say(&sb, &first, "redrawn")
	} else if change.kinds != {} && change.kinds <= {.Moved, .Faded} {
		say(&sb, &first, "not redrawn")
	}
	if change.kinds == {} { say(&sb, &first, "unchanged") }
	return strings.to_string(sb)
}

// moment_step is the farthest that anything went between two moments: what the eye
// sees as a jump when no time passed. A side that stays where it is counts as
// staying, so something may grow. Something new or gone went nowhere.
moment_step :: proc(a, b: Moment) -> (name: string, distance: f32) {
	for id in b.order {
		before, known := a.parts[id]
		now := b.parts[id]
		if !known || before.opacity <= 0 || now.opacity <= 0 { continue }
		from, to := before.rect, now.rect
		if now.leaving || before.leaving { from, to = before.extent, now.extent }
		x := min(abs(to.x-from.x), abs(to.x+to.w-from.x-from.w))
		y := min(abs(to.y-from.y), abs(to.y+to.h-from.y-from.h))
		if d := math.sqrt(x*x+y*y); d > distance+PLACE_TOLERANCE { name, distance = moment_named(id, a, b), d }
	}
	return
}

// moment_ghosts lists what nobody sees and a person can still get to: the keyboard is
// in it, or a screen reader reads it. What is still on its way in or out is not listed
// until it is out of sight at rest.
moment_ghosts :: proc(m: Moment, allocator := context.temp_allocator) -> (problems: [dynamic]string) {
	problems = make([dynamic]string, allocator)
	for id in m.order {
		part := m.parts[id]
		if part.opacity > 0.01 && !part.leaving { continue }
		if !part.leaving {
			moves := false
			for at := id; at != 0 && !moves; at = m.parts[at].parent { for moving in m.moving { moves ||= moving == at } }
			if moves { continue }
		}
		if m.focus == id { append(&problems, fmt.aprintf("%s has the focus and cannot be seen", part.name, allocator=allocator)) }
		if part.readable { append(&problems, fmt.aprintf("%s can be read and cannot be seen", part.name, allocator=allocator)) }
	}
	return
}

// expect_still lets `during` pass, frame by frame, and fails when one of the named
// parts is drawn at another place or size, or fades. Give `since` a moment from before
// the click that starts the change, to include what happens at once.
expect_still :: proc(
	t: ^testing.T, handle: ^Test_Handle($T), names: ..string, during := time.Duration(0), since: ^Moment = nil, loc := #caller_location,
) -> bool {
	own: Moment
	defer moment_destroy(&own)
	from := since
	if from == nil { own = moment(handle); from = &own }
	for name in names {
		_, matches := moment_find(from^, name)
		if matches != 1 { testing.expectf(t, false, "%q names %d parts of the window, and it must be one", name, matches, loc=loc); return false }
	}
	started := handle.now_ns
	for {
		now := moment(handle)
		defer moment_destroy(&now)
		for name in names {
			before, _ := moment_find(from^, name)
			after, there := now.parts[before.node]
			ms := f64(now.time_ns-from.time_ns)/1e6
			if !there || after.leaving { testing.expectf(t, false, "%s: left after %.0f ms", name, ms, loc=loc); return false }
			by := [2]f32{after.rect.x-before.rect.x, after.rect.y-before.rect.y}
			size := [2]f32{after.rect.w, after.rect.h}
			if !within(by, {}) { testing.expectf(t, false, "%s: moved (%.1f, %.1f) after %.0f ms", name, by.x, by.y, ms, loc=loc); return false }
			if !within(size, {before.rect.w, before.rect.h}) { testing.expectf(t, false, "%s: went from %.1f by %.1f to %.1f by %.1f after %.0f ms", name, before.rect.w, before.rect.h, size.x, size.y, ms, loc=loc); return false }
			if abs(after.opacity-before.opacity) > 0.01 { testing.expectf(t, false, "%s: opacity went from %.2f to %.2f after %.0f ms", name, before.opacity, after.opacity, ms, loc=loc); return false }
		}
		passed := handle.now_ns-started
		if passed >= u64(during) { return true }
		if !frame_pass(t, handle, u64(during)-passed, loc) { return false }
	}
}

// expect_settled lets time pass until nothing moves, and fails when that takes longer
// than `within`, with the names of what still does. With idle=true the window must also
// wait for nothing else, such as a timer or a caret.
expect_settled :: proc(
	t: ^testing.T, handle: ^Test_Handle($T), within: time.Duration, idle := false, loc := #caller_location,
) -> bool {
	started := handle.now_ns
	for {
		passed := handle.now_ns-started
		if alicorn.motion_activity(handle.runtime).active_owners == 0 { break }
		if passed >= u64(within) {
			now := moment(handle)
			defer moment_destroy(&now)
			testing.expectf(t, false, "still moving after %v: %s", within, moment_moving_text(now), loc=loc)
			return false
		}
		if !frame_pass(t, handle, u64(within)-passed, loc) { return false }
	}
	work := scheduled_work(handle)
	if idle && work.kinds != {} { testing.expectf(t, false, "nothing moves, and the window still waits for %v, next in %.0f ms", work.kinds, f64(work.next_ns)/1e6, loc=loc); return false }
	return true
}

// expect_no_jump fails when something is drawn more than `limit` pixels away from where
// it was a frame before. Take `since` right before a change is turned round, to include
// that. With during=0 it looks only at that one step.
expect_no_jump :: proc(
	t: ^testing.T, handle: ^Test_Handle($T), limit: f32, during := time.Duration(0), since: ^Moment = nil, loc := #caller_location,
) -> bool {
	started := handle.now_ns
	before := moment(handle)
	defer moment_destroy(&before)
	if since != nil {
		if name, far := moment_step(since^, before); far > limit { testing.expectf(t, false, "%s: jumped %.1f px at once", name, far, loc=loc); return false }
	}
	for handle.now_ns-started < u64(during) {
		if !frame_pass(t, handle, u64(during)-(handle.now_ns-started), loc) { return false }
		now := moment(handle)
		moment_remember(&now, before)
		name, far := moment_step(before, now)
		if far > limit {
			testing.expectf(t, false, "%s: jumped %.1f px in one frame, after %.0f ms", name, far, f64(handle.now_ns-started)/1e6, loc=loc)
			moment_destroy(&now)
			return false
		}
		moment_destroy(&before)
		before = now
	}
	return true
}

// moment_moving_text names what has not come to rest.
moment_moving_text :: proc(m: Moment, allocator := context.temp_allocator) -> string {
	sb := strings.builder_make(allocator)
	for id, index in m.moving {
		if index == 8 { fmt.sbprintf(&sb, " and %d more", len(m.moving)-index); break }
		if index > 0 { strings.write_string(&sb, ", ") }
		name := m.parts[id].name
		strings.write_string(&sb, name if name != "" else "something that is leaving")
	}
	return strings.to_string(sb)
}

@(private="file")
frame_pass :: proc(t: ^testing.T, handle: ^Test_Handle($T), left_ns: u64, loc := #caller_location) -> bool {
	status := advance_time(handle, min(left_ns, u64(FRAME)))
	return testing.expectf(t, status == .Ok, "time could not pass: %v %s", status, last_turn_diagnostic(handle), loc=loc)
}
