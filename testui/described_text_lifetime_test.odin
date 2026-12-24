package testui

import "base:runtime"
import "core:fmt"
import "core:mem"
import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// A handler may free text the open description was given (#323). The allocator
// below overwrites freed bytes with '#' and keeps them mapped, so a later read
// is visible in the retained tree. AddressSanitizer does not report these reads.
@(private="file")
overwriting_allocator :: proc() -> mem.Allocator {
	return mem.Allocator{overwriting_allocator_proc, nil}
}

@(private="file")
overwriting_allocator_proc :: proc(
	data: rawptr, mode: mem.Allocator_Mode, size, alignment: int,
	old: rawptr, old_size: int, loc := #caller_location,
) -> ([]byte, mem.Allocator_Error) {
	backing := context.temp_allocator
	#partial switch mode {
	case .Alloc, .Alloc_Non_Zeroed:
		return backing.procedure(backing.data, mode, size, alignment, old, old_size, loc)
	case .Free:
		if old != nil { mem.set(old, '#', old_size) }
		return nil, nil
	}
	return nil, .Mode_Not_Implemented
}

@(private="file")
Row :: struct { id: int, title: string }

@(private="file")
Shape :: enum { Loop, Return, Result_Used_Later, Form, Field_Shown_Twice }

@(private="file")
App :: struct {
	shape:    Shape,
	rows:     [3]Row,
	count:    int,
	field:    ui.Text_Buffer,
	submits:  int,
	freed_text_read: string,
}

@(private="file")
delete_row :: proc(app: ^App, id: int) {
	for index in 0..<app.count {
		if app.rows[index].id != id { continue }
		delete(app.rows[index].title, overwriting_allocator())
		for next in index+1..<app.count { app.rows[next-1] = app.rows[next] }
		app.count -= 1
		return
	}
}

@(private="file")
render :: proc(app: ^App, ctx: ^ui.UI) {
	_ = ui.after_frame(ctx, app, look_for_freed_text)
	if ui.column(ctx) {
		switch app.shape {
		case .Loop, .Return:
			for index := 0; index < app.count; index += 1 {
				row := app.rows[index]
				if ui.key_scope(ctx, row.title) {
					if ui.button(ctx, row.title) {
						delete_row(app, row.id)
						if app.shape == .Return { return }
					}
				}
			}
		case .Result_Used_Later:
			clicked := ui.button(ctx, "Delete")
			if app.count == 3 {
				title := app.rows[1].title
				if ui.key_scope(ctx, title) {
					ui.text(ctx, title)
					_ = alicorn.semantic_description(ctx, .Status, title, description=title, value=title)
					_ = alicorn.tooltip(ctx, title)
				}
			}
			if clicked { delete_row(app, 2) }
		case .Form:
			field := ui.text_field(ctx, "New item", &app.field)
			if field.submitted {
				app.submits += 1
				_ = ui.text_buffer_set(&app.field, "")
			}
		case .Field_Shown_Twice:
			ui.text(ctx, app.field.text)
			_ = ui.text_field(ctx, "Name", &app.field)
		}
	}
}

// Runs after every description, including the first of a corrected pair.
@(private="file")
look_for_freed_text :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)state
	if len(app.freed_text_read) > 0 { return }
	for _, node in rt.nodes {
		for value in ([]string{node.label, node.text, node.key, node.tooltip_text, node.identity_key}) {
			if strings.contains(value, "##") { app.freed_text_read = fmt.tprintf("%v %q", node.kind, value) }
		}
	}
	snapshot := alicorn.semantic_snapshot(rt, context.temp_allocator)
	for node in snapshot.nodes {
		for value in ([]string{node.label, node.description, node.value}) {
			if strings.contains(value, "##") { app.freed_text_read = fmt.tprintf("semantic %v %q", node.role, value) }
		}
	}
}

@(private="file")
check_shape :: proc(t: ^testing.T, shape: Shape, policy: alicorn.Interaction_Update_Policy, loc := #caller_location) {
	app := App{shape=shape, count=3}
	for &row, index in app.rows {
		row = Row{index+1, strings.clone(fmt.tprintf("document %d", index+1), overwriting_allocator())}
	}
	app.field, _ = ui.text_buffer("typed text", overwriting_allocator())
	// Under .Explicit the screen is stale until the test refreshes it.
	h, status := open_host(&app, render, interaction_update_policy=policy, check_stale=policy != .Explicit)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok, loc=loc) { return }

	name := "document 2"
	role := alicorn.Semantic_Role.Button
	switch shape {
	case .Loop, .Return:
	case .Result_Used_Later: name = "Delete"
	case .Form: name, role = "New item", .Text_Field
	case .Field_Shown_Twice: name, role = "Name", .Text_Field
	}
	target := find(&h, Query{role=role, name=name, match_role=true, match_name=true})
	defer destroy_find_result(&target)
	testing.expect_value(t, click(&h, &target.element), Status.Ok, loc=loc)
	#partial switch shape {
	case .Form:
		testing.expect_value(t, step(&h, Input{kind=.Key, key=.Return}), Status.Ok, loc=loc)
		if policy == .Explicit { testing.expect_value(t, refresh(&h), Status.Ok, loc=loc) }
		testing.expect_value(t, app.submits, 1, loc=loc)
		testing.expect_value(t, app.field.text, "", loc=loc)
	case .Field_Shown_Twice:
		testing.expect_value(t, step(&h, Input{kind=.Text_Commit, text="!"}), Status.Ok, loc=loc)
		if policy == .Explicit { testing.expect_value(t, refresh(&h), Status.Ok, loc=loc) }
		testing.expect(t, strings.contains(app.field.text, "!"), "the edit was adopted", loc=loc)
	case:
		testing.expect_value(t, app.count, 2, loc=loc)
	}
	testing.expectf(t, len(app.freed_text_read) == 0, "%v under %v: Alicorn read freed text: %s",
		shape, policy, app.freed_text_read, loc=loc)
}

@(test)
test_handler_may_free_text_described_before_it :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	for policy in alicorn.Interaction_Update_Policy {
		for shape in Shape { check_shape(t, shape, policy) }
	}
}

// Copying is paid only by a description that delivered input.
@(test)
test_descriptions_without_input_copy_no_text :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := App{shape=.Loop, count=3}
	for &row, index in app.rows { row = Row{index+1, strings.clone(fmt.tprintf("document %d", index+1), overwriting_allocator())} }
	h, status := open(&app, render)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }
	testing.expect_value(t, refresh(&h), Status.Ok)
	testing.expect_value(t, h.runtime.stats.described_strings_copied, 0)

	target := find(&h, Query{role=.Button, name="document 2", match_role=true, match_name=true})
	defer destroy_find_result(&target)
	testing.expect_value(t, click(&h, &target.element), Status.Ok)
	copied := h.runtime.stats.described_strings_copied
	testing.expect(t, copied > 0, "the description that delivered the click owns its text")
	testing.expect_value(t, refresh(&h), Status.Ok)
	testing.expect_value(t, h.runtime.stats.described_strings_copied, copied)
}
