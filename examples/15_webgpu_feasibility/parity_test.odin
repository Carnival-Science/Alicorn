#+build !js

package webgpu_feasibility

import "core:testing"
import "core:math"
import alicorn "../../runtime"

webgpu_parity_test_clear :: proc(bytes: []u8) {
	for index in 0..<len(bytes) { bytes[index] = 0 }
}

@(test)
test_issue248_webgpu_composition_tolerance_is_limited_to_gradient_region :: proc(t: ^testing.T) {
	left := make([]u8, READBACK_BUFFER_BYTES, allocator=context.temp_allocator)
	right := make([]u8, READBACK_BUFFER_BYTES, allocator=context.temp_allocator)
	bounds := alicorn.Rect{3, 48, 57, 13}

	// SwiftShader-sized rounding differences in the gradient and its outer
	// antialias fringe are accepted, but remain visible in the counters.
	right[47*READBACK_BYTES_PER_ROW+14*4] = ISSUE248_WEBGPU_GRADIENT_DELTA_TOLERANCE
	right[54*READBACK_BYTES_PER_ROW+30*4] = ISSUE248_WEBGPU_GRADIENT_DELTA_TOLERANCE-1
	passed, different, maximum, tolerated, rejected :=
		issue248_webgpu_composition_compare(left, right, bounds)
	testing.expect(t, passed && different == 2 && maximum == ISSUE248_WEBGPU_GRADIENT_DELTA_TOLERANCE &&
		tolerated == 2 && rejected == 0,
		"the fixture should accept bounded rounding deltas only inside the gradient region")

	webgpu_parity_test_clear(right)
	right[0] = 2
	passed, _, _, tolerated, rejected = issue248_webgpu_composition_compare(left, right, bounds)
	testing.expect(t, !passed && tolerated == 0 && rejected == 1,
		"a small mismatch outside the gradient fringe must remain a failure")

	webgpu_parity_test_clear(right)
	right[47*READBACK_BYTES_PER_ROW+14*4] = ISSUE248_WEBGPU_GRADIENT_DELTA_TOLERANCE+1
	passed, _, _, tolerated, rejected = issue248_webgpu_composition_compare(left, right, bounds)
	testing.expect(t, !passed && tolerated == 0 && rejected == 1,
		"a gradient-fringe mismatch beyond the per-pixel bound must fail")

	webgpu_parity_test_clear(right)
	for index in 0..<ISSUE248_WEBGPU_GRADIENT_MISMATCH_LIMIT+1 {
		x := 2+index%59
		y := 47+index/59
		right[y*READBACK_BYTES_PER_ROW+x*4] = 2
	}
	passed, _, _, tolerated, rejected = issue248_webgpu_composition_compare(left, right, bounds)
	testing.expect(t, !passed && tolerated == ISSUE248_WEBGPU_GRADIENT_MISMATCH_LIMIT+1 && rejected == 0,
		"a widespread mismatch must fail even when each pixel is within the gradient-edge delta bound")
}

@(test)
test_issue248_webgpu_gradient_analytic_interior_oracle :: proc(t: ^testing.T) {
	const_offset := READBACK_BUFFER_BYTES
	pixels := make([]u8, const_offset*2, allocator=context.temp_allocator)
	bounds := alicorn.Rect{3, 48, 57, 13}
	gradient := issue248_webgpu_gradient()
	y := int(bounds.y+bounds.h*0.5)
	x0 := int(bounds.x+1)
	x1 := int(bounds.x+bounds.w-1)
	for x in x0..<x1 {
		t := (f32(x)+0.5-bounds.x)/bounds.w
		color := alicorn.issue248_gradient_color_at(gradient, t)
		offset := const_offset+y*READBACK_BYTES_PER_ROW+x*4
		pixels[offset+0] = u8(math.floor(color.r*255+0.5))
		pixels[offset+1] = u8(math.floor(color.g*255+0.5))
		pixels[offset+2] = u8(math.floor(color.b*255+0.5))
		pixels[offset+3] = u8(math.floor(color.a*255+0.5))
	}

	passed, different, maximum := issue248_webgpu_gradient_analytic_compare(
		pixels, const_offset, bounds, gradient, report=false,
	)
	testing.expect(t, passed && different == 0 && maximum == 0,
		"shader readback samples should match the analytic center-row gradient oracle")

	pixels[const_offset+y*READBACK_BYTES_PER_ROW+(x0+3)*4] += 2
	passed, different, maximum = issue248_webgpu_gradient_analytic_compare(
		pixels, const_offset, bounds, gradient, report=false,
	)
	testing.expect(t, !passed && different == 1 && maximum == 2,
		"the analytic oracle should reject an incorrect interior gradient pixel")
}
