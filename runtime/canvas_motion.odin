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
//
// A part can also come to be seen, once or again and again. That changes the
// size and color of what is drawn, so the drawing is built anew for each frame of it.

Canvas_Part_ID :: distinct u64 // 0 is none

// Canvas_Part_Look is how a part is shown, beside how it was drawn. Scale is about
// the place of the part, and offset is in logical units.
Canvas_Part_Look :: struct {
	opacity, scale: f32,
	offset: [2]f32,
}

// Canvas_Part_Show is how a part comes to be seen when it is new in its canvas (#354,
// experimental): nothing for delay, then from one look to the other over duration,
// fast at first and slower toward the end. It rests at `to`. With `every` it does so
// again at that interval. Times are milliseconds; a duration of 0 shows it at once.
Canvas_Part_Show :: struct {
	from, to: Canvas_Part_Look,
	delay, duration, every: f32,
}

@(private)
CANVAS_LOOK_PLAIN :: Canvas_Part_Look{opacity=1, scale=1}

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
	show: Canvas_Part_Show,
	showing: bool, // not at rest yet
	shown_since: Motion_Time,
	look: Canvas_Part_Look, // now
}

@(private)
Drawing_Motion :: struct {
	active: bool,
	start: Motion_Time,
	omega: f64,
	reach, rush: f32, // the largest offset and speed of any part
	now: [2]f32, // of offset and of speed, how much remains
	// Some part is showing. The drawing is built anew for each frame of that.
	showing: bool,
}

@(private)
Canvas_Follower :: struct {
	canvas: Node_ID,
	part: Canvas_Part_ID,
	offset: [2]f32,
	opacity: f32,
	active, declared: bool,
}

// canvas_part_declare says where a part is that something is drawn under later.
canvas_part_declare :: proc(ui: ^UI, id: Canvas_Part_ID, at: GPU_Surface_Point, moves := true, with := Canvas_Part_ID(0), show := Canvas_Part_Show{}) -> bool {
	return drawing_part(ui, id, at, moves, with, show) != 0
}

@(private="file")
drawing_part :: proc(ui: ^UI, id: Canvas_Part_ID, at: GPU_Surface_Point, moves: bool, with: Canvas_Part_ID, show: Canvas_Part_Show) -> i32 {
	if ui == nil || ui.runtime == nil || !ui.runtime.drawing_recorder.open || id == 0 { return 0 }
	r := &ui.runtime.drawing_recorder
	if index, found := r.part_index[id]; found { return index }
	place := drawing_place(r, at)
	if !drawing_position_valid(place) { return 0 }
	show := show
	if !canvas_part_show_valid(show) { show = {}; append_diagnostic(ui.runtime, "a canvas part was given a show with a time or look that is no number, or below zero. It is shown at once.") }
	append(&r.parts, Drawing_Part{id=id, at=place, moves=moves, with=r.part_index[with] if with != 0 else 0, show=show})
	index := i32(len(r.parts)-r.pending[len(r.pending)-1].first_part)
	r.part_index[id] = index
	return index
}

// canvas_part_push makes what is drawn, and the targets that are described, until
// canvas_part_pop a part. at is its place; the first one said in a description counts.
canvas_part_push :: proc(ui: ^UI, id: Canvas_Part_ID, at: GPU_Surface_Point, moves := true, show := Canvas_Part_Show{}) {
	if ui == nil || ui.runtime == nil || !ui.runtime.drawing_recorder.open { return }
	index := drawing_part(ui, id, at, moves, 0, show)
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
	follower, known := rt.canvas_followers[node]
	if !known { follower.opacity = 1 }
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

// canvas_moving is whether parts of a canvas are on their way or being shown.
canvas_moving :: proc(rt: ^Runtime, canvas: Node_ID) -> bool {
	if rt == nil { return false }
	drawing, found := rt.gpu_surface_drawings[canvas]
	return found && (drawing.motion.active || drawing.motion.showing)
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

@(private="file")
canvas_part_show_valid :: proc(show: Canvas_Part_Show) -> bool {
	for v in ([?]f32{show.delay, show.duration, show.every, show.from.opacity, show.from.scale, show.to.opacity, show.to.scale}) {
		if !gpu_surface_geometry_scalar_valid(v) || v < 0 { return false }
	}
	for v in ([?]f32{show.from.offset.x, show.from.offset.y, show.to.offset.x, show.to.offset.y}) {
		if !gpu_surface_geometry_scalar_valid(v) { return false }
	}
	return true
}

// drawing_part_look_at is the look at a time, and whether another one follows.
@(private="file")
drawing_part_look_at :: proc(p: ^Drawing_Part, at: Motion_Time) -> (look: Canvas_Part_Look, more: bool) {
	if p.show.duration <= 0 { return CANVAS_LOOK_PLAIN, false }
	if !p.showing { return p.show.to, false }
	t := f64(i64(at)-i64(p.shown_since))/1e6-f64(p.show.delay)
	if t < 0 { return {scale=1}, true } // not there yet
	if p.show.every > 0 { t = math.mod(t, f64(max(p.show.every, p.show.duration))) }
	left := 1-f32(min(1, t/f64(p.show.duration)))
	left = left*left*left
	a, b := p.show.from, p.show.to
	look = {b.opacity+(a.opacity-b.opacity)*left, b.scale+(a.scale-b.scale)*left, b.offset+(a.offset-b.offset)*left}
	return look, p.show.every > 0 || t < f64(p.show.duration)
}

@(private="file")
drawing_looks_at :: proc(drawing: ^GPU_Surface_Drawing, at: Motion_Time) {
	drawing.motion.showing = false
	for &p in drawing.parts {
		p.look, p.showing = drawing_part_look_at(&p, at)
		drawing.motion.showing ||= p.showing
	}
}

// drawing_part_shown gives a part that is described again, or for the first time, what
// it shows. One that is there already is not shown again.
@(private="file")
drawing_part_shown :: proc(p, before, other: ^Drawing_Part, beside: ^Drawing_Part, now: Motion_Time, still: bool) {
	p.showing, p.shown_since = false, now
	if before == nil {
		p.showing = p.show.duration > 0 && !still
		if p.show.duration > 0 || still { return }
		// Without its own it comes as what it is drawn over or beside.
		if other != nil && other.showing {
			p.show, p.showing, p.shown_since = other.show, true, other.shown_since
		} else if beside != nil && beside.showing {
			p.show, p.showing, p.shown_since = beside.show, true, beside.shown_since
			p.show.from.scale, p.show.to.scale = 1, 1
		}
		return
	}
	next := p.show
	p.show, p.showing, p.shown_since = before.show, before.showing && !still, before.shown_since
	if next.every > 0 {
		if !still && !(before.showing && before.show.every > 0) { p.show, p.showing, p.shown_since = next, true, now }
	} else if before.show.every > 0 {
		// It is not to repeat any more. What has begun is finished, at the pace that is
		// given now.
		p.show.every, p.showing = 0, false
		t := f64(i64(now)-i64(before.shown_since))/1e6-f64(before.show.delay)
		long := f64(before.show.duration)
		if t < 0 || !before.showing || still { return }
		t = math.mod(t, max(f64(before.show.every), long))
		if t >= long { return }
		p.showing = true
		if next.duration > 0 { p.show.duration = next.duration }
		p.shown_since = Motion_Time(i64(now)-i64((f64(before.show.delay)+t/long*f64(p.show.duration))*1e6))
	}
}

@(private="file")
drawing_is_still :: proc(rt: ^Runtime, node: ^Node) -> bool {
	return style_root_accessibility_observation_get(rt).preferences.reduce_motion || node.style_environment.accessibility.reduce_motion
}

@(private)
drawing_parts_equal :: proc(a, b: []Drawing_Part) -> bool {
	if len(a) != len(b) { return false }
	for p, i in a { if p.id != b[i].id || p.at != b[i].at || p.show.every != b[i].show.every { return false } }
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
	still := entry.cut || !rt.motion_clock_initialized || !motion_theme_policy_valid(policy) || drawing_is_still(rt, node)
	other := rt.gpu_surface_drawings[entry.parts_with] if entry.parts_with != 0 else nil
	// In a canvas of another size everything is somewhere else, and nothing moved.
	own := drawing.resolved && drawing.width == size.x && drawing.height == size.y
	next := Drawing_Motion{start=rt.motion_time, omega=policy.translation.omega}
	for &p, i in parts {
		p.offset, p.speed = {}, {}
		before, over: ^Drawing_Part
		if known := drawing.part_index[p.id]; known != 0 { before = &drawing.parts[known-1] }
		if other != nil { if known := other.part_index[p.id]; known != 0 { over = &other.parts[known-1] } }
		drawing_part_shown(&p, before, over, &parts[p.with-1] if p.with != 0 else nil, rt.motion_time, still)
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
	drawing_looks_at(drawing, rt.motion_time)
	drawing.resolved = false
	if next.active || drawing.motion.showing { motion_request_presentation(rt, "the parts of a canvas moved") }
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
		opacity := f32(1)
		if drawing, found := rt.gpu_surface_drawings[follower.canvas]; found {
			if index := drawing.part_index[follower.part]; index != 0 {
				look := drawing.parts[index-1].look
				offset += look.offset
				opacity = look.opacity
				moving ||= drawing.parts[index-1].showing
			}
		}
		if offset == follower.offset && moving == follower.active && opacity == follower.opacity { continue }
		follower.offset, follower.active, follower.opacity = offset, moving, opacity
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
		if !drawing.motion.active && !drawing.motion.showing { continue }
		if drawing.motion.active {
			drawing_motion_at(&drawing.motion, at)
			if drawing.linked { drawing.resolved = false }
		}
		if drawing.motion.showing {
			if node, found := rt.nodes[id]; found && drawing_is_still(rt, node) { for &p in drawing.parts { p.showing = false } }
			drawing_looks_at(drawing, at)
			drawing.resolved = false
		}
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
		if !drawing.motion.active && !drawing.motion.showing { continue }
		result.active_owners += 1
		result.active_properties += 1
	}
}
