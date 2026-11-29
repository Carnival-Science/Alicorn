struct View_Uniform {
	physical_size: vec2<f32>,
	origin_px: vec2<f32>,
};
@group(0) @binding(0) var<uniform> view: View_Uniform;

struct Vertex_Input {
	@location(0) position: vec3<f32>,
	@location(1) color: vec4<f32>,
	@location(2) uv: vec2<f32>,
	@location(3) translation: vec2<f32>,
};
struct Vertex_Output {
	@builtin(position) position: vec4<f32>,
	@location(0) t: f32,
};

@vertex fn vs_main(input: Vertex_Input) -> Vertex_Output {
	var output: Vertex_Output;
	let local_position = input.position.xy + input.translation - view.origin_px;
	let top_left_ndc = local_position / view.physical_size * 2.0 - vec2<f32>(1.0, 1.0);
	output.position = vec4<f32>(top_left_ndc.x, -top_left_ndc.y, input.position.z, 1.0);
	output.t = input.uv.x;
	return output;
}

// The close-stop test samples near 0.5, whose f32 exponent and sign are known.
// Store the exact raster-interpolated sample in RGB8 with alpha fixed at one.
@fragment fn fs_main(input: Vertex_Output) -> @location(0) vec4<f32> {
	let bits = bitcast<u32>(input.t);
	let bytes = vec3<u32>(bits & 255u, (bits >> 8u) & 255u, (bits >> 16u) & 255u);
	return vec4<f32>(vec3<f32>(bytes) / 255.0, 1.0);
}
