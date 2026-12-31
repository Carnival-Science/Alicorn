package testui

import "core:fmt"
import "core:testing"
import "core:time"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

@(private="file")
MARKS :: 1000

@(private="file")
App :: struct {
	options: ui.Canvas_Area_Options,
	selected: map[ui.Canvas_Target_ID]bool,
	live: int, // what is inside while the area is drawn
	told, pressed, released, dragged, canceled: int,
	canvas: alicorn.Node_ID,
}

// Forty across and twenty-five down, 20 apart, from 10, 10.
@(private="file")
mark_at :: proc(i: int) -> [2]f32 { return {f32(10+i%40*20), f32(10+i/40*20)} }

@(private="file")
describe :: proc(app: ^App, ctx: ^ui.UI) {
	if c := ui.canvas(ctx, "marks", width=800, height=500); c.open {
		app.canvas = c.node
		_ = ui.canvas_targets(&c, {label="Marks", area=app.options})
		for event in ui.canvas_event_next(&c) {
			#partial switch event.kind {
			case .Press: app.pressed += 1
			case .Release: app.released += 1
			case .Drag: app.dragged += 1
			case .Cancel: app.canceled += 1; app.live = 0
			case .Area:
				inside := ui.canvas_area_targets(&c)
				if !event.done { app.told += 1; app.live = len(inside); continue }
				if event.operation == .Replace { clear(&app.selected) }
				for id in inside { if event.operation == .Remove { delete_key(&app.selected, id) } else { app.selected[id] = true } }
				app.live = 0
			}
		}
		for i in 0..<MARKS {
			at := mark_at(i)
			point := ui.Canvas_Point{at.x/800, at.y/500}
			id := ui.Canvas_Target_ID(i+1)
			ui.circle(&c, point, 4, {0.9, 0.5, 0.1, 1} if app.selected[id] else {0.4, 0.4, 0.4, 1})
			ui.canvas_target(&c, id, point, 5, "Mark")
		}
	}
}

@(private="file")
start :: proc(t: ^testing.T, h: ^Test_Handle(App), app: ^App) -> bool {
	status: Status
	h^, status = open(app, describe, width=800, height=500)
	return testing.expect_value(t, status, Status.Ok)
}

@(test)
test_a_rectangle_selects_without_describing :: proc(t: ^testing.T) {
	app := App{options={shape=.Rectangle}}
	defer delete(app.selected)
	h: Test_Handle(App)
	if !start(t, &h, &app) { return }
	defer close(&h)

	// From the ground between marks around three across and two down.
	testing.expect_value(t, drag_through(&h, {{0, 0}, {20, 20}}, release=false), Status.Ok)
	before := h.description_epoch
	testing.expect_value(t, alicorn.canvas_area_active(h.runtime), app.canvas)
	for x in 21..=60 { testing.expect_value(t, step(&h, Input{kind=.Pointer, pointer={kind=.Move, x=f32(x), y=40}}), Status.Ok) }
	testing.expect_value(t, h.description_epoch, before)
	testing.expect_value(t, step(&h, Input{kind=.Pointer, pointer={kind=.Up, x=60, y=40, button=alicorn.POINTER_BUTTON_PRIMARY}}), Status.Ok)
	testing.expect_value(t, len(app.selected), 6)
	testing.expect(t, app.selected[1] && app.selected[3] && app.selected[43] && !app.selected[4])
	testing.expect_value(t, alicorn.canvas_area_active(h.runtime), alicorn.Node_ID(0))

	// Shift adds, Ctrl takes away, and a new one replaces.
	testing.expect_value(t, drag_through(&h, {{100, 0}, {120, 20}}, {shift=true}), Status.Ok)
	testing.expect_value(t, len(app.selected), 7)
	testing.expect_value(t, drag_through(&h, {{0, 0}, {20, 40}}, {control=true}), Status.Ok)
	testing.expect_value(t, len(app.selected), 5)
	testing.expect_value(t, drag_through(&h, {{100, 100}, {80, 80}}), Status.Ok)
	testing.expect(t, len(app.selected) == 1 && app.selected[mark_id(4, 4)], "drawn up and to the left")
	testing.expect_value(t, app.pressed+app.released+app.dragged, 0)

	// Beyond the edge it goes on, and takes what can be seen.
	testing.expect_value(t, drag_through(&h, {{780, 480}, {900, 700}}), Status.Ok)
	testing.expect(t, len(app.selected) == 1 && app.selected[1000])
	// A target is still a target, and the ground can still be clicked.
	testing.expect_value(t, drag_through(&h, {{10, 10}, {90, 90}}), Status.Ok)
	testing.expect_value(t, app.dragged, 1)
	testing.expect_value(t, len(app.selected), 1)
	testing.expect_value(t, click_at(&h, 20, 20), Status.Ok)
	testing.expect(t, app.pressed == 2 && app.released == 2 && len(app.selected) == 1)
}

@(private="file")
mark_id :: proc(column, row: int) -> ui.Canvas_Target_ID { return ui.Canvas_Target_ID(row*40+column+1) }

@(test)
test_an_outline_selects_what_is_inside :: proc(t: ^testing.T) {
	app := App{options={shape=.Outline, live=true}}
	defer delete(app.selected)
	h: Test_Handle(App)
	if !start(t, &h, &app) { return }
	defer close(&h)

	// An L: down the first column, and along the third row to the fourth.
	corners := [][2]f32{{0, 0}, {20, 0}, {20, 40}, {80, 40}, {80, 60}, {0, 60}}
	testing.expect_value(t, drag_through(&h, corners, release=false), Status.Ok)
	testing.expect_value(t, app.live, 6)
	testing.expect_value(t, len(app.selected), 0)
	told, described := app.told, h.description_epoch
	testing.expect_value(t, step(&h, Input{kind=.Pointer, pointer={kind=.Move, x=0, y=63}}), Status.Ok)
	testing.expect(t, app.told == told && h.description_epoch == described, "nothing else is inside")
	testing.expect_value(t, step(&h, Input{kind=.Pointer, pointer={kind=.Up, x=0, y=63, button=alicorn.POINTER_BUTTON_PRIMARY}}), Status.Ok)
	testing.expect_value(t, len(app.selected), 6)
	testing.expect(t, app.selected[mark_id(0, 0)] && app.selected[mark_id(0, 2)] && app.selected[mark_id(3, 2)] && !app.selected[mark_id(1, 1)])

	// Escape leaves what was selected.
	testing.expect_value(t, drag_through(&h, {{200, 200}, {300, 200}, {300, 300}}, release=false), Status.Ok)
	testing.expect(t, app.live > 0)
	testing.expect_value(t, press_key(&h, .Escape), Status.Ok)
	testing.expect_value(t, app.canceled, 1)
	testing.expect_value(t, alicorn.canvas_area_active(h.runtime), alicorn.Node_ID(0))
	testing.expect_value(t, step(&h, Input{kind=.Pointer, pointer={kind=.Up, x=300, y=300, button=alicorn.POINTER_BUTTON_PRIMARY}}), Status.Ok)
	testing.expect_value(t, len(app.selected), 6)
}

@(test)
test_an_area_with_a_modifier_leaves_the_drag :: proc(t: ^testing.T) {
	app := App{options={shape=.Rectangle, with_modifier=true}}
	defer delete(app.selected)
	h: Test_Handle(App)
	if !start(t, &h, &app) { return }
	defer close(&h)

	testing.expect_value(t, drag_through(&h, {{0, 0}, {40, 40}}), Status.Ok)
	testing.expect(t, app.dragged == 1 && len(app.selected) == 0)
	testing.expect_value(t, drag_through(&h, {{10, 10}, {40, 40}}, {shift=true}), Status.Ok)
	testing.expect_value(t, len(app.selected), 4)
	app.pressed, app.released = 0, 0
	testing.expect_value(t, drag_through(&h, {{10, 10}}, {shift=true}), Status.Ok)
	testing.expect(t, app.pressed == 1 && app.released == 1, "a click with Shift is a click")

	// Without a pointer: by a distance from one of them.
	near := alicorn.canvas_targets_within(h.runtime, app.canvas, mark_id(5, 5), 21)
	testing.expect_value(t, len(near), 5)
	testing.expect_value(t, len(alicorn.canvas_targets_within(h.runtime, app.canvas, mark_id(0, 0), 21)), 3)
}

// The measurement of #345: what a movement costs among a thousand marks.
@(test)
test_an_area_among_a_thousand_marks_is_quick :: proc(t: ^testing.T) {
	for shape in ([?]ui.Canvas_Area_Shape{.Rectangle, .Outline}) {
		for live in ([?]bool{false, true}) {
			app := App{options={shape=shape, live=live}}
			defer delete(app.selected)
			h: Test_Handle(App)
			if !start(t, &h, &app) { return }
			defer close(&h)
			testing.expect_value(t, drag_through(&h, {{0, 0}, {20, 0}}, release=false), Status.Ok)
			before := h.description_epoch
			took: time.Duration
			for i in 0..<200 {
				at := [2]f32{20+f32(min(i, 100))*7, f32(max(i-100, 0))*4}
				began := time.tick_now()
				testing.expect_value(t, step(&h, Input{kind=.Pointer, pointer={kind=.Move, x=at.x, y=at.y}}), Status.Ok)
				took += time.tick_since(began)
			}
			fmt.printfln("canvas area: %v live=%v: %v for each of 200 movements, %d descriptions, %d vertices", shape, live, took/200, h.description_epoch-before, alicorn.canvas_area_vertices(h.runtime))
			if !live { testing.expect_value(t, h.description_epoch, before) }
		}
	}
}
