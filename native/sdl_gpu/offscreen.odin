package alicorn_sdl_gpu

import "core:fmt"
import "core:strings"
import "core:sync"
import alicorn "../../runtime"
import "vendor:sdl3"

@(private="file")
offscreen_mutex: sync.Mutex

@(private="file")
offscreen_driver_hint :: "Windows needs a Direct3D 12 or Vulkan driver" when ODIN_OS == .Windows else
	"macOS needs Metal" when ODIN_OS == .Darwin else
	"on Linux install a Vulkan driver such as Mesa lavapipe"

// Offscreen_Video_Start starts SDL video without putting anything on screen.
// macOS allows it on the main thread only, so a program that calls
// Render_Offscreen from another thread calls this first, on the main one.
Offscreen_Video_Start :: proc "contextless" () -> bool {
	_ = sdl3.SetHint(sdl3.HINT_MAC_BACKGROUND_APP, "1")
	when ODIN_OS == .Linux { _ = sdl3.SetHint(sdl3.HINT_VIDEO_DRIVER, "offscreen") }
	return sdl3.InitSubSystem(sdl3.INIT_VIDEO)
}

// Render_Offscreen draws a display list with the renderers a window uses, on a
// device of its own and without a window, and returns RGBA8 pixels with packed
// rows. problem says what is missing when nothing can be drawn.
//
// On Linux it asks for SDL's offscreen video driver, so no display server is
// needed; a Vulkan driver is, and Mesa lavapipe will do. macOS and Windows
// create the device without opening anything on screen.
Render_Offscreen :: proc(
	rt: ^alicorn.Runtime, display: []alicorn.Paint_Command, width, height: u32, scale: f32, allocator := context.allocator,
) -> (pixels: []u8, renderer, problem: string) {
	sync.guard(&offscreen_mutex)
	if !Offscreen_Video_Start() { return nil, "", fmt.tprintf("SDL video did not start: %s", sdl3.GetError()) }
	defer sdl3.QuitSubSystem(sdl3.INIT_VIDEO)
	device := sdl3.CreateGPUDevice({.DXIL, .MSL, .SPIRV}, false, nil)
	if device == nil {
		return nil, "", fmt.tprintf("no GPU device is available, so nothing can be drawn; %s (%s)", offscreen_driver_hint, sdl3.GetError())
	}
	defer sdl3.DestroyGPUDevice(device)
	FORMAT :: sdl3.GPUTextureFormat.R8G8B8A8_UNORM
	ok: bool
	text: Native_Text_Renderer
	text, ok = native_text_make(device, FORMAT, rt)
	defer native_text_destroy(&text)
	if !ok { return nil, "", "the text renderer could not be created" }
	surface: Native_Surface_Renderer
	surface, ok = native_surface_make(device, FORMAT, rt)
	defer native_surface_destroy(&surface)
	if !ok { return nil, "", "the surface renderer could not be created" }
	solid: Native_Solid_Renderer
	solid, ok = native_solid_make(device, FORMAT, rt)
	defer native_solid_destroy(&solid)
	if !ok { return nil, "", "the shape renderer could not be created" }
	pixels = native_capture_display(device, &text, &surface, &solid, display, width, height, scale, scale, allocator=allocator)
	if pixels == nil { return nil, "", fmt.tprintf("the frame could not be drawn (%s)", sdl3.GetError()) }
	name := sdl3.GetStringProperty(sdl3.GetGPUDeviceProperties(device), sdl3.PROP_GPU_DEVICE_NAME_STRING, "unknown device")
	return pixels, strings.clone(fmt.tprintf("SDL_GPU %s, %s", sdl3.GetGPUDeviceDriver(device), name), allocator), ""
}
