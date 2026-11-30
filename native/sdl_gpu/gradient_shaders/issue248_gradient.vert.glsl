#version 450

layout(set = 0, binding = 0) uniform VertexUniforms {
    mat4 proj_view;
    mat4 model;
} uniforms;

layout(location = 0) in vec3 input_position;
layout(location = 1) in vec4 input_color;
layout(location = 2) in vec2 input_uv;

layout(location = 0) out vec4 output_color;
layout(location = 1) out vec2 output_uv;

void main() {
    vec4 local_position = vec4(input_position.xy, 0.0, 1.0);
    gl_Position = uniforms.proj_view * (uniforms.model * local_position);
    output_color = input_color;
    output_uv = input_uv;
}
