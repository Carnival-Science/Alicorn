package testui

// A tab dragged out of a titlebar strip detaches into a secondary window,
// closes back into the tab bar, and cancels without detaching on Escape. This
// is the shared Scratchpad floating-window lifecycle driven through testui.

import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

@(private="file") TAB_DETACH_TYPE :: alicorn.Drag_Type(0x54414244)
@(private="file") TAB_DETACH_A :: alicorn.Semantic_ID{namespace=0x54414244, value=1}
@(private="file") TAB_DETACH_B :: alicorn.Semantic_ID{namespace=0x54414244, value=2}

@(private="file")
Tab_Detach_Child :: struct {
	owner: ^Tab_Detach_App,
}

@(private="file")
Tab_Detach_App :: struct {
	floating_doc:   string,
	child:          Tab_Detach_Child,
	primary_rt:     ^alicorn.Runtime,
	starts:         int,
	cancels:        int,
	detaches:       int,
	drops:          int,
	last_phase:     alicorn.Drag_Presentation_State,
	last_has_point: bool,
}

@(private="file")
tab_detach_doc_for :: proc(source: alicorn.Semantic_ID) -> string {
	if source == TAB_DETACH_A { return "a" }
	if source == TAB_DETACH_B { return "b" }
	return ""
}

@(private="file")
tab_detach_render :: proc(app: ^Tab_Detach_App, ctx: ^ui.UI) {
	if !ui.column(ctx, padding=0, gap=0) { return }
	items := [2]ui.Tab_Bar_Item{
		{key=ui.key_string("tab-a"), label="a.txt", selected=app.floating_doc != "a", closable=true, semantic_id=TAB_DETACH_A},
		{key=ui.key_string("tab-b"), label="b.txt", selected=app.floating_doc == "a", closable=true, semantic_id=TAB_DETACH_B},
	}
	visible: [2]ui.Tab_Bar_Item
	count := 0
	for item in items {
		if (item.semantic_id == TAB_DETACH_A && app.floating_doc == "a") ||
		   (item.semantic_id == TAB_DETACH_B && app.floating_doc == "b") { continue }
		visible[count] = item
		count += 1
	}
	options := alicorn.DEFAULT_TAB_BAR_OPTIONS
	options.drag_type = TAB_DETACH_TYPE
	options.drag_tracking = alicorn.DRAG_TRACKING_HORIZONTAL_MAGNETIC
	_ = ui.tab_bar(ctx, ui.key_string("tab-detach-bar"), visible[:count], options)
	ui.text(ctx, "Primary body")
}

@(private="file")
tab_detach_child_program :: proc() -> ui.Program(Tab_Detach_Child) {
	return ui.Program(Tab_Detach_Child){
		render=proc(child: ^Tab_Detach_Child, ctx: ^ui.UI) {
			if !ui.column(ctx, padding=8, gap=6) { return }
			ui.text(ctx, "Floating document")
			if ui.button(ctx, "Return to tabs", key="return-to-tabs") { ui.close_window(ctx) }
		},
		on_stop=proc(child: ^Tab_Detach_Child) {
			app := child.owner
			if app == nil { return }
			app.floating_doc = ""
			if app.primary_rt != nil {
				alicorn.invalidate_root(app.primary_rt, "floating document returned to tabs")
			}
		},
	}
}

@(private="file")
tab_detach_start :: proc(app: ^Tab_Detach_App, window: ui.Application_Context) {
	app.primary_rt = cast(^alicorn.Runtime)window
	app.child.owner = app
}

@(private="file")
tab_detach_on_drag :: proc(app: ^Tab_Detach_App, window: ui.Application_Context, event: alicorn.Drag_Event) {
	app.last_phase = event.presentation_state
	app.last_has_point = event.has_pointer_position
	switch event.kind {
	case .Started: app.starts += 1
	case .Dropped: app.drops += 1
	case .Target_Changed:
	case .Cancelled:
		if event.has_pointer_position && event.presentation_state == .Detached && app.floating_doc == "" {
			doc := tab_detach_doc_for(event.source)
			if doc != "" && ui.open_window(
				window, &app.child, tab_detach_child_program(),
				title="Floating document", width=320, height=200,
			) {
				app.floating_doc = doc
				app.detaches += 1
				alicorn.invalidate_root(cast(^alicorn.Runtime)window, "tab detached")
				return
			}
		}
		app.cancels += 1
	}
}

@(private="file")
tab_detach_pointer :: proc(h: ^Test_Handle(Tab_Detach_App), kind: alicorn.Pointer_Kind, x, y: f32) -> Status {
	return step(h, Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
		kind=kind, x=x, y=y, button=alicorn.POINTER_BUTTON_PRIMARY,
	}})
}

@(private="file")
tab_detach_center :: proc(t: ^testing.T, h: ^Test_Handle(Tab_Detach_App), name: string, report := true) -> (x, y: f32, ok: bool) {
	result := find(h, Query{role=.Tab, name=name, match_role=true, match_name=true})
	defer destroy_find_result(&result)
	if result.match != .Unique || !result.element.has_bounds || result.element.visual_node == 0 {
		if report {
			testing.expectf(t, false, "tab %q should have one realized semantic node with bounds", name)
		}
		return 0, 0, false
	}
	b := result.element.bounds
	return b.x+b.w*0.5, b.y+b.h*0.5, true
}

@(private="file")
tab_detach_has_tab :: proc(h: ^Test_Handle(Tab_Detach_App), name: string) -> bool {
	result := find(h, Query{role=.Tab, name=name, match_role=true, match_name=true})
	defer destroy_find_result(&result)
	return result.match == .Unique && result.element.has_bounds && result.element.visual_node != 0
}

@(private="file")
tab_detach_open :: proc(t: ^testing.T, app: ^Tab_Detach_App) -> (Test_Handle(Tab_Detach_App), bool) {
	h, status := open(app, ui.Program(Tab_Detach_App){
		render=tab_detach_render,
		on_start=tab_detach_start,
		on_drag=tab_detach_on_drag,
	}, width=480, height=260, check_stale=false)
	if !testing.expect_value(t, status, Status.Ok) { return h, false }
	return h, true
}

@(test)
test_tab_detach_cancel_reattach_and_drop_share_the_host_lifecycle :: proc(t: ^testing.T) {
	app: Tab_Detach_App
	h, ok := tab_detach_open(t, &app)
	if !ok { return }
	defer close(&h)

	// Escape cancels a detached drag without opening a window. The terminal
	// event carries no pointer position, so it cannot be mistaken for release.
	ax, ay, a_ok := tab_detach_center(t, &h, "a.txt")
	if !a_ok { return }
	testing.expect_value(t, tab_detach_pointer(&h, .Down, ax, ay), Status.Ok)
	testing.expect_value(t, tab_detach_pointer(&h, .Move, ax, ay+70), Status.Ok)
	if !testing.expect(t, alicorn.drag_is_active(h.runtime), "the pointer should start a live drag") { return }
	testing.expect_value(t, press_key(&h, .Escape), Status.Ok)
	testing.expect(t, app.cancels == 1 && app.detaches == 0 && !app.last_has_point,
		"Escape cancels with has_pointer_position=false and opens no window")
	testing.expect(t, secondary_window(&h) == nil && !alicorn.drag_is_active(h.runtime),
		"Escape leaves no floating window or active drag")
	testing.expect_value(t, tab_detach_pointer(&h, .Move, ax, ay+80), Status.Ok)
	testing.expect_value(t, tab_detach_pointer(&h, .Up, ax, ay+80), Status.Ok)
	testing.expect(t, app.detaches == 0 && secondary_window(&h) == nil,
		"motion and release after Escape cannot detach the tab")
	testing.expect(t, expect_text(&h, "Primary body").ok && tab_detach_has_tab(&h, "a.txt"))

	// Releasing a tab inside the strip is an ordinary drop/reorder, not detach.
	bx, by, b_ok := tab_detach_center(t, &h, "b.txt")
	if !b_ok { return }
	testing.expect_value(t, tab_detach_pointer(&h, .Down, ax, ay), Status.Ok)
	testing.expect_value(t, tab_detach_pointer(&h, .Move, bx, by), Status.Ok)
	testing.expect_value(t, tab_detach_pointer(&h, .Up, bx, by), Status.Ok)
	testing.expect(t, app.drops == 1 && app.detaches == 0 && secondary_window(&h) == nil,
		"a release over another tab should remain a tab-strip drop")

	// Dragging out and releasing detaches into the secondary window.
	ax, ay, a_ok = tab_detach_center(t, &h, "a.txt")
	if !a_ok { return }
	testing.expect_value(t, tab_detach_pointer(&h, .Down, ax, ay), Status.Ok)
	testing.expect_value(t, tab_detach_pointer(&h, .Move, ax, ay+70), Status.Ok)
	testing.expect(t, app.last_phase == .Detached, "the magnetic preview should be detached before release")
	testing.expect_value(t, tab_detach_pointer(&h, .Up, ax, ay+70), Status.Ok)
	notes := secondary_window(&h)
	if !testing.expect(t, notes != nil && app.detaches == 1 && app.floating_doc == "a",
		"a detached release should open the floating document window") { return }
	testing.expect(t, expect_text(notes, "Floating document").ok,
		"the detached window should describe its own document")
	testing.expect(t, !tab_detach_has_tab(&h, "a.txt") && tab_detach_has_tab(&h, "b.txt"),
		"the detached document should leave the primary tab strip")

	// Closing the floating window returns the document to the tab bar.
	testing.expect_value(t, click(notes, "Return to tabs"), Status.Ok)
	testing.expect(t, closed(notes) && secondary_window(&h) == nil && app.floating_doc == "",
		"closing the floating window should release the secondary slot")
	testing.expect(t, tab_detach_has_tab(&h, "a.txt") && tab_detach_has_tab(&h, "b.txt"),
		"the returned document should reappear in the primary tab strip")
}
