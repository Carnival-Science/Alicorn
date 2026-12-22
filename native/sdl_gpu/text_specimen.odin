package alicorn_sdl_gpu

import alicorn "../../runtime"
import text_specimen "../../tests/fixtures/text_specimen"
import "vendor:sdl3"

// Reads the shared text scene back at every supported display scale. No window
// or replacement pipeline is used.
text_specimen_scale :: proc(device: ^sdl3.GPUDevice, scale: f32, directory: string) -> bool {
	size := u32(text_specimen.SIZE*scale)
	rt := alicorn.new_runtime({0, 0, text_specimen.SIZE, text_specimen.SIZE})
	defer alicorn.destroy_runtime(&rt)
	renderers: Blend_Validation_Renderers
	ok: bool
	renderers.text, ok = native_text_make(device, .R8G8B8A8_UNORM, &rt)
	defer native_text_destroy(&renderers.text)
	if !ok { return false }
	renderers.geometry, ok = native_surface_make(device, .R8G8B8A8_UNORM, &rt)
	defer native_surface_destroy(&renderers.geometry)
	if !ok { return false }
	renderers.solid, ok = native_solid_make(device, .R8G8B8A8_UNORM, &rt)
	defer native_solid_destroy(&renderers.solid)
	if !ok { return false }
	target := sdl3.CreateGPUTexture(device, sdl3.GPUTextureCreateInfo{
		type=.D2, format=.R8G8B8A8_UNORM, usage={.COLOR_TARGET},
		width=size, height=size, layer_count_or_depth=1, num_levels=1, sample_count=._1,
	})
	if target == nil { return false }
	defer sdl3.ReleaseGPUTexture(device, target)
	download := sdl3.CreateGPUTransferBuffer(device, sdl3.GPUTransferBufferCreateInfo{usage=.DOWNLOAD, size=size*size*4})
	if download == nil { return false }
	defer sdl3.ReleaseGPUTransferBuffer(device, download)
	if !text_specimen.build(&rt, scale) { return false }
	display, display_ok := alicorn.paint_display_list(&rt)
	if !display_ok { return false }
	background := make([]u8, size*size*4)
	defer delete(background)
	pixels := make([]u8, size*size*4)
	defer delete(pixels)
	no_text := text_specimen.without_text(display.commands)
	defer delete(no_text)
	if !blend_validation_readback(&renderers, target, download, no_text, scale, {0, 0, 0, 1}, background, size) { return false }
	if !blend_validation_readback(&renderers, target, download, display.commands, scale, {0, 0, 0, 1}, pixels, size) { return false }
	if !text_specimen.write_capture(directory, "sdl_gpu", scale, pixels, int(size)*4, int(size)) { return false }
	stride := int(size)*4
	failed := text_specimen.check_pixels("sdl_gpu", &rt, display.commands, scale, background, pixels, stride, stride, int(size))
	failed += text_specimen.check_x_heights("sdl_gpu", &rt, display.commands, scale, background, pixels, stride, stride)
	if !text_specimen.move(&rt) { return false }
	display, display_ok = alicorn.paint_display_list(&rt)
	if !display_ok { return false }
	moved := background
	if !blend_validation_readback(&renderers, target, download, display.commands, scale, {0, 0, 0, 1}, moved, size) { return false }
	return failed+text_specimen.check_moved("sdl_gpu", scale, pixels, moved, stride, int(size)) == 0
}

RunTextSpecimen :: proc(directory: string) {
	if !sdl3.Init(sdl3.INIT_VIDEO) { fail("text specimen SDL initialization failed") }
	defer sdl3.Quit()
	driver: cstring = nil
	when ODIN_OS == .Darwin { driver = "metal" }
	when ODIN_OS == .Windows { driver = "direct3d12" }
	device := sdl3.CreateGPUDevice({.DXIL,.MSL,.SPIRV}, false, driver)
	if device == nil { fail("text specimen GPU device creation failed") }
	defer sdl3.DestroyGPUDevice(device)
	passed := true
	for scale in text_specimen.scales { passed &= text_specimen_scale(device, scale, directory) }
	if !passed { fail("text specimen readback failed") }
}
