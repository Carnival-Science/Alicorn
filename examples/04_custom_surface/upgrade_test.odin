#+build !js
package main

import "core:testing"
import alicorn "alicorn:runtime"

@(test)
test_gpu_surface_producer_upgrade :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 240, 160})
	defer alicorn.destroy_runtime(&rt)

	ctx, opened := alicorn.begin_frame(&rt)
	if !testing.expect(t, opened, "initial description must open") { return }
	alicorn.container_begin(&ctx, .Root, style=alicorn.layout_style(.Column))
	waveform := alicorn.gpu_surface(&ctx, "waveform", {0, 0, 120, 40}, 120, 40, 1)
	geometry := alicorn.gpu_geometry_surface(&ctx, "geometry", alicorn.layout_style(width=120, height=40))
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)

	// Ordered producers no longer pass application revisions.
	samples := [3]f32{0, 0.75, -0.5}
	segments := [1]alicorn.GPU_Surface_Line_Segment{{
		start={2, 2}, end={18, 12}, thickness=1, color={1, 1, 1, 1},
	}}
	testing.expect(t, alicorn.gpu_surface_update(&rt, waveform, samples[:]))
	testing.expect(t, alicorn.gpu_surface_update_geometry(&rt, geometry, segments[:], nil))
	expect_payload_revision(t, &rt, waveform, 1)
	expect_payload_revision(t, &rt, geometry, 1)

	// A producer that orders completions itself uses the explicit versioned API.
	newest := alicorn.GPU_Surface_Update_Revision(20)
	stale := alicorn.GPU_Surface_Update_Revision(19)
	testing.expect(t, alicorn.gpu_surface_update_versioned(&rt, waveform, newest, samples[:]))
	testing.expect(t, alicorn.gpu_surface_update_geometry_versioned(&rt, geometry, newest, segments[:], nil))
	testing.expect(t, !alicorn.gpu_surface_update_versioned(&rt, waveform, stale, nil))
	testing.expect(t, !alicorn.gpu_surface_update_geometry_versioned(&rt, geometry, newest, nil, nil))
	expect_payload_revision(t, &rt, waveform, newest)
	expect_payload_revision(t, &rt, geometry, newest)
}

expect_payload_revision :: proc(t: ^testing.T, rt: ^alicorn.Runtime, surface: alicorn.Node_ID,
	expected: alicorn.GPU_Surface_Update_Revision) {
	info, found := alicorn.gpu_surface_context(rt, surface)
	if testing.expect(t, found, "surface must still be retained") {
		testing.expect_value(t, info.payload_revision, expected)
	}
}
