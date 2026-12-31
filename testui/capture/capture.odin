#+build !js
// Package capture draws a testui window without a display and describes what is
// in it: a PNG and a JSON element tree of the same settled frame.
//
// take writes both from a test. command_line does it from an application's own
// executable. The drawing is the WebGPU renderer native ui.run uses by default,
// on an offscreen target, so it needs a graphics driver, which may be a software
// one, and no window. A build with -define:ALICORN_RENDERER=sdl_gpu selects the
// reference SDL_GPU offscreen renderer at compile time; import
// alicorn:testui/capture/sdl_gpu and call its use() to compare against it from
// a WebGPU build.
package capture

import "core:fmt"
import "core:image"
import "core:image/png"
import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:strings"
import alicorn "alicorn:runtime"
import sdl_gpu_renderer "alicorn:native/sdl_gpu"
import "alicorn:testui"

when SDL_GPU_RENDERER && ODIN_TEST {
	// Tests run on worker threads, where macOS will not start SDL video. A
	// failure here is reported by the first capture.
	@(init, private)
	start_video_for_tests :: proc "contextless" () { _ = sdl_gpu_renderer.Offscreen_Video_Start() }
}

Options :: struct {
	// redact names elements, by key ("key:token") or accessible name, whose
	// text is left out of the JSON and painted over in the image. A name that
	// matches nothing fails the capture, so a renamed field cannot leak.
	redact: []string,
	// redact_if_present is for fields only some screens have. One that is not on
	// screen is noted on stderr.
	redact_if_present: []string,
	// problem is recorded in the JSON as why the run failed.
	problem: string,
}

// Image is the drawn frame: RGBA8, rows packed, in physical pixels.
Image :: struct {
	pixels: []u8,
	width, height: int,
	scale: f32,
	renderer: string,
}

image_destroy :: proc(img: ^Image, allocator := context.allocator) {
	delete(img.pixels, allocator)
	delete(img.renderer, allocator)
	img^ = {}
}

// image_pixel is the color at a logical position, as layout bounds use.
image_pixel :: proc(img: Image, x, y: f32) -> (color: [4]u8, ok: bool) {
	px, py := int(x*img.scale), int(y*img.scale)
	if x < 0 || y < 0 || px >= img.width || py >= img.height { return }
	at := (py*img.width+px)*4
	return {img.pixels[at], img.pixels[at+1], img.pixels[at+2], img.pixels[at+3]}, true
}

// Renderer draws one display list offscreen and returns RGBA8 pixels with packed
// rows, a name for what drew them, and in problem what is missing when nothing
// can be drawn. width and height are physical pixels.
Renderer :: #type proc(
	rt: ^alicorn.Runtime, display: alicorn.Paint_Display_List_View, width, height: u32, scale: f32, allocator: mem.Allocator,
) -> (pixels: []u8, renderer, problem: string)

@(private)
selected_renderer: Renderer

// set_renderer replaces what draws captures, for the whole program. nil restores
// the build's default renderer: WebGPU, or SDL_GPU in an SDL_GPU override build.
// Call it before capturing; the explicit SDL_GPU opt-out at
// alicorn:testui/capture/sdl_gpu uses this.
set_renderer :: proc(renderer: Renderer) { selected_renderer = renderer }

// draw renders the handle's current frame. problem is empty on success and says
// what is missing otherwise, such as a graphics driver.
draw :: proc(handle: ^testui.Test_Handle($T), allocator := context.allocator) -> (img: Image, problem: string) {
	display, ok := testui.presentation(handle)
	if !ok { return {}, "the window is closed or has not been described" }
	return draw_display(handle.runtime, display, handle.viewport_width, handle.viewport_height, handle.scale, allocator)
}

@(private)
draw_display :: proc(
	rt: ^alicorn.Runtime, display: alicorn.Paint_Display_List_View, width, height: int, scale: f32, allocator := context.allocator,
) -> (img: Image, problem: string) {
	img = {width=int(f32(width)*scale+0.5), height=int(f32(height)*scale+0.5), scale=scale}
	if selected_renderer != nil {
		img.pixels, img.renderer, problem = selected_renderer(rt, display, u32(img.width), u32(img.height), scale, allocator)
	} else {
		when SDL_GPU_RENDERER {
			img.pixels, img.renderer, problem = sdl_gpu_renderer.Render_Offscreen(
				rt, display.commands, u32(img.width), u32(img.height), scale, allocator,
			)
		} else {
			img.pixels, img.renderer, problem = render_webgpu(rt, display, u32(img.width), u32(img.height), scale, allocator)
		}
	}
	if problem != "" { return {}, problem }
	return img, ""
}

// take writes path.png and path.json from one frame, creating the directory. It
// runs no turn and lets no time pass: advance_time first to see the end of a
// transition. problem is empty on success. When the frame cannot be drawn it
// says why and the JSON is still written, without an image.
take :: proc(handle: ^testui.Test_Handle($T), path: string, options := Options{}) -> (problem: string) {
	img: Image
	img, problem = take_image(handle, path, options)
	image_destroy(&img)
	return
}

// take_image is take, and hands over the image it wrote.
@(private)
take_image :: proc(handle: ^testui.Test_Handle($T), path: string, options := Options{}) -> (img: Image, problem: string) {
	display, ok := testui.presentation(handle)
	if !ok { return {}, "the window is closed or has not been described" }
	redacted := make(map[alicorn.Node_ID]bool, context.temp_allocator)
	if problem = redact_add(handle, &redacted, options.redact, true); problem != "" { return }
	if problem = redact_add(handle, &redacted, options.redact_if_present, false); problem != "" { return }
	if directory := filepath.dir(path); directory != "" && directory != "." && !os.exists(directory) {
		if error := os.make_directory_all(directory); error != nil { return {}, fmt.tprintf("%s cannot be created: %v", directory, error) }
	}
	draw_problem: string
	img, draw_problem = draw_display(handle.runtime, display, handle.viewport_width, handle.viewport_height, handle.scale)
	if draw_problem == "" {
		redact_pixels(handle.runtime, display, redacted, &img)
		source := image.Image{width=img.width, height=img.height, channels=4, depth=8}
		append(&source.pixels, ..img.pixels)
		defer delete(source.pixels)
		if error := png.save_to_file(fmt.tprintf("%s.png", path), &source); error != nil {
			return img, fmt.tprintf("%s.png cannot be written: %v", path, error)
		}
	}
	reported := options.problem if options.problem != "" else draw_problem
	frame := Frame{
		name=filepath.base(path), renderer=img.renderer, drawn=draw_problem == "", problem=reported,
		width=handle.viewport_width, height=handle.viewport_height, scale=handle.scale,
		time_ns=handle.now_ns, description=handle.description_epoch, wake_pending=testui.wake_pending(handle),
	}
	text := tree_json(handle.runtime, display, frame, redacted)
	defer delete(text)
	if error := os.write_entire_file(fmt.tprintf("%s.json", path), transmute([]u8)text); error != nil {
		return img, fmt.tprintf("%s.json cannot be written: %v", path, error)
	}
	return img, draw_problem
}

@(private)
redact_add :: proc(handle: ^testui.Test_Handle($T), redacted: ^map[alicorn.Node_ID]bool, targets: []string, required: bool) -> (problem: string) {
	for target in targets {
		found := find_target(handle, target)
		defer testui.destroy_find_result(&found)
		if found.match == .None && !required {
			fmt.eprintfln("note: %q is not on screen, so nothing was hidden for it", target)
			continue
		}
		if found.match != .Unique || found.element.visual_node == 0 { return target_problem(handle, target, found, "redact") }
		redacted[found.element.visual_node] = true
	}
	return ""
}

// redact_pixels covers everything a redacted element and its contents paint.
@(private)
redact_pixels :: proc(rt: ^alicorn.Runtime, display: alicorn.Paint_Display_List_View, redacted: map[alicorn.Node_ID]bool, img: ^Image) {
	if len(redacted) == 0 { return }
	for command in display.commands {
		if !is_redacted(rt, command.owner, redacted) { continue }
		bounds, visible := drawn_bounds(command)
		if !visible { continue }
		left, top := max(0, int(bounds.x*img.scale)), max(0, int(bounds.y*img.scale))
		right := min(img.width, int((bounds.x+bounds.w)*img.scale)+1)
		bottom := min(img.height, int((bounds.y+bounds.h)*img.scale)+1)
		for y in top..<bottom {
			for x in left..<right {
				at := (y*img.width+x)*4
				img.pixels[at], img.pixels[at+1], img.pixels[at+2] = 128, 128, 128
			}
		}
	}
}

// find_target finds "key:NAME" by its stable key and anything else by its
// accessible name. A key that is a number also matches a numeric key.
@(private)
find_target :: proc(handle: ^testui.Test_Handle($T), target: string) -> testui.Find_Result {
	if !strings.has_prefix(target, "key:") { return testui.find(handle, {name=target, match_name=true}) }
	key := target[len("key:"):]
	found := testui.find(handle, {key=alicorn.key_string(key), match_key=true})
	if found.match != .None { return found }
	number, is_number := parse_u64(key)
	if !is_number { return found }
	testui.destroy_find_result(&found)
	return testui.find(handle, {key=alicorn.key_u64(number), match_key=true})
}

@(private)
target_problem :: proc(handle: ^testui.Test_Handle($T), target: string, found: testui.Find_Result, action: string) -> string {
	#partial switch found.match {
	case .Ambiguous: return fmt.tprintf("cannot %s %q: more than one element matches; use key:NAME", action, target)
	case .Unique:    return fmt.tprintf("cannot %s %q: it is not on screen", action, target)
	}
	sb := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&sb, "cannot %s %q: nothing matches; controls on screen:", action, target)
	snapshot := alicorn.semantic_snapshot_borrow(handle.runtime, context.temp_allocator)
	listed := 0
	for node in snapshot.nodes {
		if node.label == "" || node.actions == {} { continue }
		if listed == 20 { fmt.sbprint(&sb, " ..."); break }
		fmt.sbprintf(&sb, " %q", node.label)
		listed += 1
	}
	if listed == 0 { fmt.sbprint(&sb, " none") }
	return strings.to_string(sb)
}
