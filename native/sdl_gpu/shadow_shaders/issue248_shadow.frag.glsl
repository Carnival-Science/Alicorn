#version 450

const float SHADOW_BOUNDARY_EPSILON = 0.0001;

struct ShadowRecord {
    vec4 source_bounds;
    vec4 corner_radii;
    vec4 effect;     // logical offset.xy, softness, strength
    vec4 color;      // sRGB color; alpha includes owner opacity
    vec4 scale_kind; // device scale.xy, 1=outer, 2=inner
};

// This std430 record is five float4 lanes (80 bytes), matching the Odin and
// WGSL Issue248_Shadow_GPU_Record layout.
layout(std430, set = 3, binding = 0) readonly buffer ShadowRecordBuffer {
    ShadowRecord records[];
};

layout(location = 0) in vec4 input_color;
layout(location = 1) in vec2 input_uv;
layout(location = 0) out vec4 output_color;

float rounded_rect_sdf(vec2 sample_position, ShadowRecord record) {
    vec2 local_position = sample_position - record.source_bounds.xy;
    vec2 half_size = record.source_bounds.zw * 0.5;
    float radius = record.corner_radii.x;
    if (local_position.x >= half_size.x) {
        radius = record.corner_radii.y;
        if (local_position.y >= half_size.y) { radius = record.corner_radii.z; }
    } else if (local_position.y >= half_size.y) {
        radius = record.corner_radii.w;
    }
    vec2 q = abs(local_position - half_size) - (half_size - vec2(radius));
    return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

void main() {
    uint shadow_index = uint(input_uv.y);
    if (shadow_index == 0u) {
        output_color = vec4(0.0);
        return;
    }

    ShadowRecord record = records[shadow_index - 1u];
    vec2 sample_position = gl_FragCoord.xy / record.scale_kind.xy;
    float source_distance = rounded_rect_sdf(sample_position, record);
    float shifted_distance = rounded_rect_sdf(sample_position - record.effect.xy, record);
    float softness = record.effect.z;
    if (softness <= 0.0) {
        output_color = vec4(0.0);
        return;
    }

    float distance = 0.0;
    if (record.scale_kind.z < 1.5) {
        // Exterior-only semantics: the owner face is painted after this layer
        // and deliberately occludes it, including for translucent owners.
        if (source_distance < -SHADOW_BOUNDARY_EPSILON) {
            output_color = vec4(0.0);
            return;
        }
        distance = max(shifted_distance, 0.0);
    } else {
        if (source_distance > SHADOW_BOUNDARY_EPSILON) {
            output_color = vec4(0.0);
            return;
        }
        distance = max(-shifted_distance, 0.0);
    }
    if (distance >= softness * 3.0) {
        output_color = vec4(0.0);
        return;
    }
    float normalized = distance / softness;
    float coverage = record.effect.w * exp(-0.5 * normalized * normalized);
    output_color = vec4(record.color.rgb, record.color.a * coverage);
}
