#version 450

struct GradientRecord {
    uvec4 metadata;
    vec4 positions[2];
    vec4 colors[8];
};

// Gradient storage record layout is eight-byte-independent 16-byte lanes and
// matches Issue248_Gradient_GPU_Record and the WGSL storage declaration.
layout(std430, set = 3, binding = 0) readonly buffer GradientRecordBuffer {
    GradientRecord records[];
};

layout(location = 0) in vec4 input_color;
layout(location = 1) in vec2 input_uv;
layout(location = 0) out vec4 output_color;

float stop_position(uint record_index, uint stop_index) {
    return stop_index < 4u
        ? records[record_index].positions[0][stop_index]
        : records[record_index].positions[1][stop_index - 4u];
}

void main() {
    // A 1-based table ID is stored in color.r above the [0,1] range used by
    // ordinary surface colors. color.g identifies owner-relative radial UVs.
    uint gradient_index = input_color.r > 1.5
        ? uint(input_color.r) - 1u
        : 0u;
    if (gradient_index == 0u) {
        output_color = input_color;
        return;
    }

    uint record_index = gradient_index - 1u;
    uint count = min(records[record_index].metadata.x, 8u);
    if (count < 2u) {
        output_color = input_color;
        return;
    }

    bool radial = input_color.g > 0.5;
    float t = clamp(radial ? length(input_uv) : input_uv.x, 0.0, 1.0);
    uint right_index = count - 1u;
    for (uint index = 1u; index < count; ++index) {
        if (t <= stop_position(record_index, index)) {
            right_index = index;
            break;
        }
    }
    uint left_index = right_index - 1u;
    float left_position = stop_position(record_index, left_index);
    float right_position = stop_position(record_index, right_index);
    // Runtime validation guarantees strictly increasing stops. Keep direct
    // division so close-stop interpolation matches the CPU and Metal paths.
    float amount = clamp((t - left_position) / (right_position - left_position), 0.0, 1.0);
    vec4 color = mix(
        records[record_index].colors[left_index],
        records[record_index].colors[right_index],
        amount);
    output_color = vec4(color.rgb, color.a * input_color.a);
}
