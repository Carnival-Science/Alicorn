package alicorn_sdl_gpu

import "vendor:sdl3"

GPU_ISSUE248_GRADIENT_VERT_DXIL := #load("gradient_shaders/issue248_gradient.vert.dxil")
GPU_ISSUE248_GRADIENT_FRAG_DXIL := #load("gradient_shaders/issue248_gradient.frag.dxil")
GPU_ISSUE248_GRADIENT_VERT_MSL := #load("gradient_shaders/issue248_gradient.vert.metal", string)
GPU_ISSUE248_GRADIENT_FRAG_MSL := #load("gradient_shaders/issue248_gradient.frag.metal", string)
GPU_ISSUE248_GRADIENT_VERT_SPV := #load("gradient_shaders/issue248_gradient.vert.spv")
GPU_ISSUE248_GRADIENT_FRAG_SPV := #load("gradient_shaders/issue248_gradient.frag.spv")

native_issue248_shader_format :: proc(supported: sdl3.GPUShaderFormat) -> sdl3.GPUShaderFormat {
	if native_shader_supported(supported, {.DXIL}) { return {.DXIL} }
	if native_shader_supported(supported, {.MSL}) { return {.MSL} }
	if native_shader_supported(supported, {.SPIRV}) { return {.SPIRV} }
	return {}
}

native_issue248_shader_format_available :: proc(format: sdl3.GPUShaderFormat) -> bool {
	return native_shader_supported(format, {.DXIL}) ||
		native_shader_supported(format, {.MSL}) ||
		native_shader_supported(format, {.SPIRV})
}

native_issue248_shader_format_name :: proc(format: sdl3.GPUShaderFormat) -> string {
	if native_shader_supported(format, {.DXIL}) { return "DXIL" }
	if native_shader_supported(format, {.MSL}) { return "MSL" }
	if native_shader_supported(format, {.SPIRV}) { return "SPIR-V" }
	return "unavailable"
}

native_issue248_gradient_shader :: proc(device: ^sdl3.GPUDevice, stage: sdl3.GPUShaderStage) -> ^sdl3.GPUShader {
	if device == nil { return nil }
	format := native_issue248_shader_format(sdl3.GetGPUShaderFormats(device))
	if !native_issue248_shader_format_available(format) { return nil }
	info := sdl3.GPUShaderCreateInfo{format=format, stage=stage}

	if native_shader_supported(format, {.DXIL}) {
		if stage == .VERTEX {
			info.code = &GPU_ISSUE248_GRADIENT_VERT_DXIL[0]
			info.code_size = uint(len(GPU_ISSUE248_GRADIENT_VERT_DXIL))
			info.entrypoint = "VSMain"
			info.num_uniform_buffers = 1
		} else if stage == .FRAGMENT {
			info.code = &GPU_ISSUE248_GRADIENT_FRAG_DXIL[0]
			info.code_size = uint(len(GPU_ISSUE248_GRADIENT_FRAG_DXIL))
			info.entrypoint = "PSMain"
			info.num_storage_buffers = 1
		} else { return nil }
	} else if native_shader_supported(format, {.MSL}) {
		if stage == .VERTEX {
			info.code = raw_data(GPU_ISSUE248_GRADIENT_VERT_MSL)
			info.code_size = uint(len(GPU_ISSUE248_GRADIENT_VERT_MSL))
			info.entrypoint = "VSMain"
			info.num_uniform_buffers = 1
		} else if stage == .FRAGMENT {
			info.code = raw_data(GPU_ISSUE248_GRADIENT_FRAG_MSL)
			info.code_size = uint(len(GPU_ISSUE248_GRADIENT_FRAG_MSL))
			info.entrypoint = "PSMain"
			info.num_storage_buffers = 1
		} else { return nil }
	} else if native_shader_supported(format, {.SPIRV}) {
		if stage == .VERTEX {
			info.code = &GPU_ISSUE248_GRADIENT_VERT_SPV[0]
			info.code_size = uint(len(GPU_ISSUE248_GRADIENT_VERT_SPV))
			info.entrypoint = "main"
			info.num_uniform_buffers = 1
		} else if stage == .FRAGMENT {
			info.code = &GPU_ISSUE248_GRADIENT_FRAG_SPV[0]
			info.code_size = uint(len(GPU_ISSUE248_GRADIENT_FRAG_SPV))
			info.entrypoint = "main"
			info.num_storage_buffers = 1
		} else { return nil }
	} else { return nil }
	return sdl3.CreateGPUShader(device, info)
}
