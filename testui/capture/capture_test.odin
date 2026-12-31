#+build !js
package capture

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import "alicorn:testui"
import ui "alicorn:ui"

// -define:CAPTURE_TEST_DIR=<directory> keeps the images and trees these tests
// write, as CI does.
CAPTURE_TEST_DIR :: #config(CAPTURE_TEST_DIR, "")

LIST_KEY :: "files"
LIST :: alicorn.Rect{20, 20, 200, 120}

OUTLINE :: ui.Color{0.4, 0.7, 1, 1}
ROW :: ui.Color{0.2, 0.25, 0.3, 1}

@(private="file")
Files :: struct {
	rows_cover_outline, dialog: bool,
	token: ui.Text_Buffer,
}

// A list an application draws itself: a focusable box with its own outline, and
// rows with their own background. Rows as wide as the box paint over the
// outline that says the list has focus.
@(private="file")
files_render :: proc(app: ^Files, ctx: ^ui.UI) {
	if ui.column(ctx, padding=20, gap=12) {
		list := alicorn.container_begin(ctx, .Container, label="Files", key=LIST_KEY, focusable=true,
			style=ui.layout_style(.Column, width=LIST.w, height=LIST.h))
		ui.semantic_describe(ctx, .List, "Files")
		outline := ui.Border{color=OUTLINE, width=2, placement=.Inside} if alicorn.focused_node(ctx.runtime) == list else ui.Border{}
		if ui.surface(ctx, ui.layout_style(.Column, height=LIST.h, padding=0 if app.rows_cover_outline else 4), key="outline", stroke=outline) {
			for index in 0..<5 {
				if ui.surface(ctx, ui.layout_style(.Row, height=22), key=u64(index+1), fill=ROW) {
					ui.text(ctx, fmt.tprintf("File %d", index+1))
				}
			}
		}
		alicorn.container_end(ctx)
		if ui.button(ctx, "Rename") { app.dialog = true }
	}
}

@(private="file")
files_overlays :: proc(app: ^Files, ctx: ^ui.UI) {
	if ui.dialog(ctx, "Rename file", &app.dialog) {
		ui.text_field(ctx, "Token", &app.token, key="token")
		if ui.button(ctx, "Cancel") { app.dialog = false }
	}
}

@(private="file")
FILES :: alicorn.Program(Files){render=files_render, render_overlays=files_overlays}

@(private="file")
test_path :: proc(name: string) -> string {
	directory := CAPTURE_TEST_DIR if CAPTURE_TEST_DIR != "" else "out/capture-tests"
	return fmt.tprintf("%s/%s", directory, name)
}

@(private="file")
read_tree :: proc(t: ^testing.T, path: string) -> json.Object {
	data, error := os.read_entire_file(fmt.tprintf("%s.json", path), context.temp_allocator)
	if !testing.expect(t, error == nil, "the tree must be written") { return nil }
	value, parse_error := json.parse(data, allocator=context.temp_allocator)
	if !testing.expect(t, parse_error == nil, "the tree must be valid JSON") { return nil }
	object, _ := value.(json.Object)
	return object
}

@(private="file")
find_entry :: proc(tree: json.Object, list, field, value: string) -> json.Object {
	entries, _ := tree[list].(json.Array)
	for entry in entries {
		object, _ := entry.(json.Object)
		if text, ok := object[field].(json.String); ok && text == value { return object }
	}
	return nil
}

// The outline is 2 pixels inside the list's edge, so its left edge is drawn
// beside every row or beside none.
@(private="file")
outline_visible :: proc(img: Image) -> bool {
	color, ok := image_pixel(img, LIST.x+1, LIST.y+LIST.h/4)
	return ok && color.b > 200 && color.r < 160
}

// Both lists have focus and say so in the tree. Only the pixels show that one
// of them does not look focused.
@(test)
test_focus_outline_hidden_by_rows_is_caught_by_pixels_not_structure :: proc(t: ^testing.T) {
	for covered in ([2]bool{false, true}) {
		app := Files{rows_cover_outline=covered}
		h, status := testui.open(&app, FILES, width=320, height=240, scale=2)
		defer testui.close(&h)
		testing.expect_value(t, status, testui.Status.Ok)
		testing.expect_value(t, testui.press_key(&h, .Tab), testui.Status.Ok)
		path := test_path("list-outline-covered" if covered else "list-outline-visible")
		problem := take(&h, path)
		if !testing.expect(t, problem == "", problem) { return }
		tree := read_tree(t, path)
		list := find_entry(tree, "nodes", "key", LIST_KEY)
		focused, _ := list["focused"].(json.Boolean)
		testing.expect(t, focused, "the structure says the list has focus either way")

		img, draw_problem := draw(&h)
		defer image_destroy(&img)
		if !testing.expect(t, draw_problem == "", draw_problem) { return }
		testing.expect_value(t, img.width, 640)
		testing.expect_value(t, img.height, 480)
		testing.expect_value(t, outline_visible(img), !covered)
	}
}

// Capturing is an observation: the window behaves the same afterwards.
@(test)
test_capture_does_not_change_the_window :: proc(t: ^testing.T) {
	token, _ := ui.text_buffer("")
	app := Files{token=token}
	defer ui.text_buffer_destroy(&app.token)
	h, _ := testui.open(&app, FILES, width=320, height=240)
	defer testui.close(&h)
	epoch, revision := h.description_epoch, alicorn.semantic_revision(h.runtime)
	first, first_problem := draw(&h)
	defer image_destroy(&first)
	second, second_problem := draw(&h)
	defer image_destroy(&second)
	testing.expect(t, first_problem == "", first_problem)
	testing.expect(t, second_problem == "", second_problem)
	testing.expect(t, string(first.pixels) == string(second.pixels), "the same frame must draw the same pixels")
	testing.expect_value(t, h.description_epoch, epoch)
	testing.expect_value(t, alicorn.semantic_revision(h.runtime), revision)
	testing.expect_value(t, testui.click(&h, "Rename"), testui.Status.Ok)
	testing.expect(t, app.dialog)
}

@(test)
test_command_opens_a_dialog_and_types_without_leaking_a_redacted_field :: proc(t: ^testing.T) {
	token, _ := ui.text_buffer("")
	app := Files{token=token}
	defer ui.text_buffer_destroy(&app.token)
	path := test_path("dialog")
	request, usage := parse({path, "--size", "400x300", "--scale", "1.5", "--appearance", "dark",
		"--click", "Rename", "--click", "key:token", "--type", "hunter2"}, 720, 480, context.temp_allocator)
	testing.expect_value(t, usage, "")
	request.redact_if_present = {"key:token"}
	problem := run(&app, FILES, &request)
	if !testing.expect(t, problem == "", problem) { return }
	testing.expect_value(t, app.token.text, "hunter2")
	data, _ := os.read_entire_file(fmt.tprintf("%s.json", path), context.temp_allocator)
	testing.expect(t, !strings.contains(string(data), "hunter2"), "a redacted value must not be written")
	tree := read_tree(t, path)
	field := find_entry(tree, "semantics", "role", "Text_Field")
	value, _ := field["value"].(json.String)
	testing.expect_value(t, value, REDACTED)
	testing.expect(t, find_entry(tree, "semantics", "name", "Rename file") != nil)
	focus, _ := tree["focus"].(json.Object)
	focused, _ := focus["semantic"].(json.String)
	id, _ := field["id"].(json.String)
	testing.expect(t, focused != "" && focused == id, "the focused element is the field")
	_, clean := tree["problem"].(json.Null)
	testing.expect(t, clean)
}

@(test)
test_command_reads_the_visual_preferences :: proc(t: ^testing.T) {
	request, usage := parse({"x", "--contrast", "increased", "--transparency", "reduced"}, 320, 240, context.temp_allocator)
	testing.expect_value(t, usage, "")
	testing.expect(t, request.has_appearance && request.appearance.preferences.increased_contrast && request.appearance.preferences.reduce_transparency)
	testing.expect(t, request.appearance.known >= {.Increased_Contrast, .Reduce_Transparency})
	_, usage = parse({"x", "--contrast", "more"}, 320, 240, context.temp_allocator)
	testing.expect_value(t, usage, `"more" is not a value for --contrast`)
}

@(test)
test_command_reports_a_missing_target_and_keeps_the_frame :: proc(t: ^testing.T) {
	app: Files
	path := test_path("missing-target")
	request, _ := parse({path, "--click", "Delete"}, 320, 240, context.temp_allocator)
	problem := run(&app, FILES, &request)
	testing.expect_value(t, problem, `cannot click "Delete": nothing matches; controls on screen: "Rename"`)
	tree := read_tree(t, path)
	written, _ := tree["problem"].(json.String)
	testing.expect_value(t, written, problem)
	image, _ := tree["image"].(json.String)
	testing.expect_value(t, image, "missing-target.png")
}

// What was typed may be a secret, so a failed step does not repeat it.
@(test)
test_a_failed_type_step_does_not_print_its_text :: proc(t: ^testing.T) {
	app: Files
	request, _ := parse({test_path("type-nowhere"), "--type", "hunter2", "--press", "Tab"}, 320, 240, context.temp_allocator)
	problem := run(&app, FILES, &request)
	testing.expect(t, strings.has_prefix(problem, "--type:"), problem)
	testing.expect(t, !strings.contains(problem, "hunter2"), problem)
}

@(test)
test_redacting_something_that_is_not_there_writes_nothing :: proc(t: ^testing.T) {
	app: Files
	h, _ := testui.open(&app, FILES, width=320, height=240)
	defer testui.close(&h)
	path := test_path("redact-missing")
	_ = os.remove(fmt.tprintf("%s.json", path))
	problem := take(&h, path, {redact={"key:token"}})
	testing.expect(t, strings.has_prefix(problem, `cannot redact "key:token"`), problem)
	testing.expect(t, !os.exists(fmt.tprintf("%s.json", path)))
	problem = take(&h, path, {redact_if_present={"key:token"}})
	testing.expect(t, problem == "", problem)
}

@(test)
test_arguments_are_checked_before_the_application_starts :: proc(t: ^testing.T) {
	Case :: struct { arguments: []string, usage: string }
	cases := [?]Case{
		{{}, "--capture needs a path"},
		{{"--size", "1x1"}, "--capture needs a path"},
		{{"a", "--size", "wide"}, `"wide" is not a value for --size`},
		{{"a", "--motion", "slow"}, `"slow" is not a value for --motion`},
		{{"a", "--scale", "9"}, `"9" is not a value for --scale`},
		{{"a", "--press", "Hyper+Tab"}, `"Hyper+Tab" is not a value for --press`},
		{{"a", "--click"}, "--click needs a value"},
		{{"a", "--drag", "x"}, `unknown argument "--drag"`},
	}
	for item in cases {
		_, usage := parse(item.arguments, 1, 1, context.temp_allocator)
		testing.expect_value(t, usage, item.usage)
	}
	key, modifiers, ok := parse_key("primary+shift+tab")
	testing.expect(t, ok && key == .Tab && modifiers == {.Primary, .Shift})
}

@(private="file")
Drawer :: struct { open: bool }

@(private="file")
drawer_render :: proc(app: ^Drawer, ctx: ^ui.UI) {
	if ui.column(ctx, padding=10, gap=10) {
		if ui.button(ctx, "Toggle", key="toggle") { app.open = !app.open }
		if app.open {
			panel := ui.text(ctx, "Panel", key="panel")
			ui.motion_presence(ctx, panel, offset={60, 0})
		}
	}
}

@(test)
test_frames_of_one_run_say_what_moved_and_what_stayed :: proc(t: ^testing.T) {
	app: Drawer
	path := test_path("series")
	request, usage := parse({path, "--click", "Toggle", "--frames", "0,50,100", "--watch", "toggle"}, 200, 100, context.temp_allocator)
	testing.expect_value(t, usage, "")
	problem := run(&app, alicorn.Program(Drawer){render=drawer_render}, &request)
	if !testing.expect(t, problem == "", problem) { return }
	for name in ([]string{"-0.png", "-50.json", "-100.png", "-rest.png", ".png"}) { testing.expect(t, os.exists(fmt.tprintf("%s%s", path, name)), name) }
	series := read_tree(t, path)
	frames, _ := series["frames"].(json.Array)
	changes, _ := series["changes"].(json.Array)
	testing.expect_value(t, len(frames), 4)
	if !testing.expect_value(t, len(changes), 4) { return }
	has :: proc(change: json.Value, start: string) -> bool {
		object, _ := change.(json.Object)
		lines, _ := object["lines"].(json.Array)
		for line in lines { if text, ok := line.(json.String); ok && strings.has_prefix(text, start) { return true } }
		return false
	}
	testing.expect(t, has(changes[0], "panel: appeared"))
	testing.expect(t, has(changes[1], "panel: moved (-"))
	testing.expect(t, has(changes[2], "toggle: unchanged"))
	last, _ := frames[3].(json.Object)
	moving, _ := last["moving"].(json.Array)
	testing.expect_value(t, len(moving), 0)
	first, _ := frames[0].(json.Object)
	unseen, _ := first["unseen_but_reachable"].(json.Array)
	testing.expect_value(t, len(unseen), 0)
	step, _ := series["largest_step"].(json.Object)
	part, _ := step["part"].(json.String)
	testing.expect_value(t, part, "panel")
	_, usage = parse({"x", "--frames", "50,20"}, 1, 1, context.temp_allocator)
	testing.expect_value(t, usage, `"50,20" is not a value for --frames`)
}
