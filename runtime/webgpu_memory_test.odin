#+build !js
package alicorn

import "core:testing"

@(test)
test_webgpu_memory_config_zero_selects_default_descriptor_capacity :: proc(t: ^testing.T) {
	config := WebGPU_Memory_Config{}
	testing.expect(t, config.backend_policy == .Default && config.max_bindings == 0 &&
		webgpu_memory_config_max_bindings(config) == WEBGPU_DEFAULT_MAX_NON_SAMPLER_BINDINGS &&
		WEBGPU_DEFAULT_MAX_NON_SAMPLER_BINDINGS == 16_384,
		"zero WebGPU memory config should select 16,384 maxNonSamplerBindings")
	testing.expect(t, webgpu_memory_config_max_bindings(WebGPU_Memory_Config{max_bindings=4096}) == 4096,
		"an explicit max_bindings value should be preserved")
}

@(test)
test_webgpu_memory_config_default_preference_is_memory_usage :: proc(t: ^testing.T) {
	testing.expect_value(t, webgpu_memory_config_preference({}), WebGPU_Memory_Preference.Memory_Usage)
	testing.expect_value(t, webgpu_memory_config_preference({memory_preference=.Performance}),
		WebGPU_Memory_Preference.Performance)
}
