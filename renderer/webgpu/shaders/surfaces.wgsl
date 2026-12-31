
struct View_Uniform {
	physical_size: vec2<f32>,
	origin_px: vec2<f32>,
};
@group(0) @binding(0) var<uniform> view: View_Uniform;
@group(1) @binding(0) var marker_texture: texture_2d<f32>;
@group(1) @binding(1) var marker_sampler: sampler;

struct Vertex_Input {
	@location(0) position: vec3<f32>,
	@location(1) color: vec4<f32>,
	@location(2) uv: vec2<f32>,
	@location(3) scale_origin: vec4<f32>,
	@location(4) opacity: f32,
	@location(5) shifted: vec2<f32>,
};
struct Vertex_Output {
	@builtin(position) position: vec4<f32>,
	@location(0) color: vec4<f32>,
	@location(1) uv: vec2<f32>,
};

@vertex fn vs_main(input: Vertex_Input) -> Vertex_Output {
	return place(input, vec2<f32>(0.0, 0.0));
}

// A part of a drawing on its way: how far it had to go and how fast it went, each times
// what is left of it now.
@vertex fn vs_shifting(input: Vertex_Input, @location(6) shift: vec4<f32>) -> Vertex_Output {
	return place(input, shift.xy * input.shifted.x + shift.zw * input.shifted.y);
}

fn place(input: Vertex_Input, away: vec2<f32>) -> Vertex_Output {
	var output: Vertex_Output;
	let physical = (input.position.xy + away) * input.scale_origin.xy + input.scale_origin.zw - view.origin_px;
	let top_left_ndc = physical / view.physical_size * 2.0 - vec2<f32>(1.0, 1.0);
	output.position = vec4<f32>(top_left_ndc.x, -top_left_ndc.y, input.position.z, 1.0);
	output.color = input.color;
	output.color.a *= input.opacity;
	output.uv = input.uv;
	return output;
}

@fragment fn fs_main(input: Vertex_Output) -> @location(0) vec4<f32> {
	return textureSample(marker_texture, marker_sampler, input.uv) * input.color;
}
