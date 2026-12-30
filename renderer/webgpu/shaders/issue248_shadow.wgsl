// Private issue #248 fragment-evaluated rounded-rectangle shadows.
// A compact record describes one owner-relative layer; each layer draws one
// bounded quad rather than six vertices for every covered device pixel.
struct View_Uniform {
	physical_size: vec2<f32>,
	origin_px: vec2<f32>,
};
const SHADOW_BOUNDARY_EPSILON: f32 = 0.0001;
@group(0) @binding(0) var<uniform> view: View_Uniform;

struct Shadow_Record {
	source_bounds: vec4<f32>,
	corner_radii: vec4<f32>, // top-left, top-right, bottom-right, bottom-left
	effect: vec4<f32>, // logical offset.xy, softness, strength
	color: vec4<f32>, // alpha includes owner opacity
	scale_kind: vec4<f32>, // device scale.xy, 1=outer, 2=inner
};
@group(1) @binding(0) var<storage, read> shadow_records: array<Shadow_Record>;

struct Vertex_Input {
	@location(0) position: vec3<f32>,
	@location(1) color: vec4<f32>,
	@location(2) uv: vec2<f32>,
	@location(3) translation: vec2<f32>,
};
struct Vertex_Output {
	@builtin(position) position: vec4<f32>,
	@location(0) field_position: vec2<f32>,
	@location(1) @interpolate(flat) shadow_index: u32,
};

@vertex fn vs_main(input: Vertex_Input) -> Vertex_Output {
	var output: Vertex_Output;
	let clip_position = input.position.xy + input.translation - view.origin_px;
	let top_left_ndc = clip_position / view.physical_size * 2.0 - vec2<f32>(1.0, 1.0);
	output.position = vec4<f32>(top_left_ndc.x, -top_left_ndc.y, input.position.z, 1.0);
	// The records do not hold the translation, so that a moving surface uploads none.
	// Measure where the surface was laid out.
	output.field_position = input.position.xy;
	output.shadow_index = u32(input.uv.y);
	return output;
}

fn rounded_rect_sdf(point: vec2<f32>, record: Shadow_Record) -> f32 {
	let bounds = record.source_bounds;
	let local = point - bounds.xy;
	let half_size = bounds.zw * 0.5;
	var radius = record.corner_radii.x;
	if local.x >= half_size.x {
		radius = record.corner_radii.y;
		if local.y >= half_size.y { radius = record.corner_radii.z; }
	} else if local.y >= half_size.y {
		radius = record.corner_radii.w;
	}
	let q = abs(local - half_size) - (half_size - vec2<f32>(radius));
	let outside = length(max(q, vec2<f32>(0.0)));
	let inside = min(max(q.x, q.y), 0.0);
	return outside + inside - radius;
}

@fragment fn fs_main(input: Vertex_Output) -> @location(0) vec4<f32> {
	if input.shadow_index == 0u { return vec4<f32>(0.0); }
	let record = shadow_records[input.shadow_index - 1u];
	let point = input.field_position / record.scale_kind.xy;
	let source_distance = rounded_rect_sdf(point, record);
	let shifted_distance = rounded_rect_sdf(point - record.effect.xy, record);
	let softness = record.effect.z;
	if softness <= 0.0 { return vec4<f32>(0.0); }
	var distance = 0.0;
	if record.scale_kind.z < 1.5 {
		// Exterior-only shadow: the surface face is painted afterward and
		// deliberately occludes this layer even when that face is translucent.
		if source_distance < -SHADOW_BOUNDARY_EPSILON { return vec4<f32>(0.0); }
		distance = max(shifted_distance, 0.0);
	} else {
		if source_distance > SHADOW_BOUNDARY_EPSILON { return vec4<f32>(0.0); }
		distance = max(-shifted_distance, 0.0);
	}
	if distance >= softness * 3.0 { return vec4<f32>(0.0); }
	let normalized = distance / softness;
	let coverage = record.effect.w * exp(-0.5 * normalized * normalized);
	return vec4<f32>(record.color.rgb, record.color.a * coverage);
}
