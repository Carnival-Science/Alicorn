#+build !js

package sdl3_host

import "core:strconv"
import "core:strings"
import alicorn "alicorn:runtime"
import presentation_host "alicorn:host/presentation"
import "vendor:wgpu"

// wgpu-native v29.0.1.1 exposes two memory-relevant controls:
//   - InstanceDescriptor chained WGPUInstanceExtras.backends restricts which
//     graphics APIs are initialized (CreateInstance(nil) starts every compiled
//     API).
//   - DeviceDescriptor.requiredLimits chained WGPUNativeLimits controls
//     maxNonSamplerBindings, which sizes the D3D12 shader-visible CBV/SRV/UAV
//     descriptor heap (wgpu-native defaults to 1,000,000 entries; ~30.5 MB per
//     heap).
//
// A library with wgpu-native#619 adds a third, DeviceDescriptor chained
// WGPUDeviceExtras.memoryHints, which sets the allocator's block sizes. Stock
// v29.0.1.1 ignores it and uses MemoryHints::Performance.
//
// All are configured through WebGPU_Memory_Config. The ordinary path uses the
// platform defaults; --wgpu-backend-policy=, --wgpu-max-bindings=,
// --wgpu-memory-preference= and the existing --backend= diagnostic selectors override them.
WEBGPU_MAX_NON_SAMPLER_BINDINGS_LIMIT :: u32(1_000_000)

SDL3_WebGPU_Backend_Plan :: struct {
	instance_backends: wgpu.InstanceBackendFlags,
	candidates:        [4]wgpu.BackendType,
	candidate_count:   int,
}

// sdl3_webgpu_run_resolve_memory_config applies diagnostic command-line overrides
// to a host config. Zero config values keep the documented defaults.
sdl3_webgpu_run_resolve_memory_config :: proc(
	args: []string,
	base: alicorn.WebGPU_Memory_Config,
) -> (resolved: alicorn.WebGPU_Memory_Config, valid: bool) {
	resolved = base
	valid = true
	switch resolved.memory_preference {
	case .Default, .Performance, .Memory_Usage:
	case: valid = false
	}
	if resolved.max_bindings > WEBGPU_MAX_NON_SAMPLER_BINDINGS_LIMIT { valid = false }
	switch resolved.backend_policy {
	case .Default, .All, .D3D12, .Vulkan, .Metal, .GL:
	case: valid = false
	}
	for argument in args {
		if strings.has_prefix(argument, "--wgpu-max-bindings=") {
			value := strings.trim_prefix(argument, "--wgpu-max-bindings=")
			parsed, ok := strconv.parse_u64(value)
			if !ok || parsed == 0 || parsed > u64(WEBGPU_MAX_NON_SAMPLER_BINDINGS_LIMIT) {
				valid = false
				continue
			}
			resolved.max_bindings = u32(parsed)
		} else if strings.has_prefix(argument, "--wgpu-backend-policy=") {
			value := strings.trim_prefix(argument, "--wgpu-backend-policy=")
			policy: alicorn.WebGPU_Backend_Policy
			parsed: bool
			switch value {
			case "default": policy, parsed = .Default, true
			case "all": policy, parsed = .All, true
			case "d3d12": policy, parsed = .D3D12, true
			case "vulkan": policy, parsed = .Vulkan, true
			case "metal": policy, parsed = .Metal, true
			case "gl": policy, parsed = .GL, true
			case: parsed = false
			}
			if !parsed {
				valid = false
				continue
			}
			resolved.backend_policy = policy
		} else if strings.has_prefix(argument, "--wgpu-memory-preference=") {
			switch strings.trim_prefix(argument, "--wgpu-memory-preference=") {
			case "default": resolved.memory_preference = .Default
			case "performance": resolved.memory_preference = .Performance
			case "memory": resolved.memory_preference = .Memory_Usage
			case: valid = false
			}
		}
	}
	return
}

sdl3_webgpu_run_power_preference_from_args :: proc(args: []string) -> (preference: wgpu.PowerPreference, valid: bool) {
	preference = .HighPerformance
	valid = true
	for argument in args {
		if !strings.has_prefix(argument, "--wgpu-power-pref=") { continue }
		switch strings.trim_prefix(argument, "--wgpu-power-pref=") {
		case "low": preference = .LowPower
		case "high": preference = .HighPerformance
		case "none": preference = .Undefined
		case: valid = false
		}
	}
	return
}

sdl3_webgpu_run_requested_backend_from_args :: proc(args: []string) -> (backend: wgpu.BackendType, valid: bool) {
	for argument in args {
		if argument == "--backend=vulkan" { return .Vulkan, true }
		if argument == "--backend=d3d12" { return .D3D12, true }
		if argument == "--backend=metal" { return .Metal, true }
		if argument == "--backend=gl" { return .OpenGL, true }
		if strings.has_prefix(argument, "--backend=") { return .Undefined, false }
	}
	return .Undefined, true
}

sdl3_webgpu_run_instance_backends_for_candidate :: proc(backend: wgpu.BackendType) -> wgpu.InstanceBackendFlags {
	switch backend {
	case .D3D12: return {.DX12}
	case .Vulkan: return {.Vulkan}
	case .Metal: return {.Metal}
	case .OpenGL: return {.GL}
	case .Undefined: return {}
	case .Null, .WebGPU, .D3D11, .OpenGLES:
	}
	return {}
}

@(private)
sdl3_webgpu_run_default_backends :: proc() -> (plan: SDL3_WebGPU_Backend_Plan) {
	when ODIN_OS == .Windows {
		// D3D12 primary with Vulkan fallback. Only the primary backend is
		// initialized up front; a failed primary adapter request recreates the
		// instance with the fallback backend so the unused API is never loaded.
		return SDL3_WebGPU_Backend_Plan{
			instance_backends={.DX12},
			candidates={.D3D12, .Vulkan, .Undefined, .Undefined},
			candidate_count=2,
		}
	} else when ODIN_OS == .Darwin {
		return SDL3_WebGPU_Backend_Plan{
			instance_backends={.Metal},
			candidates={.Metal, .Undefined, .Undefined, .Undefined},
			candidate_count=1,
		}
	} else when ODIN_OS == .Linux {
		// Vulkan primary with GL fallback.
		return SDL3_WebGPU_Backend_Plan{
			instance_backends={.Vulkan},
			candidates={.Vulkan, .OpenGL, .Undefined, .Undefined},
			candidate_count=2,
		}
	} else {
		// Keep every compiled backend available where no platform policy is
		// defined, and let wgpu choose the adapter.
		return SDL3_WebGPU_Backend_Plan{
			instance_backends={},
			candidates={.Undefined, .Undefined, .Undefined, .Undefined},
			candidate_count=1,
		}
	}
}

@(private)
sdl3_webgpu_run_single_backend_plan :: proc(backend: wgpu.BackendType) -> (plan: SDL3_WebGPU_Backend_Plan, valid: bool) {
	switch backend {
	case .D3D12:
		return SDL3_WebGPU_Backend_Plan{
			instance_backends={.DX12},
			candidates={.D3D12, .Undefined, .Undefined, .Undefined},
			candidate_count=1,
		}, true
	case .Vulkan:
		return SDL3_WebGPU_Backend_Plan{
			instance_backends={.Vulkan},
			candidates={.Vulkan, .Undefined, .Undefined, .Undefined},
			candidate_count=1,
		}, true
	case .Metal:
		return SDL3_WebGPU_Backend_Plan{
			instance_backends={.Metal},
			candidates={.Metal, .Undefined, .Undefined, .Undefined},
			candidate_count=1,
		}, true
	case .OpenGL:
		return SDL3_WebGPU_Backend_Plan{
			instance_backends={.GL},
			candidates={.OpenGL, .Undefined, .Undefined, .Undefined},
			candidate_count=1,
		}, true
	case .Undefined, .Null, .WebGPU, .D3D11, .OpenGLES:
		return {}, false
	}
	return {}, false
}

// sdl3_webgpu_run_backend_plan resolves the config policy and explicit
// --backend selector into enabled instance backends plus an ordered adapter
// request list. A failed preferred adapter request falls through to the next
// candidate; an explicit selector has exactly one candidate.
sdl3_webgpu_run_backend_plan :: proc(
	policy: alicorn.WebGPU_Backend_Policy,
	requested_backend: wgpu.BackendType,
) -> (plan: SDL3_WebGPU_Backend_Plan, valid: bool) {
	if requested_backend != .Undefined {
		return sdl3_webgpu_run_single_backend_plan(requested_backend)
	}
	switch policy {
	case .Default:
		return sdl3_webgpu_run_default_backends(), true
	case .All:
		return SDL3_WebGPU_Backend_Plan{
			instance_backends={},
			candidates={.Undefined, .Undefined, .Undefined, .Undefined},
			candidate_count=1,
		}, true
	case .D3D12:
		return sdl3_webgpu_run_single_backend_plan(.D3D12)
	case .Vulkan:
		return sdl3_webgpu_run_single_backend_plan(.Vulkan)
	case .Metal:
		return sdl3_webgpu_run_single_backend_plan(.Metal)
	case .GL:
		return sdl3_webgpu_run_single_backend_plan(.OpenGL)
	}
	return {}, false
}

// sdl3_webgpu_run_instance_extras builds the WGPUInstanceExtras chain passed as
// InstanceDescriptor.nextInChain. Passing nil to wgpu.CreateInstance starts
// every compiled graphics API; the extras restrict initialization to the
// selected backends while preserving wgpu's default instance flags.
sdl3_webgpu_run_instance_extras :: proc(backends: wgpu.InstanceBackendFlags) -> wgpu.InstanceExtras {
	return wgpu.InstanceExtras{
		chain=wgpu.ChainedStruct{sType=.InstanceExtras},
		backends=backends,
		flags={.Default},
	}
}

// sdl3_webgpu_run_device_extras builds the WGPUDeviceExtras chain passed as
// DeviceDescriptor.nextInChain.
sdl3_webgpu_run_device_extras :: proc(config: alicorn.WebGPU_Memory_Config) -> presentation_host.WGPU_Device_Extras {
	hints := presentation_host.WGPU_Memory_Hints.Performance
	if alicorn.webgpu_memory_config_preference(config) == .Memory_Usage { hints = .Memory_Usage }
	return presentation_host.WGPU_Device_Extras{
		chain=wgpu.ChainedStruct{sType=.DeviceExtras},
		memoryHints=hints,
	}
}

SDL3_WebGPU_Device_Limits :: struct {
	limits: wgpu.Limits,
	native: wgpu.NativeLimits,
}

// sdl3_webgpu_run_device_limits builds DeviceDescriptor.requiredLimits with all
// standard fields left undefined (so the adapter's base limits apply) and only
// WGPUNativeLimits.maxNonSamplerBindings requested. The caller links
// limits.nextInChain = &native.chain while the structure is live for
// AdapterRequestDevice.
sdl3_webgpu_run_device_limits :: proc(
	config: alicorn.WebGPU_Memory_Config,
) -> (result: SDL3_WebGPU_Device_Limits) {
	u32_undefined := wgpu.LIMIT_U32_UNDEFINED
	u64_undefined := wgpu.LIMIT_U64_UNDEFINED
	result.native = wgpu.NativeLimits{
		chain=wgpu.ChainedStruct{sType=.NativeLimits},
		maxNonSamplerBindings=alicorn.webgpu_memory_config_max_bindings(config),
		maxBindingArrayElementsPerShaderStage=u32_undefined,
		maxBindingArraySamplerElementsPerShaderStage=u32_undefined,
		maxMultiviewCount=u32_undefined,
	}
	result.limits = wgpu.Limits{
		maxTextureDimension1D=u32_undefined,
		maxTextureDimension2D=u32_undefined,
		maxTextureDimension3D=u32_undefined,
		maxTextureArrayLayers=u32_undefined,
		maxBindGroups=u32_undefined,
		maxBindGroupsPlusVertexBuffers=u32_undefined,
		maxBindingsPerBindGroup=u32_undefined,
		maxDynamicUniformBuffersPerPipelineLayout=u32_undefined,
		maxDynamicStorageBuffersPerPipelineLayout=u32_undefined,
		maxSampledTexturesPerShaderStage=u32_undefined,
		maxSamplersPerShaderStage=u32_undefined,
		maxStorageBuffersPerShaderStage=u32_undefined,
		maxStorageTexturesPerShaderStage=u32_undefined,
		maxUniformBuffersPerShaderStage=u32_undefined,
		maxUniformBufferBindingSize=u64_undefined,
		maxStorageBufferBindingSize=u64_undefined,
		minUniformBufferOffsetAlignment=u32_undefined,
		minStorageBufferOffsetAlignment=u32_undefined,
		maxVertexBuffers=u32_undefined,
		maxBufferSize=u64_undefined,
		maxVertexAttributes=u32_undefined,
		maxVertexBufferArrayStride=u32_undefined,
		maxInterStageShaderVariables=u32_undefined,
		maxColorAttachments=u32_undefined,
		maxColorAttachmentBytesPerSample=u32_undefined,
		maxComputeWorkgroupStorageSize=u32_undefined,
		maxComputeInvocationsPerWorkgroup=u32_undefined,
		maxComputeWorkgroupSizeX=u32_undefined,
		maxComputeWorkgroupSizeY=u32_undefined,
		maxComputeWorkgroupSizeZ=u32_undefined,
		maxComputeWorkgroupsPerDimension=u32_undefined,
		maxImmediateSize=u32_undefined,
	}
	return
}

// sdl3_webgpu_run_link_device_limits links the NativeLimits chain onto the
// stack-owned limit pair. Call it after the structure is in its final storage
// and before AdapterRequestDevice.
sdl3_webgpu_run_link_device_limits :: proc(limits: ^SDL3_WebGPU_Device_Limits) {
	if limits == nil { return }
	limits.limits.nextInChain = &limits.native.chain
}
