#+build !js
package webgpu_renderer

import "core:testing"
import "vendor:wgpu"
import alicorn "../../runtime"

@(test)
test_webgpu_gradient_cache_reuses_existing_record_at_capacity :: proc(t: ^testing.T) {
	gradient := alicorn.Issue248_Linear_Gradient{axis=.Horizontal, count=2}
	gradient.stops[0] = {0, alicorn.Color{0.1, 0.2, 0.3, 1}}
	gradient.stops[1] = {1, alicorn.Color{0.8, 0.7, 0.6, 1}}
	record := alicorn.issue248_gradient_gpu_record(gradient)
	records := make([dynamic]alicorn.Issue248_Gradient_GPU_Record, 0,
		ISSUE248_GRADIENT_MAX_GPU_RECORDS, allocator=context.temp_allocator)
	defer delete(records)
	for _ in 0..<ISSUE248_GRADIENT_MAX_GPU_RECORDS { append(&records, {}) }
	records[len(records)-1] = record
	keys := make(map[u64]u32, allocator=context.temp_allocator)
	defer delete(keys)
	keys[alicorn.issue248_gradient_hash(gradient)] = u32(ISSUE248_GRADIENT_MAX_GPU_RECORDS)
	renderer := Solid_Renderer{
		gradient_pipeline=wgpu.RenderPipeline(rawptr(uintptr(1))),
		gradient_records=records,
		gradient_keys=keys,
	}
	reused := solid_gradient_index(&renderer, gradient)
	new_gradient := gradient
	new_gradient.stops[1].color.r = 0.9
	refused := solid_gradient_index(&renderer, new_gradient)
	testing.expect(t, reused == ISSUE248_GRADIENT_MAX_GPU_RECORDS &&
		refused == 0 && len(renderer.gradient_records) == ISSUE248_GRADIENT_MAX_GPU_RECORDS,
		"a full WebGPU table should reuse an existing immutable record but reject a new definition")
}
