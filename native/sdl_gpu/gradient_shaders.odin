package alicorn_sdl_gpu

import "vendor:sdl3"

GPU_ISSUE248_GRADIENT_VERT_MSL := #load("gradient_shaders/issue248_gradient.vert.metal", string)
GPU_ISSUE248_GRADIENT_FRAG_MSL := #load("gradient_shaders/issue248_gradient.frag.metal", string)

native_issue248_gradient_shader :: proc(device: ^sdl3.GPUDevice, stage: sdl3.GPUShaderStage) -> ^sdl3.GPUShader {
	if device == nil || !native_shader_supported(sdl3.GetGPUShaderFormats(device), {.MSL}) { return nil }
	info := sdl3.GPUShaderCreateInfo{format={.MSL}, stage=stage}
	switch stage {
	case .VERTEX:
		info.code = raw_data(GPU_ISSUE248_GRADIENT_VERT_MSL)
		info.code_size = uint(len(GPU_ISSUE248_GRADIENT_VERT_MSL))
		info.entrypoint = "VSMain"
		info.num_uniform_buffers = 1
	case .FRAGMENT:
		info.code = raw_data(GPU_ISSUE248_GRADIENT_FRAG_MSL)
		info.code_size = uint(len(GPU_ISSUE248_GRADIENT_FRAG_MSL))
		info.entrypoint = "PSMain"
		info.num_storage_buffers = 1
	case:
		return nil
	}
	return sdl3.CreateGPUShader(device, info)
}
