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

// WebGPU_Memory_Preference is a placeholder for future memory-preference
// policy. Stock wgpu-native v29.0.1.1 has no C API for its memory hints
// (wgpu-native's conversion fixes them to MemoryHints::Performance), so the
// only implemented value is Default.
WebGPU_Memory_Preference :: enum u32 {
	Default,
}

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
	// memory_preference is a hook point for future wgpu-native memory hints.
	memory_preference: WebGPU_Memory_Preference,
}

webgpu_memory_config_max_bindings :: proc(config: WebGPU_Memory_Config) -> u32 {
	if config.max_bindings == 0 { return WEBGPU_DEFAULT_MAX_NON_SAMPLER_BINDINGS }
	return config.max_bindings
}
