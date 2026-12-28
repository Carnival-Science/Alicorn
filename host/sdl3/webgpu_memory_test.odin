#+build !js

package sdl3_host

import "core:testing"
import alicorn "alicorn:runtime"
import "vendor:wgpu"

@(test)
test_webgpu_memory_config_defaults_and_overrides :: proc(t: ^testing.T) {
	config, valid := sdl3_webgpu_run_resolve_memory_config(nil, {})
	testing.expect(t, valid, "the zero WebGPU memory config should be valid")
	testing.expect(t, config.backend_policy == .Default && config.max_bindings == 0 &&
		alicorn.webgpu_memory_config_max_bindings(config) == 16_384,
		"the zero config should resolve to 16,384 maxNonSamplerBindings")

	overridden, overridden_valid := sdl3_webgpu_run_resolve_memory_config(
		{"--wgpu-max-bindings=32768", "--wgpu-backend-policy=all"}, config,
	)
	testing.expect(t, overridden_valid &&
		overridden.backend_policy == .All && overridden.max_bindings == 32_768 &&
		alicorn.webgpu_memory_config_max_bindings(overridden) == 32_768,
		"diagnostic flags should override descriptor capacity and backend policy")

	_, zero_valid := sdl3_webgpu_run_resolve_memory_config({"--wgpu-max-bindings=0"}, {})
	_, huge_valid := sdl3_webgpu_run_resolve_memory_config({"--wgpu-max-bindings=2000000"}, {})
	_, bad_policy_valid := sdl3_webgpu_run_resolve_memory_config({"--wgpu-backend-policy=dx11"}, {})
	testing.expect(t, !zero_valid && !huge_valid && !bad_policy_valid,
		"invalid diagnostic overrides should be rejected")
}

@(test)
test_webgpu_backend_plan_defaults_and_explicit_override :: proc(t: ^testing.T) {
	when ODIN_OS == .Windows {
		plan, valid := sdl3_webgpu_run_backend_plan(.Default, .Undefined)
		testing.expect(t, valid && plan.candidate_count == 2 &&
			plan.candidates[0] == .D3D12 && plan.candidates[1] == .Vulkan &&
			plan.instance_backends == wgpu.InstanceBackendFlags{.DX12},
			"Windows should initialize D3D12 first with Vulkan only as a fallback candidate")
		testing.expect(t, sdl3_webgpu_run_instance_backends_for_candidate(.Vulkan) ==
			wgpu.InstanceBackendFlags{.Vulkan},
			"a Vulkan fallback must recreate the instance with only Vulkan enabled")
	} else when ODIN_OS == .Darwin {
		plan, valid := sdl3_webgpu_run_backend_plan(.Default, .Undefined)
		testing.expect(t, valid && plan.candidate_count == 1 &&
			plan.candidates[0] == .Metal && .Metal in plan.instance_backends,
			"macOS should enable and request Metal")
	}

	explicit, explicit_valid := sdl3_webgpu_run_backend_plan(.Default, .Vulkan)
	testing.expect(t, explicit_valid && explicit.candidate_count == 1 &&
		explicit.candidates[0] == .Vulkan &&
		explicit.instance_backends == wgpu.InstanceBackendFlags{.Vulkan},
		"an explicit backend selector should override the policy and initialize only that API")

	all, all_valid := sdl3_webgpu_run_backend_plan(.All, .Undefined)
	testing.expect(t, all_valid && all.candidate_count == 1 &&
		all.candidates[0] == .Undefined && all.instance_backends == {},
		"the All policy should leave wgpu-native's every-backend default in place")

	restricted, restricted_valid := sdl3_webgpu_run_backend_plan(.D3D12, .Undefined)
	testing.expect(t, restricted_valid && restricted.candidate_count == 1 &&
		restricted.candidates[0] == .D3D12 &&
		restricted.instance_backends == wgpu.InstanceBackendFlags{.DX12},
		"a single-backend policy should initialize and request only that API")

	_, invalid_plan := sdl3_webgpu_run_backend_plan(.Default, .D3D11)
	testing.expect(t, !invalid_plan, "unsupported explicit backends should be rejected")
}

@(test)
test_webgpu_power_preference_override_is_diagnostic_only :: proc(t: ^testing.T) {
	preference, valid := sdl3_webgpu_run_power_preference_from_args(nil)
	testing.expect(t, valid && preference == .HighPerformance,
		"the default adapter power preference should stay HighPerformance")
	low, low_valid := sdl3_webgpu_run_power_preference_from_args({"--wgpu-power-pref=low"})
	testing.expect(t, low_valid && low == .LowPower,
		"diagnostic low-power selection should request the integrated adapter")
	_, invalid := sdl3_webgpu_run_power_preference_from_args({"--wgpu-power-pref=fastest"})
	testing.expect(t, !invalid, "an unknown power preference should be rejected")
}

@(test)
test_webgpu_instance_extras_restrict_backends_and_keep_default_flags :: proc(t: ^testing.T) {
	extras := sdl3_webgpu_run_instance_extras({.Vulkan})
	testing.expect(t, extras.chain.sType == .InstanceExtras &&
		extras.backends == wgpu.InstanceBackendFlags{.Vulkan} &&
		.Default in extras.flags,
		"instance extras should restrict backends while preserving wgpu's default flags")
}

@(test)
test_webgpu_native_limits_chain_requests_descriptor_capacity :: proc(t: ^testing.T) {
	limits := sdl3_webgpu_run_device_limits({})
	sdl3_webgpu_run_link_device_limits(&limits)
	testing.expect(t, limits.limits.nextInChain == &limits.native.chain &&
		limits.native.chain.sType == .NativeLimits &&
		limits.native.maxNonSamplerBindings == 16_384,
		"device limits should chain NativeLimits with the default descriptor capacity")
	testing.expect(t, limits.limits.maxTextureDimension2D == wgpu.LIMIT_U32_UNDEFINED &&
		limits.limits.maxBufferSize == wgpu.LIMIT_U64_UNDEFINED &&
		limits.native.maxBindingArrayElementsPerShaderStage == wgpu.LIMIT_U32_UNDEFINED &&
		limits.native.maxBindingArraySamplerElementsPerShaderStage == wgpu.LIMIT_U32_UNDEFINED &&
		limits.native.maxMultiviewCount == wgpu.LIMIT_U32_UNDEFINED,
		"unmodified standard and native limits should remain undefined so adapter defaults apply")

	overridden := sdl3_webgpu_run_device_limits({max_bindings=32_768})
	sdl3_webgpu_run_link_device_limits(&overridden)
	testing.expect(t, overridden.native.maxNonSamplerBindings == 32_768 &&
		overridden.limits.nextInChain == &overridden.native.chain,
		"an explicit max_bindings should override the native descriptor limit")
}

@(test)
test_webgpu_device_extras_carry_the_memory_preference :: proc(t: ^testing.T) {
	extras := sdl3_webgpu_run_device_extras({})
	testing.expect(t, extras.chain.sType == .DeviceExtras && extras.memoryHints == .Memory_Usage &&
		extras.tracePath == "" && extras.chain.next == nil,
		"the zero config should ask wgpu for smaller blocks")

	config, valid := sdl3_webgpu_run_resolve_memory_config({"--wgpu-memory-preference=performance"}, {})
	testing.expect(t, valid && sdl3_webgpu_run_device_extras(config).memoryHints == .Performance,
		"the diagnostic flag should override the memory preference")
	_, bad_valid := sdl3_webgpu_run_resolve_memory_config({"--wgpu-memory-preference=small"}, {})
	testing.expect(t, !bad_valid, "an unknown memory preference should be rejected")
}
