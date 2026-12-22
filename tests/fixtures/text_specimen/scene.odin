// One retained text scene that the SDL_GPU and WebGPU readback tests share:
// the UI and monospace faces from 11 to 24 px, light on dark and dark on
// light, and the controls that centre a label.
//
// check_pixels compares a readback with the glyph masks composited on the CPU
// at integer pixels, so both backends are held to the same picture. Two
// backends can agree on a poor picture, so check_x_heights and check_moved
// measure the readback itself.
package text_specimen

import alicorn "../../../runtime"
import cpu_renderer "../../../renderer/cpu"
import runa "../../../third_party/Runa"
import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"

SIZE :: 800
CELL_WIDTH :: 400
CELL_HEIGHT :: 256
SAMPLE :: "Illegal 10 minimum aces {8}"

@(rodata)
sizes := [9]f32{11, 12, 13, 14, 15, 16, 18, 20, 24}
@(rodata)
scales := [4]f32{1, 1.25, 1.5, 2}

// Two GPUs may round a blend differently by one code, and a second glyph over
// the first can carry that once more.
TOLERANCE :: 2

Palette :: struct { background, text: alicorn.Color }

palettes :: proc() -> [2]Palette {
	return {
		{alicorn.color_rgb(0x14171C), alicorn.color_rgb(0xE6E8EB)},
		{alicorn.color_rgb(0xFFFFFF), alicorn.color_rgb(0x1A1C20)},
	}
}

build :: proc(rt: ^alicorn.Runtime, scale: f32) -> bool {
	rt.presentation_scale_x, rt.presentation_scale_y = scale, scale
	if !alicorn.text_engine_load_default_fonts(rt) { return false }
	alicorn.invalidate_root(rt, "text specimen scene")
	ui, active := alicorn.begin_frame(rt)
	if !active { return false }
	alicorn.container_begin(&ui, .Root, key="root",
		style=alicorn.layout_style(.Row, width=SIZE, height=SIZE, align=.Start), color={0, 0, 0, 1})
	for palette, column in palettes() {
		alicorn.container_begin(&ui, .Container, key=fmt.tprintf("column-%d", column),
			style=alicorn.layout_style(.Column, width=CELL_WIDTH, height=SIZE, align=.Start), color=palette.background)
		for font in ([2]alicorn.Font_Role{.UI, .Monospace}) {
			alicorn.container_begin(&ui, .Container, key=fmt.tprintf("faces-%v", font),
				style=alicorn.layout_style(.Column, width=CELL_WIDTH, height=CELL_HEIGHT, align=.Start))
			for size in sizes {
				_ = alicorn.text(&ui, SAMPLE, key=fmt.tprintf("%v-%.0f", font, size), font=font,
					text_style=alicorn.Text_Style{font_size=size}, color=palette.text)
			}
			alicorn.container_end(&ui)
		}
		for size in ([3]f32{12, 13, 16}) {
			style := alicorn.Text_Style{font_size=size}
			_ = alicorn.button(&ui, "Hxo", key=fmt.tprintf("button-%.0f", size), text_style=style)
			_ = alicorn.text_field(&ui, "Hxo", key=fmt.tprintf("field-%.0f", size), text_style=style)
		}
		alicorn.container_end(&ui)
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return true
}

// expected_text composites every glyph of the scene over the given pixels, the
// way a renderer must: integer placement, one texel per pixel, source-over on
// encoded sRGB values. `touched` marks the pixels some glyph covers.
expected_text :: proc(
	rt: ^alicorn.Runtime, commands: []alicorn.Paint_Command, scale: f32,
	pixels: []u8, touched: []bool, size: int,
) {
	for command in commands {
		paint, is_text := command.payload.(alicorn.Text_Paint)
		if !is_text { continue }
		run, found := alicorn.paint_text_run_resolve(rt, paint.run)
		if !found { continue }
		clip_x0, clip_y0, clip_x1, clip_y1 := cpu_renderer.Logical_To_Pixel_Bounds(command.clip, scale, scale)
		for glyph in run.glyphs {
			if glyph.control_advance { continue }
			_, bucket := cpu_renderer.Snap_Text_X((command.bounds.x+glyph.x)*scale)
			slot, drawable, ok := alicorn.text_engine_glyph(&rt.text_engine, glyph.glyph_id, run.size*scale, bucket,
				font_role=run.font, font_source=glyph.font_source, font_weight=glyph.font_weight,
				italic=glyph.italic, face_id=glyph.font_face)
			if !ok || !drawable { continue }
			view := runa.atlas_slot_view(slot)
			page, page_ok := runa.atlas_page_view(&rt.text_engine.atlas, view.Page_Index, view.Is_Color)
			if !page_ok || view.Is_Color { continue }
			mesh := cpu_renderer.Build_Text_Glyph_Mesh(glyph, command, view.Bearing, view.Px_Size, view.UV_Rect,
				paint.color, view.Is_Color, scale, scale)
			if !mesh.visible { continue }
			left, top := int(mesh.vertices[0].position.x), int(mesh.vertices[0].position.y)
			page_x := int(math.round(view.UV_Rect[0]*f32(page.Width)))
			page_y := int(math.round(view.UV_Rect[1]*f32(page.Height)))
			for row in 0..<int(view.Px_Size[1]) {
				for column in 0..<int(view.Px_Size[0]) {
					x, y := left+column, top+row
					if x < max(clip_x0, 0) || y < max(clip_y0, 0) || x >= min(clip_x1, size) || y >= min(clip_y1, size) { continue }
					coverage := f32(page.Pixels[(page_y+row)*int(page.Width)+page_x+column])/255*paint.color.a*command.opacity
					if coverage == 0 { continue }
					at := y*size+x
					touched[at] = true
					for value, channel in ([3]f32{paint.color.r, paint.color.g, paint.color.b}) {
						below := f32(pixels[at*4+channel])
						pixels[at*4+channel] = u8(math.round(value*255*coverage+below*(1-coverage)))
					}
				}
			}
		}
	}
}

// check_pixels returns how many glyph pixels differ from the CPU composite.
// `background` is a readback of the same display list without its text.
check_pixels :: proc(
	backend: string, rt: ^alicorn.Runtime, commands: []alicorn.Paint_Command, scale: f32,
	background, pixels: []u8, stride, background_stride, size: int,
) -> (failed: int) {
	want := make([]u8, size*size*4)
	defer delete(want)
	touched := make([]bool, size*size)
	defer delete(touched)
	for row in 0..<size { copy(want[row*size*4:][:size*4], background[row*background_stride:][:size*4]) }
	expected_text(rt, commands, scale, want, touched, size)
	covered, worst := 0, 0
	for y in 0..<size {
		for x in 0..<size {
			if touched[y*size+x] { covered += 1 }
			difference := 0
			for channel in 0..<3 {
				difference = max(difference, abs(int(pixels[y*stride+x*4+channel])-int(want[(y*size+x)*4+channel])))
			}
			worst = max(worst, difference)
			if difference > TOLERANCE { failed += 1 }
		}
	}
	// A scene that drew no glyphs would match trivially.
	if covered == 0 { failed += 1 }
	fmt.printfln("text_specimen %s scale=%.2f glyph_pixels=%d worst=%d failed=%d", backend, scale, covered, worst, failed)
	return
}

// The bundled faces' x-height, in ems.
X_HEIGHT :: 0.496

// check_x_heights measures the first "m" of every sample in a readback. A
// letter may lose at most three eighths of a pixel to the grid while its
// x-height is under ten pixels, and half a pixel above that.
check_x_heights :: proc(
	backend: string, rt: ^alicorn.Runtime, commands: []alicorn.Paint_Command, scale: f32,
	background, pixels: []u8, stride, background_stride: int,
) -> (failed: int) {
	checked := 0
	for command in commands {
		paint, is_text := command.payload.(alicorn.Text_Paint)
		if !is_text { continue }
		run, found := alicorn.paint_text_run_resolve(rt, paint.run)
		if !found || run.value != SAMPLE { continue }
		glyph := run.glyphs[strings.index(SAMPLE, "m")]
		left := int(math.floor((command.bounds.x+glyph.x)*scale))
		right := int(math.ceil((command.bounds.x+glyph.x+glyph.x_advance)*scale))
		baseline := int(cpu_renderer.Snap_Text_Y((command.bounds.y+glyph.y)*scale))
		contrast := abs(paint.color.r-f32(background[baseline*background_stride+left*4])/255)
		rows := 0
		for y := baseline-1; y >= 0; y -= 1 {
			peak := 0
			for x in left..<right {
				peak = max(peak, abs(int(pixels[y*stride+x*4])-int(background[y*background_stride+x*4])))
			}
			if f32(peak) < contrast*255/8 { break }
			rows += 1
		}
		want := X_HEIGHT*run.size*scale
		checked += 1
		if f32(rows) < want-(0.375 if want < 10 else 0.5)-0.001 || f32(rows) > want+0.75 {
			failed += 1
			fmt.printfln("text_specimen %s scale=%.2f %v %.0f px: x-height %d rows, font asks %.2f", backend, scale, run.font, run.size, rows, want)
		}
	}
	if checked != len(sizes)*4 { failed += 1 }
	fmt.printfln("text_specimen %s scale=%.2f x_heights=%d failed=%d", backend, scale, checked, failed)
	return
}

// move leaves the whole scene resting one logical pixel right and down, which
// is a fraction of a device pixel at 125% and 150%.
move :: proc(rt: ^alicorn.Runtime) -> bool {
	if alicorn.motion_clock_set_time(rt, alicorn.Motion_Time(0)) != .Ok { return false }
	target := alicorn.Motion_Target{translation={1, 1}, has_translation=true, clip_policy=.Follow_Visual}
	if alicorn.motion_apply_intent(rt, rt.top_level[0], target, .Snap) != .Ok { return false }
	ui, ready := alicorn.begin_presentation_frame(rt)
	if !ready { return false }
	alicorn.end_presentation_frame(&ui)
	return true
}

// check_moved returns how many pixels of a moved readback differ from the still
// one shifted by whole device pixels.
check_moved :: proc(backend: string, scale: f32, still, moved: []u8, stride, size: int) -> (failed: int) {
	shift := int(math.floor(scale+0.5))
	for y in 0..<size-shift {
		for x in 0..<size-shift {
			for channel in 0..<3 {
				if abs(int(moved[(y+shift)*stride+(x+shift)*4+channel])-int(still[y*stride+x*4+channel])) > TOLERANCE {
					failed += 1
					break
				}
			}
		}
	}
	fmt.printfln("text_specimen %s scale=%.2f moved failed=%d", backend, scale, failed)
	return
}

without_text :: proc(commands: []alicorn.Paint_Command, allocator := context.allocator) -> []alicorn.Paint_Command {
	kept := make([dynamic]alicorn.Paint_Command, 0, len(commands), allocator)
	for command in commands { if !alicorn.paint_command_is_text(command) { append(&kept, command) } }
	return kept[:]
}

// write_capture stores a readback as binary PPM, which needs no encoder.
write_capture :: proc(directory, backend: string, scale: f32, pixels: []u8, stride, size: int) -> bool {
	if len(directory) == 0 { return true }
	builder := strings.builder_make()
	defer strings.builder_destroy(&builder)
	fmt.sbprintf(&builder, "P6\n%d %d\n255\n", size, size)
	for y in 0..<size {
		for x in 0..<size {
			at := y*stride+x*4
			strings.write_bytes(&builder, pixels[at:at+3])
		}
	}
	path := fmt.tprintf("%s/%s-%.0f.ppm", directory, backend, scale*100)
	return os.write_entire_file(path, builder.buf[:]) == nil
}
