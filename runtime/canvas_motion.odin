package alicorn

import "core:math"

// Parts of a canvas (#340, experimental) go from one place to another. The
// application draws each under a number of its own, always where it belongs. When
// the same part is described somewhere else, Alicorn shows it on its way from where
// it was seen, without another description.
//
// Every part keeps how far it still had to go when the canvas was last described,
// and how fast it went. Both shrink by the same two factors for the whole canvas, so
// a renderer is given the drawing once and two numbers for each frame. A part that
// gets a third place goes on from where it is, as fast as it is.
//
// What is described is where parts end. The stale check, the keyboard and assistive
// technology go by that. The pointer goes by what it sees.

Canvas_Part_ID :: distinct u64 // 0 is none

// Nearer than this, in logical units, every part is where it belongs.
CANVAS_MOTION_TOLERANCE :: f32(0.05)

@(private)
Drawing_Part :: struct {
	id: Canvas_Part_ID,
	at: GPU_Surface_Drawing_Position,
	// What was left to go when it was described, and the speed there, a second.
	offset, speed: [2]f32,
	// A place it did not move to but was put at, such as under a hand that pans.
	moves: bool,
	with: i32, // the part it is new beside, 1-based, or 0
}

@(private)
Drawing_Motion :: struct {
	active: bool,
	start: Motion_Time,
	omega: f64,
	reach, rush: f32, // the largest offset and speed of any part
	now: [2]f32, // of offset and of speed, how much remains
}

@(private)
Canvas_Follower :: struct {
	canvas: Node_ID,
	part: Canvas_Part_ID,
	offset: [2]f32,
	active, declared: bool,
}

// canvas_part_declare says where a part is that something is drawn under later.
canvas_part_declare :: proc(ui: ^UI, id: Canvas_Part_ID, at: GPU_Surface_Point, moves := true, with := Canvas_Part_ID(0)) -> bool {
	return drawing_part(ui, id, at, moves, with) != 0
}

@(private="file")
drawing_part :: proc(ui: ^UI, id: Canvas_Part_ID, at: GPU_Surface_Point, moves: bool, with: Canvas_Part_ID) -> i32 {
	if ui == nil || ui.runtime == nil || !ui.runtime.drawing_recorder.open || id == 0 { return 0 }
	r := &ui.runtime.drawing_recorder
	if index, found := r.part_index[id]; found { return index }
	place := drawing_place(r, at)
	if !drawing_position_valid(place) { return 0 }
	append(&r.parts, Drawing_Part{id=id, at=place, moves=moves, with=r.part_index[with] if with != 0 else 0})
	index := i32(len(r.parts)-r.pending[len(r.pending)-1].first_part)
	r.part_index[id] = index
	return index
}

// canvas_part_push makes what is drawn, and the targets that are described, until
// canvas_part_pop a part. at is its place; the first one said in a description counts.
canvas_part_push :: proc(ui: ^UI, id: Canvas_Part_ID, at: GPU_Surface_Point, moves := true) {
	if ui == nil || ui.runtime == nil || !ui.runtime.drawing_recorder.open { return }
	index := drawing_part(ui, id, at, moves, 0)
	append(&ui.runtime.drawing_recorder.open_parts, [2]i32{index, index})
}

// canvas_part_between_push lets lines and gradients begin with one part and end with
// another. Both were described before in this canvas; 0 is the ground.
canvas_part_between_push :: proc(ui: ^UI, from, to: Canvas_Part_ID) {
	if ui == nil || ui.runtime == nil || !ui.runtime.drawing_recorder.open { return }
	r := &ui.runtime.drawing_recorder
	ends: [2]i32
	for id, i in ([2]Canvas_Part_ID{from, to}) {
		if id == 0 { continue }
		index, found := r.part_index[id]
		if !found { append_diagnostic(ui.runtime, "a canvas line was described between parts that are not in the canvas.\nSuggestion: say where both are with ui.canvas_part first.") }
		ends[i] = index
	}
	append(&r.open_parts, ends)
}

canvas_part_pop :: proc(ui: ^UI) {
	if ui == nil || ui.runtime == nil || !ui.runtime.drawing_recorder.open { return }
	r := &ui.runtime.drawing_recorder
	if len(r.open_parts) == 0 { append_diagnostic(ui.runtime, "a canvas part was popped without a matching push."); return }
	pop(&r.open_parts)
}

// canvas_parts_with lets a canvas over another one show its parts where that one
// shows them, also those that it did not have before. That one is described first.
canvas_parts_with :: proc(ui: ^UI, other: Node_ID) {
	if ui == nil || ui.runtime == nil || !ui.runtime.drawing_recorder.open { return }
	r := &ui.runtime.drawing_recorder
	r.pending[len(r.pending)-1].parts_with = other
}

// canvas_part_follow_declare paints a node as far from its place as a part is from
// its own, so that a name stays with its mark. Declare it each time the node is described.
canvas_part_follow_declare :: proc(rt: ^Runtime, node, canvas: Node_ID, part: Canvas_Part_ID) -> bool {
	if rt == nil || !rt.frame_open || node == 0 || canvas == 0 || part == 0 { return false }
	if _, described := rt.seen[node]; !described { return false }
	follower := rt.canvas_followers[node]
	follower.canvas, follower.part, follower.declared = canvas, part, true
	rt.canvas_followers[node] = follower
	return true
}

// canvas_part_offset is how far from its place a part is shown, and whether it is on
// its way.
canvas_part_offset :: proc(rt: ^Runtime, canvas: Node_ID, part: Canvas_Part_ID) -> (offset: [2]f32, moving: bool) {
	if rt == nil { return }
	drawing, found := rt.gpu_surface_drawings[canvas]
	if !found || !drawing.motion.active { return }
	index, known := drawing.part_index[part]
	if !known { return }
	return drawing_part_shift(drawing, index), true
}

// canvas_moving is whether parts of a canvas are on their way.
canvas_moving :: proc(rt: ^Runtime, canvas: Node_ID) -> bool {
	if rt == nil { return false }
	drawing, found := rt.gpu_surface_drawings[canvas]
	return found && drawing.motion.active
}

@(private)
drawing_part_shift :: proc(drawing: ^GPU_Surface_Drawing, index: i32) -> [2]f32 {
	if index == 0 || !drawing.motion.active || int(index) > len(drawing.parts) { return {} }
	p := &drawing.parts[index-1]
	return p.offset*drawing.motion.now[0]+p.speed*drawing.motion.now[1]
}

@(private="file")
drawing_part_speed :: proc(drawing: ^GPU_Surface_Drawing, index: i32, at: Motion_Time) -> [2]f32 {
	if index == 0 || !drawing.motion.active { return {} }
	p := &drawing.parts[index-1]
	t := f64(i64(at)-i64(drawing.motion.start))/MOTION_NS_PER_SECOND
	w := drawing.motion.omega
	decay := math.exp(-w*t)
	return p.offset*f32(-w*w*t*decay)+p.speed*f32((1-w*t)*decay)
}

// drawing_motion_at is the same spring as the rest of motion, critically damped.
@(private="file")
drawing_motion_at :: proc(m: ^Drawing_Motion, at: Motion_Time) {
	t := max(0, f64(i64(at)-i64(m.start))/MOTION_NS_PER_SECOND)
	decay := math.exp(-m.omega*t)
	m.now = {f32((1+m.omega*t)*decay), f32(t*decay)}
	// Only on the way down: a fast part first gets farther away.
	if t*m.omega > 1 && m.reach*m.now[0]+m.rush*m.now[1] < CANVAS_MOTION_TOLERANCE { m.active, m.now = false, {} }
}

@(private)
drawing_parts_equal :: proc(a, b: []Drawing_Part) -> bool {
	if len(a) != len(b) { return false }
	for p, i in a { if p.id != b[i].id || p.at != b[i].at { return false } }
	return true
}

// gpu_surface_drawings_note_cuts keeps which canvases are cut, before presence
// forgets it.
@(private)
gpu_surface_drawings_note_cuts :: proc(rt: ^Runtime) {
	if len(rt.motion_cuts) == 0 { return }
	for &entry in rt.drawing_recorder.pending {
		if node, found := rt.nodes[entry.node]; found { entry.cut = motion_is_cut(rt, node.parent) || motion_is_cut(rt, entry.node) }
	}
}

// drawing_parts_commit gives a canvas its new parts, each with the way from where it
// is seen now. It runs before the drawing's size changes to the new one.
@(private)
drawing_parts_commit :: proc(rt: ^Runtime, node: ^Node, drawing: ^GPU_Surface_Drawing, parts: []Drawing_Part, entry: GPU_Surface_Pending_Drawing) {
	size := [2]f32{node.bounds.w, node.bounds.h}
	policy := style_theme_motion_policy(rt, node.style_environment.theme)
	still := entry.cut || !rt.motion_clock_initialized || !motion_theme_policy_valid(policy) ||
		style_root_accessibility_observation_get(rt).preferences.reduce_motion || node.style_environment.accessibility.reduce_motion
	other := rt.gpu_surface_drawings[entry.parts_with] if entry.parts_with != 0 else nil
	// In a canvas of another size everything is somewhere else, and nothing moved.
	own := drawing.resolved && drawing.width == size.x && drawing.height == size.y
	next := Drawing_Motion{start=rt.motion_time, omega=policy.translation.omega}
	for &p, i in parts {
		p.offset, p.speed = {}, {}
		if still { continue }
		index: i32
		if other != nil {
			if index = other.part_index[p.id]; index != 0 {
				p.offset, p.speed = drawing_part_shift(other, index), drawing_part_speed(other, index, rt.motion_time)
			}
		}
		if index == 0 && own {
			index = i32(i+1) if i < len(drawing.parts) && drawing.parts[i].id == p.id else drawing.part_index[p.id]
			if index != 0 {
				before := &drawing.parts[index-1]
				p.offset, p.speed = drawing_part_shift(drawing, index), drawing_part_speed(drawing, index, rt.motion_time)
				if p.moves { p.offset += target_place(before.at, size)-target_place(p.at, size) }
			}
		}
		if index == 0 && p.with != 0 { p.offset, p.speed = parts[p.with-1].offset, parts[p.with-1].speed }
		next.reach = max(next.reach, abs(p.offset.x)+abs(p.offset.y))
		next.rush = max(next.rush, abs(p.speed.x)+abs(p.speed.y))
	}
	next.active = next.reach > CANVAS_MOTION_TOLERANCE
	if next.active { next.now = {1, 0} }
	drawing.motion = next
	clear(&drawing.parts)
	append(&drawing.parts, ..parts)
	if len(drawing.part_index) > 0 { clear(&drawing.part_index) }
	for p, i in parts { drawing.part_index[p.id] = i32(i+1) }
	drawing.resolved = false
	if next.active { motion_request_presentation(rt, "the parts of a canvas moved") }
}

// canvas_followers_sync places what follows a part, after canvases were committed,
// laid out anew or sampled.
@(private)
canvas_followers_sync :: proc(rt: ^Runtime, commit: bool) -> (changed: bool) {
	if len(rt.canvas_followers) == 0 { return }
	gone: [16]Node_ID
	count := 0
	for id, &follower in rt.canvas_followers {
		if commit {
			if _, described := rt.seen[id]; described {
				if !follower.declared && count < len(gone) { gone[count] = id; count += 1 }
				follower.declared = false
			}
		}
		offset, moving := canvas_part_offset(rt, follower.canvas, follower.part)
		if offset == follower.offset && moving == follower.active { continue }
		follower.offset, follower.active = offset, moving
		motion_queue_composition(rt, id)
		presentation_output_mark_node_dirty(rt, id)
		changed = true
	}
	for id in gone[:count] {
		motion_queue_composition(rt, id)
		delete_key(&rt.canvas_followers, id)
	}
	return
}

@(private)
canvas_motion_tick :: proc(rt: ^Runtime, at: Motion_Time, result: ^Motion_Tick_Result) {
	changed := false
	for id, drawing in rt.gpu_surface_drawings {
		if !drawing.motion.active { continue }
		drawing_motion_at(&drawing.motion, at)
		if drawing.linked { drawing.resolved = false }
		presentation_output_mark_node_dirty(rt, id)
		result.changed_owners += 1
		changed = true
	}
	if !changed { return }
	canvas_followers_sync(rt, commit=false)
	rt.surface_frame_pending = true
	motion_request_presentation(rt, "the parts of a canvas were sampled")
	activity: Motion_Activity
	canvas_motion_activity(rt, &activity)
	result.active_owners += activity.active_owners
	result.active_properties += activity.active_properties
}

@(private)
canvas_motion_activity :: proc(rt: ^Runtime, result: ^Motion_Activity) {
	for _, drawing in rt.gpu_surface_drawings {
		if !drawing.motion.active { continue }
		result.active_owners += 1
		result.active_properties += 1
	}
}
