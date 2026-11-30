package alicorn_sdl_gpu

import "vendor:sdl3"

GPU_ISSUE248_SHADOW_FRAG_DXIL := #load("shadow_shaders/issue248_shadow.frag.dxil")
GPU_ISSUE248_SHADOW_FRAG_MSL := #load("shadow_shaders/issue248_shadow.frag.metal", string)
GPU_ISSUE248_SHADOW_FRAG_SPV := #load("shadow_shaders/issue248_shadow.frag.spv")

native_issue248_shadow_shader :: proc(device: ^sdl3.GPUDevice) -> ^sdl3.GPUShader {
	if device == nil { return nil }
	format := native_issue248_shader_format(sdl3.GetGPUShaderFormats(device))
	if !native_issue248_shader_format_available(format) { return nil }
	info := sdl3.GPUShaderCreateInfo{format=format, stage=.FRAGMENT, num_storage_buffers=1}
	if native_shader_supported(format, {.DXIL}) {
		info.code = &GPU_ISSUE248_SHADOW_FRAG_DXIL[0]
		info.code_size = uint(len(GPU_ISSUE248_SHADOW_FRAG_DXIL))
		info.entrypoint = "PSMain"
	} else if native_shader_supported(format, {.MSL}) {
		info.code = raw_data(GPU_ISSUE248_SHADOW_FRAG_MSL)
		info.code_size = uint(len(GPU_ISSUE248_SHADOW_FRAG_MSL))
		info.entrypoint = "PSMain"
	} else if native_shader_supported(format, {.SPIRV}) {
		info.code = &GPU_ISSUE248_SHADOW_FRAG_SPV[0]
		info.code_size = uint(len(GPU_ISSUE248_SHADOW_FRAG_SPV))
		info.entrypoint = "main"
	}
	if info.code == nil { return nil }
	return sdl3.CreateGPUShader(device, info)
}
