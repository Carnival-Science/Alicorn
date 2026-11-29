struct View_Uniform {
	physical_size: vec2<f32>,
	origin_px: vec2<f32>,
};
@group(0) @binding(0) var<uniform> view: View_Uniform;

struct Gradient_Record {
	metadata: vec4<u32>,
	positions0: vec4<f32>,
	positions1: vec4<f32>,
	colors: array<vec4<f32>, 8>,
};
@group(1) @binding(0) var<storage, read> gradient_records: array<Gradient_Record>;

struct Vertex_Input {
	@location(0) position: vec3<f32>,
	@location(1) color: vec4<f32>,
	@location(2) uv: vec2<f32>,
	@location(3) translation: vec2<f32>,
};
struct Vertex_Output {
	@builtin(position) position: vec4<f32>,
	@location(0) color: vec4<f32>,
	@location(1) t: f32,
	@location(2) @interpolate(flat) gradient_index: u32,
};

@vertex fn vs_main(input: Vertex_Input) -> Vertex_Output {
	var output: Vertex_Output;
	let local_position = input.position.xy + input.translation - view.origin_px;
	let top_left_ndc = local_position / view.physical_size * 2.0 - vec2<f32>(1.0, 1.0);
	output.position = vec4<f32>(top_left_ndc.x, -top_left_ndc.y, input.position.z, 1.0);
	output.color = input.color;
	output.t = input.uv.x;
	// Non-gradient mesh vertices use the historical UV value 0.5, which
	// truncates to table index zero. Opt-in multi-stop vertices carry 1-based IDs.
	output.gradient_index = u32(input.uv.y);
	return output;
}

fn stop_position(record: Gradient_Record, index: u32) -> f32 {
	if index < 4u { return record.positions0[index]; }
	return record.positions1[index-4u];
}

@fragment fn fs_main(input: Vertex_Output) -> @location(0) vec4<f32> {
	if input.gradient_index == 0u { return input.color; }
	let record = gradient_records[input.gradient_index-1u];
	let count = min(record.metadata.x, 8u);
	if count < 2u { return input.color; }
	let t = clamp(input.t, 0.0, 1.0);
	var right_index = count-1u;
	for (var index = 1u; index < count; index += 1u) {
		if t <= stop_position(record, index) {
			right_index = index;
			break;
		}
	}
	let left_index = right_index-1u;
	let left_position = stop_position(record, left_index);
	let right_position = stop_position(record, right_index);
	// Runtime validation requires strictly increasing stop positions, so the
	// positive interval is safe to divide directly, matching the CPU reference.
	let amount = clamp((t-left_position)/(right_position-left_position), 0.0, 1.0);
	let color = mix(record.colors[left_index], record.colors[right_index], amount);
	return vec4<f32>(color.rgb, color.a*input.color.a);
}
