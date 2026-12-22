#+build !js
package webgpu_renderer

import "core:testing"
import alicorn "../../runtime"
import text_specimen "../../tests/fixtures/text_specimen"

// -define:TEXT_SPECIMEN_DIR=<directory> also writes the captures.
TEXT_SPECIMEN_DIR :: #config(TEXT_SPECIMEN_DIR, "")

@(test)
test_text_specimen_webgpu_pixels :: proc(t: ^testing.T) {
	gpu: Webgpu_Test_GPU
	defer webgpu_test_gpu_close(&gpu)
	if !testing.expect(t, webgpu_test_gpu_open(&gpu), "text validation requires a WebGPU adapter") { return }
	for scale in text_specimen.scales {
		size := u32(text_specimen.SIZE*scale)
		stride := ((size*4+255)/256)*256
		rt := alicorn.new_runtime({0, 0, text_specimen.SIZE, text_specimen.SIZE})
		defer alicorn.destroy_runtime(&rt)
		if !testing.expect(t, text_specimen.build(&rt, scale), "the text scene must build") { return }
		display, display_ok := alicorn.paint_display_list(&rt)
		if !testing.expect(t, display_ok, "the text scene must publish paint") { return }
		without_text := display
		without_text.commands = text_specimen.without_text(display.commands)
		defer delete(without_text.commands)
		background := webgpu_test_render(t, &gpu, &rt, without_text, size, stride, scale)
		defer delete(background)
		pixels := webgpu_test_render(t, &gpu, &rt, display, size, stride, scale)
		defer delete(pixels)
		if len(pixels) == 0 || len(background) == 0 { return }
		testing.expect(t, text_specimen.write_capture(TEXT_SPECIMEN_DIR, "webgpu", scale, pixels, int(stride), int(size)))
		testing.expect_value(t, text_specimen.check_pixels("webgpu", &rt, display.commands, scale,
			background, pixels, int(stride), int(stride), int(size)), 0)
		testing.expect_value(t, text_specimen.check_x_heights("webgpu", &rt, display.commands, scale,
			background, pixels, int(stride), int(stride)), 0)
		if !testing.expect(t, text_specimen.move(&rt), "the text scene must move") { return }
		moved_display, moved_ok := alicorn.paint_display_list(&rt)
		if !testing.expect(t, moved_ok, "the moved scene must publish paint") { return }
		moved := webgpu_test_render(t, &gpu, &rt, moved_display, size, stride, scale)
		defer delete(moved)
		if len(moved) == 0 { return }
		testing.expect_value(t, text_specimen.check_moved("webgpu", scale, pixels, moved, int(stride), int(size)), 0)
	}
}
