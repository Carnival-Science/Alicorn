package alicorn

GPU_Fence :: distinct u64
GPU_Command_Buffer :: distinct u64

GPU_Backend :: struct {
	next_command: GPU_Command_Buffer,
	next_fence: GPU_Fence,
	completed_fence: GPU_Fence,
	command_open: bool,
	submitted: map[GPU_Fence]bool,
	retirement_queue: [dynamic]GPU_Fence,
	resource_replacements: u64,
	resource_retirements: u64,
}

// gpu_surface_update is the explicit high-frequency update path. The sample
// slice is copied into runtime-owned storage before this procedure returns;
// no application pointer is retained. It deliberately does not invalidate
// the procedural root or queue ordinary layout/paint work. Inputs larger than
// GPU_SURFACE_MAX_WAVEFORM_SAMPLES are rejected atomically; the native backend
// emits one background quad and one six-vertex segment per adjacent pair.
GPU_SURFACE_UPDATE_REVISION_MAX :: u64(0xFFFF_FFFF_FFFF_FFFF)
GPU_SURFACE_MAX_IMAGES :: 256

// GPU_Surface_Image is a borrowed reference to a Runtime-owned image resource.
// bounds are local logical units within the declaring custom surface.
GPU_Surface_Image :: struct {
	image: Image_Handle,
	bounds: Rect,
	opacity: f32,
}

gpu_surface_image :: proc(image: Image_Handle, bounds: Rect, opacity: f32 = 1) -> GPU_Surface_Image {
	return GPU_Surface_Image{image, bounds, opacity}
}

gpu_surface_next_payload_revision :: proc(current: GPU_Surface_Update_Revision) -> (next: GPU_Surface_Update_Revision, ok: bool) {
	value := u64(current)
	if value == GPU_SURFACE_UPDATE_REVISION_MAX { return 0, false }
	return GPU_Surface_Update_Revision(value+1), true
}

gpu_surface_payload_node :: proc(rt: ^Runtime, id: Node_ID) -> (^Node, bool) {
	if rt == nil { return nil, false }
	node, ok := rt.nodes[id]
	if !ok || node == nil || !node.active || node.kind != .Custom_Surface { return nil, false }
	// A canvas is drawn by its description only.
	if node.surface_kind == .Drawing { return nil, false }
	return node, true
}

gpu_surface_image_layers_destroy :: proc(rt: ^Runtime, id: Node_ID) {
	if rt == nil { return }
	if layers, ok := rt.gpu_surface_images[id]; ok {
		delete(layers)
		delete_key(&rt.gpu_surface_images, id)
	}
}

gpu_surface_point_markers_destroy :: proc(rt: ^Runtime, id: Node_ID) {
	if rt == nil { return }
	if markers, ok := rt.gpu_surface_point_markers[id]; ok {
		delete(markers)
		delete_key(&rt.gpu_surface_point_markers, id)
	}
}

gpu_surface_point_markers_resolve :: proc(rt: ^Runtime, id: Node_ID) -> []GPU_Surface_Point_Marker {
	if rt == nil { return nil }
	if markers, ok := rt.gpu_surface_point_markers[id]; ok { return markers[:] }
	return nil
}

gpu_surface_point_markers_replace :: proc(rt: ^Runtime, id: Node_ID, source: []GPU_Surface_Point_Marker) -> bool {
	// Rect-only updates are the common waveform case. Release the previous
	// marker payload without allocating a fresh empty container on every
	// commit, so a settled surface does no per-update allocation work.
	if len(source) == 0 {
		gpu_surface_point_markers_destroy(rt, id)
		return true
	}
	owned := make([dynamic]GPU_Surface_Point_Marker, 0, len(source), allocator=rt.persistent_allocator)
	if owned == nil { return false }
	for marker in source { append(&owned, marker) }
	gpu_surface_point_markers_destroy(rt, id)
	rt.gpu_surface_point_markers[id] = owned
	return true
}

gpu_surface_stroke_path_destroy :: proc(rt: ^Runtime, id: Node_ID) {
	if rt == nil { return }
	if path, ok := rt.gpu_surface_stroke_paths[id]; ok {
		delete(path.points)
		delete_key(&rt.gpu_surface_stroke_paths, id)
	}
}

gpu_surface_stroke_path_resolve :: proc(rt: ^Runtime, id: Node_ID) -> GPU_Surface_Stroke_Path {
	if rt == nil { return {} }
	if path, ok := rt.gpu_surface_stroke_paths[id]; ok {
		return GPU_Surface_Stroke_Path{points=path.points[:], thickness=path.thickness, color=path.color}
	}
	return {}
}

gpu_surface_stroke_path_copy :: proc(
	rt: ^Runtime,
	source: GPU_Surface_Stroke_Path,
) -> (owned: GPU_Surface_Retained_Stroke_Path, ok: bool) {
	if len(source.points) == 0 { return {}, true }
	owned.points = make([dynamic]GPU_Surface_Point, 0, len(source.points), allocator=rt.persistent_allocator)
	if owned.points == nil { return {}, false }
	for point in source.points { append(&owned.points, point) }
	owned.thickness = source.thickness
	owned.color = source.color
	return owned, true
}

gpu_surface_stroke_path_commit :: proc(rt: ^Runtime, id: Node_ID, owned: GPU_Surface_Retained_Stroke_Path) {
	gpu_surface_stroke_path_destroy(rt, id)
	if len(owned.points) > 1 {
		rt.gpu_surface_stroke_paths[id] = owned
	} else if len(owned.points) > 0 {
		delete(owned.points)
	}
}

gpu_surface_update_images :: proc(rt: ^Runtime, id: Node_ID, images: []GPU_Surface_Image) -> bool {
	node, ok := gpu_surface_payload_node(rt, id)
	if !ok || len(images) > GPU_SURFACE_MAX_IMAGES { return false }
	for layer in images {
		if _, image_ok := image_resolve(rt, layer.image); !image_ok ||
			!gpu_surface_geometry_scalar_valid(layer.bounds.x) || !gpu_surface_geometry_scalar_valid(layer.bounds.y) ||
			!gpu_surface_geometry_scalar_valid(layer.bounds.w) || !gpu_surface_geometry_scalar_valid(layer.bounds.h) ||
			layer.bounds.w <= 0 || layer.bounds.h <= 0 ||
			layer.opacity < 0 || layer.opacity > 1 || layer.opacity != layer.opacity {
			return false
		}
	}
	revision, revision_ok := gpu_surface_next_payload_revision(node.surface_payload_revision)
	if !revision_ok { return false }
	owned := make([dynamic]GPU_Surface_Image, 0, len(images), allocator=rt.persistent_allocator)
	if owned == nil && len(images) > 0 { return false }
	for layer in images { append(&owned, layer) }
	gpu_surface_image_layers_destroy(rt, id)
	if len(owned) > 0 { rt.gpu_surface_images[id] = owned }
	gpu_surface_note_payload_commit(rt, id, revision, "custom surface image layers replaced", false)
	dirty_set(&node.dirty, .Paint, true)
	queue_paint(rt, id)
	request_presentation_for_node(rt, id, "custom surface image layers changed")
	return true
}

gpu_surface_note_payload_commit :: proc(rt: ^Runtime, id: Node_ID, revision: GPU_Surface_Update_Revision, reason: string, geometry: bool) {
	node, ok := rt.nodes[id]
	if !ok || node == nil { return }
	node.surface_payload_revision = revision
	rt.surface_frame_pending = true
	rt.presentation_pending = true
	presentation_output_mark_node_dirty(rt, id)
	presentation_publish(rt, {.Surface})
	rt.stats.surface_updates += 1
	if geometry { rt.stats.surface_geometry_updates += 1 }
	record_trace_literal(rt, .Invalidation, id, reason)
	note_submission_cause(rt, trace_current_cause(rt))
}

gpu_surface_update :: proc(rt: ^Runtime, id: Node_ID, samples: []f32) -> bool {
	node, ok := gpu_surface_payload_node(rt, id)
	if !ok || len(samples) > GPU_SURFACE_MAX_WAVEFORM_SAMPLES { return false }
	revision, revision_ok := gpu_surface_next_payload_revision(node.surface_payload_revision)
	if !revision_ok { return false }
	clear(&node.surface_samples)
	clear(&node.surface_segments)
	gpu_surface_stroke_path_destroy(rt, id)
	clear(&node.surface_circles)
	clear(&node.surface_rectangles)
	gpu_surface_point_markers_destroy(rt, id)
	for sample in samples { append(&node.surface_samples, sample) }
	node.surface_geometry_active = false
	gpu_surface_note_payload_commit(rt, id, revision, "GPU waveform payload replaced", false)
	return true
}

// gpu_surface_update_versioned is for producers that need latest-wins ordering.
// Marshal calls onto the runtime's owning/UI thread. Revisions must be strictly
// greater than the currently retained payload revision; equal and stale
// updates are rejected.
gpu_surface_update_versioned :: proc(rt: ^Runtime, id: Node_ID, revision: GPU_Surface_Update_Revision, samples: []f32) -> bool {
	node, ok := gpu_surface_payload_node(rt, id)
	if !ok { return false }
	if u64(revision) <= u64(node.surface_payload_revision) {
		rt.stats.surface_stale_update_rejections += 1
		return false
	}
	if len(samples) > GPU_SURFACE_MAX_WAVEFORM_SAMPLES { return false }
	clear(&node.surface_samples)
	clear(&node.surface_segments)
	gpu_surface_stroke_path_destroy(rt, id)
	clear(&node.surface_circles)
	clear(&node.surface_rectangles)
	gpu_surface_point_markers_destroy(rt, id)
	for sample in samples { append(&node.surface_samples, sample) }
	node.surface_geometry_active = false
	gpu_surface_note_payload_commit(rt, id, revision, "versioned GPU waveform payload replaced", false)
	return true
}

gpu_surface_geometry_scalar_valid :: proc(value: f32) -> bool {
	// Comparisons reject NaN and infinity while keeping this validation
	// independent of backend math helpers.
	return value == value && value >= -10_000_000 && value <= 10_000_000
}

gpu_surface_geometry_color_valid :: proc(color: Color) -> bool {
	return color.r >= 0 && color.r <= 1 && color.g >= 0 && color.g <= 1 && color.b >= 0 && color.b <= 1 && color.a >= 0 && color.a <= 1
}

gpu_surface_geometry_valid :: proc(
	segments: []GPU_Surface_Line_Segment,
	circles: []GPU_Surface_Filled_Circle,
	rectangles: []GPU_Surface_Filled_Rectangle,
	point_markers: []GPU_Surface_Point_Marker,
) -> bool {
	for segment in segments {
		if !gpu_surface_geometry_scalar_valid(segment.start.x) || !gpu_surface_geometry_scalar_valid(segment.start.y) ||
		   !gpu_surface_geometry_scalar_valid(segment.end.x) || !gpu_surface_geometry_scalar_valid(segment.end.y) ||
		   !gpu_surface_geometry_scalar_valid(segment.thickness) || segment.thickness <= 0 ||
		   !gpu_surface_geometry_color_valid(segment.color) {
			return false
		}
	}
	for circle in circles {
		if !gpu_surface_geometry_scalar_valid(circle.center.x) || !gpu_surface_geometry_scalar_valid(circle.center.y) ||
		   !gpu_surface_geometry_scalar_valid(circle.radius) || circle.radius <= 0 ||
		   !gpu_surface_geometry_color_valid(circle.color) {
			return false
		}
	}
	for marker in point_markers {
		if !gpu_surface_geometry_scalar_valid(marker.center.x) || !gpu_surface_geometry_scalar_valid(marker.center.y) ||
		   !gpu_surface_geometry_scalar_valid(marker.diameter) || marker.diameter <= 0 ||
		   !gpu_surface_geometry_color_valid(marker.color) {
			return false
		}
	}
	for rectangle in rectangles {
		if !gpu_surface_geometry_scalar_valid(rectangle.bounds.x) ||
			!gpu_surface_geometry_scalar_valid(rectangle.bounds.y) ||
			!gpu_surface_geometry_scalar_valid(rectangle.bounds.w) ||
			!gpu_surface_geometry_scalar_valid(rectangle.bounds.h) ||
			rectangle.bounds.w <= 0 || rectangle.bounds.h <= 0 ||
			!gpu_surface_geometry_color_valid(rectangle.color) {
			return false
		}
	}
	return true
}

GPU_Surface_Stroke_Path_Vertex_Count :: proc(point_count: int) -> int {
	if point_count < 2 { return 0 }
	segment_count := point_count-1
	if segment_count > (GPU_SURFACE_MAX_VERTICES-GPU_SURFACE_STROKE_PATH_CAP_VERTICES)/GPU_SURFACE_STROKE_PATH_SEGMENT_VERTICES {
		return -1
	}
	return segment_count*GPU_SURFACE_STROKE_PATH_SEGMENT_VERTICES + GPU_SURFACE_STROKE_PATH_CAP_VERTICES
}

gpu_surface_geometry_fits :: proc(segment_count, circle_count, rectangle_count, point_marker_count: int) -> bool {
	if segment_count < 0 || circle_count < 0 || rectangle_count < 0 || point_marker_count < 0 || GPU_SURFACE_MAX_VERTICES < 0 { return false }
	remaining := GPU_SURFACE_MAX_VERTICES
	if segment_count > remaining / 6 { return false }
	remaining -= segment_count * 6
	if rectangle_count > remaining / GPU_SURFACE_RECTANGLE_VERTICES { return false }
	remaining -= rectangle_count * GPU_SURFACE_RECTANGLE_VERTICES
	circle_vertices := GPU_SURFACE_CIRCLE_SEGMENTS * 3
	if circle_count > remaining / circle_vertices { return false }
	remaining -= circle_count * circle_vertices
	return point_marker_count <= remaining / GPU_SURFACE_POINT_MARKER_VERTICES
}

gpu_surface_geometry_fits_with_stroke_path :: proc(
	segment_count, circle_count, rectangle_count, point_marker_count: int,
	stroke_point_count: int,
) -> bool {
	if !gpu_surface_geometry_fits(segment_count, circle_count, rectangle_count, point_marker_count) { return false }
	stroke_vertices := GPU_Surface_Stroke_Path_Vertex_Count(stroke_point_count)
	if stroke_vertices < 0 { return false }
	used := segment_count*6 + circle_count*GPU_SURFACE_CIRCLE_SEGMENTS*3 +
		rectangle_count*GPU_SURFACE_RECTANGLE_VERTICES + point_marker_count*GPU_SURFACE_POINT_MARKER_VERTICES
	return stroke_vertices <= GPU_SURFACE_MAX_VERTICES-used
}

gpu_surface_stroke_path_valid :: proc(path: GPU_Surface_Stroke_Path) -> bool {
	if len(path.points) == 0 { return true }
	if len(path.points) < 2 || GPU_Surface_Stroke_Path_Vertex_Count(len(path.points)) < 0 ||
		!gpu_surface_geometry_scalar_valid(path.thickness) || path.thickness <= 0 ||
		!gpu_surface_geometry_color_valid(path.color) {
		return false
	}
	for index in 0..<len(path.points) {
		point := path.points[index]
		if !gpu_surface_geometry_scalar_valid(point.x) || !gpu_surface_geometry_scalar_valid(point.y) { return false }
		if index > 0 {
			previous := path.points[index-1]
			if point.x == previous.x && point.y == previous.y { return false }
		}
	}
	return true
}

// gpu_surface_update_geometry copies surface-local logical geometry into the
// runtime's persistent allocator and assigns its own monotonic payload
// revision. Invalid primitives and meshes exceeding GPU_SURFACE_MAX_VERTICES
// return false without replacing the currently displayed payload. Colors are
// normalized RGBA; segment thickness and circle radius are positive logical
// units. Circles are rendered as deterministic 16-triangle fans.
gpu_surface_update_geometry :: proc(
	rt: ^Runtime,
	id: Node_ID,
	segments: []GPU_Surface_Line_Segment,
	circles: []GPU_Surface_Filled_Circle,
) -> bool {
	return gpu_surface_update_geometry_with_rectangles_and_markers(rt, id, nil, segments, circles, nil)
}

gpu_surface_update_geometry_with_markers :: proc(
	rt: ^Runtime,
	id: Node_ID,
	segments: []GPU_Surface_Line_Segment,
	circles: []GPU_Surface_Filled_Circle,
	point_markers: []GPU_Surface_Point_Marker,
) -> bool {
	return gpu_surface_update_geometry_with_rectangles_and_markers(rt, id, nil, segments, circles, point_markers)
}

// gpu_surface_update_geometry_with_rectangles atomically replaces all
// renderer-neutral geometry payloads. The shared GPU_SURFACE_MAX_VERTICES
// limit counts every emitted vertex. Rectangles are retained in supplied
// order and paint beneath all segments and circles in the same payload.
gpu_surface_update_geometry_with_rectangles :: proc(
	rt: ^Runtime,
	id: Node_ID,
	rectangles: []GPU_Surface_Filled_Rectangle,
	segments: []GPU_Surface_Line_Segment,
	circles: []GPU_Surface_Filled_Circle,
) -> bool {
	return gpu_surface_update_geometry_with_rectangles_and_markers(rt, id, rectangles, segments, circles, nil)
}

// Compact round markers use one masked quad (six vertices each). Filled
// circles retain their existing 16-triangle shape quality.
gpu_surface_update_geometry_with_rectangles_and_markers :: proc(
	rt: ^Runtime,
	id: Node_ID,
	rectangles: []GPU_Surface_Filled_Rectangle,
	segments: []GPU_Surface_Line_Segment,
	circles: []GPU_Surface_Filled_Circle,
	point_markers: []GPU_Surface_Point_Marker,
	stroke_path: GPU_Surface_Stroke_Path = {},
) -> bool {
	node, ok := gpu_surface_payload_node(rt, id)
	if !ok { return false }
	if !gpu_surface_stroke_path_valid(stroke_path) { return false }
	if !gpu_surface_geometry_fits_with_stroke_path(
		len(segments), len(circles), len(rectangles), len(point_markers), len(stroke_path.points),
	) {
		rt.stats.surface_geometry_overflow_rejections += 1
		return false
	}
	if !gpu_surface_geometry_valid(segments, circles, rectangles, point_markers) { return false }
	revision, revision_ok := gpu_surface_next_payload_revision(node.surface_payload_revision)
	if !revision_ok { return false }
	owned_stroke_path, stroke_copy_ok := gpu_surface_stroke_path_copy(rt, stroke_path)
	if !stroke_copy_ok { return false }
	if !gpu_surface_point_markers_replace(rt, id, point_markers) {
		delete(owned_stroke_path.points)
		return false
	}
	gpu_surface_stroke_path_commit(rt, id, owned_stroke_path)
	clear(&node.surface_segments)
	clear(&node.surface_circles)
	clear(&node.surface_rectangles)
	clear(&node.surface_samples)
	for segment in segments { append(&node.surface_segments, segment) }
	for circle in circles { append(&node.surface_circles, circle) }
	for rectangle in rectangles { append(&node.surface_rectangles, rectangle) }
	node.surface_geometry_active = true
	gpu_surface_note_payload_commit(rt, id, revision, "GPU geometry payload replaced", true)
	return true
}

// gpu_surface_update_geometry_with_rectangles_and_stroke_path atomically
// replaces a retained geometry surface with ordinary primitives and one
// connected antialiased stroke. The path point slice is copied before return.
gpu_surface_update_geometry_with_rectangles_and_stroke_path :: proc(
	rt: ^Runtime,
	id: Node_ID,
	rectangles: []GPU_Surface_Filled_Rectangle,
	segments: []GPU_Surface_Line_Segment,
	circles: []GPU_Surface_Filled_Circle,
	stroke_path: GPU_Surface_Stroke_Path,
	point_markers: []GPU_Surface_Point_Marker = nil,
) -> bool {
	return gpu_surface_update_geometry_with_rectangles_and_markers(
		rt, id, rectangles, segments, circles, point_markers, stroke_path,
	)
}

// gpu_surface_update_geometry_versioned provides strict freshness ordering for
// advanced producers. Marshal calls onto the runtime's owning/UI thread.
// Invalid or stale input never replaces the currently displayed geometry.
gpu_surface_update_geometry_versioned :: proc(
	rt: ^Runtime,
	id: Node_ID,
	revision: GPU_Surface_Update_Revision,
	segments: []GPU_Surface_Line_Segment,
	circles: []GPU_Surface_Filled_Circle,
) -> bool {
	return gpu_surface_update_geometry_versioned_with_rectangles_and_markers(rt, id, revision, nil, segments, circles, nil)
}

gpu_surface_update_geometry_versioned_with_markers :: proc(
	rt: ^Runtime,
	id: Node_ID,
	revision: GPU_Surface_Update_Revision,
	segments: []GPU_Surface_Line_Segment,
	circles: []GPU_Surface_Filled_Circle,
	point_markers: []GPU_Surface_Point_Marker,
) -> bool {
	return gpu_surface_update_geometry_versioned_with_rectangles_and_markers(rt, id, revision, nil, segments, circles, point_markers)
}

gpu_surface_update_geometry_versioned_with_rectangles :: proc(
	rt: ^Runtime,
	id: Node_ID,
	revision: GPU_Surface_Update_Revision,
	rectangles: []GPU_Surface_Filled_Rectangle,
	segments: []GPU_Surface_Line_Segment,
	circles: []GPU_Surface_Filled_Circle,
) -> bool {
	return gpu_surface_update_geometry_versioned_with_rectangles_and_markers(rt, id, revision, rectangles, segments, circles, nil)
}

gpu_surface_update_geometry_versioned_with_rectangles_and_markers :: proc(
	rt: ^Runtime,
	id: Node_ID,
	revision: GPU_Surface_Update_Revision,
	rectangles: []GPU_Surface_Filled_Rectangle,
	segments: []GPU_Surface_Line_Segment,
	circles: []GPU_Surface_Filled_Circle,
	point_markers: []GPU_Surface_Point_Marker,
	stroke_path: GPU_Surface_Stroke_Path = {},
) -> bool {
	node, ok := gpu_surface_payload_node(rt, id)
	if !ok { return false }
	if u64(revision) <= u64(node.surface_payload_revision) {
		rt.stats.surface_stale_update_rejections += 1
		return false
	}
	if !gpu_surface_stroke_path_valid(stroke_path) { return false }
	if !gpu_surface_geometry_fits_with_stroke_path(
		len(segments), len(circles), len(rectangles), len(point_markers), len(stroke_path.points),
	) {
		rt.stats.surface_geometry_overflow_rejections += 1
		return false
	}
	if !gpu_surface_geometry_valid(segments, circles, rectangles, point_markers) { return false }
	owned_stroke_path, stroke_copy_ok := gpu_surface_stroke_path_copy(rt, stroke_path)
	if !stroke_copy_ok { return false }
	if !gpu_surface_point_markers_replace(rt, id, point_markers) {
		delete(owned_stroke_path.points)
		return false
	}
	gpu_surface_stroke_path_commit(rt, id, owned_stroke_path)
	clear(&node.surface_segments)
	clear(&node.surface_circles)
	clear(&node.surface_rectangles)
	clear(&node.surface_samples)
	for segment in segments { append(&node.surface_segments, segment) }
	for circle in circles { append(&node.surface_circles, circle) }
	for rectangle in rectangles { append(&node.surface_rectangles, rectangle) }
	node.surface_geometry_active = true
	gpu_surface_note_payload_commit(rt, id, revision, "versioned GPU geometry payload replaced", true)
	return true
}

gpu_surface_update_geometry_versioned_with_rectangles_and_stroke_path :: proc(
	rt: ^Runtime,
	id: Node_ID,
	revision: GPU_Surface_Update_Revision,
	rectangles: []GPU_Surface_Filled_Rectangle,
	segments: []GPU_Surface_Line_Segment,
	circles: []GPU_Surface_Filled_Circle,
	stroke_path: GPU_Surface_Stroke_Path,
	point_markers: []GPU_Surface_Point_Marker = nil,
) -> bool {
	return gpu_surface_update_geometry_versioned_with_rectangles_and_markers(
		rt, id, revision, rectangles, segments, circles, point_markers, stroke_path,
	)
}

// gpu_surface_clear explicitly removes the last retained waveform, geometry,
// and image-layer payload while keeping the surface node and its declared
// kind/background alive. An already-empty surface is a no-op.
gpu_surface_clear :: proc(rt: ^Runtime, id: Node_ID) -> bool {
	if rt == nil { return false }
	node, ok := gpu_surface_payload_node(rt, id)
	if !ok { return false }
	image_layers_changed := false
	if layers, found := rt.gpu_surface_images[id]; found && len(layers) > 0 { image_layers_changed = true }
	stroke_path := gpu_surface_stroke_path_resolve(rt, id)
	if len(node.surface_samples) == 0 && len(node.surface_segments) == 0 && len(stroke_path.points) == 0 && len(node.surface_circles) == 0 && len(gpu_surface_point_markers_resolve(rt, id)) == 0 && len(node.surface_rectangles) == 0 && !image_layers_changed { return false }
	revision, revision_ok := gpu_surface_next_payload_revision(node.surface_payload_revision)
	if !revision_ok { return false }
	clear(&node.surface_samples)
	clear(&node.surface_segments)
	gpu_surface_stroke_path_destroy(rt, id)
	clear(&node.surface_circles)
	clear(&node.surface_rectangles)
	gpu_surface_point_markers_destroy(rt, id)
	if image_layers_changed { gpu_surface_image_layers_destroy(rt, id) }
	node.surface_geometry_active = node.surface_kind == .Geometry
	node.surface_payload_revision = revision
	rt.surface_frame_pending = true
	rt.presentation_pending = true
	presentation_output_mark_node_dirty(rt, id)
	presentation_publish(rt, {.Surface})
	rt.stats.surface_updates += 1
	rt.stats.surface_clear_count += 1
	if node.surface_kind == .Geometry { rt.stats.surface_geometry_updates += 1 }
	record_trace_literal(rt, .Invalidation, id, "GPU surface payload explicitly cleared")
	note_submission_cause(rt, trace_current_cause(rt))
	if image_layers_changed {
		dirty_set(&node.dirty, .Paint, true)
		queue_paint(rt, id)
		request_presentation_for_node(rt, id, "custom surface image layers cleared")
	}
	return true
}

gpu_surface_context :: proc(rt: ^Runtime, id: Node_ID) -> (ctx: GPU_Surface_Context, ok: bool) {
	node, found := rt.nodes[id]
	if !found || node == nil || !node.active || node.kind != .Custom_Surface {
		return ctx, false
	}
	geometry := layout_node_finalized_geometry(rt, id)
	ctx = GPU_Surface_Context{
		logical_bounds=node.bounds,
		pixel_width=node.surface_pixel_width,
		pixel_height=node.surface_pixel_height,
		dpi_scale=node.surface_dpi_scale,
		clip=rect_intersection(geometry.clip, geometry.bounds),
		payload_revision=node.surface_payload_revision,
	}
	if node.surface_geometry_active || node.surface_kind == .Geometry {
		ctx.pixel_width = int(node.bounds.w * node.surface_dpi_scale + 0.5)
		ctx.pixel_height = int(node.bounds.h * node.surface_dpi_scale + 0.5)
		if ctx.pixel_width < 0 { ctx.pixel_width = 0 }
		if ctx.pixel_height < 0 { ctx.pixel_height = 0 }
	}
	return ctx, true
}

gpu_surface_needs_frame :: proc(rt: ^Runtime) -> bool {
	return rt.surface_frame_pending
}

gpu_surface_frame_consumed :: proc(rt: ^Runtime) {
	if rt.surface_frame_pending {
		rt.surface_frame_pending = false
		rt.stats.surface_frames_consumed += 1
	}
}

new_gpu_backend :: proc() -> GPU_Backend {
	return GPU_Backend{submitted=make(map[GPU_Fence]bool), retirement_queue=make([dynamic]GPU_Fence, 0)}
}

gpu_begin_commands :: proc(gpu: ^GPU_Backend) -> GPU_Command_Buffer {
	if gpu.command_open {
		return 0
	}
	gpu.next_command += 1
	if gpu.next_command == 0 { gpu.next_command = 1 }
	gpu.command_open = true
	return gpu.next_command
}

gpu_submit :: proc(gpu: ^GPU_Backend, command: GPU_Command_Buffer) -> GPU_Fence {
	if !gpu.command_open || command == 0 || command != gpu.next_command {
		return 0
	}
	gpu.next_fence += 1
	if gpu.next_fence == 0 { gpu.next_fence = 1 }
	gpu.submitted[gpu.next_fence] = true
	append(&gpu.retirement_queue, gpu.next_fence)
	gpu.command_open = false
	return gpu.next_fence
}

gpu_retire_completed :: proc(gpu: ^GPU_Backend, completed: GPU_Fence) -> int {
	retired: int = 0
	write: int = 0
	for read := 0; read < len(gpu.retirement_queue); read += 1 {
		fence := gpu.retirement_queue[read]
		if fence <= completed && gpu.submitted[fence] {
			delete_key(&gpu.submitted, fence)
			retired += 1
			gpu.resource_retirements += 1
			if fence > gpu.completed_fence { gpu.completed_fence = fence }
		} else {
			gpu.retirement_queue[write] = fence
			write += 1
		}
	}
	for len(gpu.retirement_queue) > write { pop(&gpu.retirement_queue) }
	return retired
}

gpu_replace_resource :: proc(gpu: ^GPU_Backend, in_flight_fence: GPU_Fence) {
	// A resource is queued behind the fence that references it. The backend must
	// not destroy the old resource at node-retirement time.
	gpu.resource_replacements += 1
	if in_flight_fence != 0 && in_flight_fence > gpu.completed_fence {
		gpu.submitted[in_flight_fence] = true
	}
}
