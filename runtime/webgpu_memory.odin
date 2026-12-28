package alicorn

// WebGPU_Backend_Policy selects which native WebGPU backends the host may
// initialize. Default is the platform policy:
//   - Windows: D3D12 primary with Vulkan fallback
//   - macOS: Metal
//   - Linux: Vulkan primary with GL fallback
//
// All lets wgpu-native initialize every compiled backend (diagnostics and
// before/after comparisons). An explicit backend value restricts the instance
// to that one backend. The native SDL3 WebGPU host consumes this policy; the
// browser host uses the browser's WebGPU adapter selection instead.
WebGPU_Backend_Policy :: enum u32 {
	Default,
	All,
	D3D12,
	Vulkan,
	Metal,
	GL,
}

// WebGPU_Memory_Preference selects the block sizes wgpu's allocator reserves.
// Performance starts at 128 MiB of device memory and 64 MiB of host memory;
// Memory_Usage starts at 8 MiB and 4 MiB. Only the D3D12 and Vulkan backends
// read it. Default is WEBGPU_DEFAULT_MEMORY_PREFERENCE.
//
// The library must contain wgpu-native#619. Stock v29.0.1.1 does not: it
// accepts the request and always behaves as Performance.
WebGPU_Memory_Preference :: enum u32 {
	Default,
	Performance,
	Memory_Usage,
}

WEBGPU_DEFAULT_MEMORY_PREFERENCE :: WebGPU_Memory_Preference.Memory_Usage

// WEBGPU_DEFAULT_MAX_NON_SAMPLER_BINDINGS is the default native limit for
// maxNonSamplerBindings. wgpu-native defaults to 1,000,000, which commits a
// large D3D12 shader-visible CBV/SRV/UAV descriptor heap at device creation
// (~30.5 MB per heap). 16,384 is ample for Alicorn's retained renderers and
// keeps the heap around 0.5 MB while preserving headroom for image-heavy,
// multi-window, churn, and font-atlas workloads.
WEBGPU_DEFAULT_MAX_NON_SAMPLER_BINDINGS :: u32(16_384)

// WebGPU_Memory_Config is the native WebGPU memory policy carried by
// Hosted_Runtime_Config. Its zero value selects platform defaults: restricted
// backends per platform and WEBGPU_DEFAULT_MAX_NON_SAMPLER_BINDINGS.
WebGPU_Memory_Config :: struct {
	backend_policy: WebGPU_Backend_Policy,
	// max_bindings overrides maxNonSamplerBindings when nonzero.
	max_bindings: u32,
	// memory_preference sets the wgpu allocator's block sizes.
	memory_preference: WebGPU_Memory_Preference,
}

// webgpu_memory_config_preference never returns Default.
webgpu_memory_config_preference :: proc(config: WebGPU_Memory_Config) -> WebGPU_Memory_Preference {
	if config.memory_preference == .Default { return WEBGPU_DEFAULT_MEMORY_PREFERENCE }
	return config.memory_preference
}

webgpu_memory_config_max_bindings :: proc(config: WebGPU_Memory_Config) -> u32 {
	if config.max_bindings == 0 { return WEBGPU_DEFAULT_MAX_NON_SAMPLER_BINDINGS }
	return config.max_bindings
}
