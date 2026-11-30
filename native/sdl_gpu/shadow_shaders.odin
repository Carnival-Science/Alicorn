package alicorn_sdl_gpu

import "vendor:sdl3"

GPU_ISSUE248_SHADOW_FRAG_MSL := #load("shadow_shaders/issue248_shadow.frag.metal", string)

native_issue248_shadow_shader :: proc(device: ^sdl3.GPUDevice) -> ^sdl3.GPUShader {
	if device == nil || !native_shader_supported(sdl3.GetGPUShaderFormats(device), {.MSL}) { return nil }
	info := sdl3.GPUShaderCreateInfo{
		format={.MSL},
		stage=.FRAGMENT,
		code=raw_data(GPU_ISSUE248_SHADOW_FRAG_MSL),
		code_size=uint(len(GPU_ISSUE248_SHADOW_FRAG_MSL)),
		entrypoint="PSMain",
		num_storage_buffers=1,
	}
	return sdl3.CreateGPUShader(device, info)
}
