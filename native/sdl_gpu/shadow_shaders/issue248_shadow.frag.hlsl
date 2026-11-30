static const float SHADOW_BOUNDARY_EPSILON = 0.0001;

struct ShadowRecord {
    float4 source_bounds;
    float4 corner_radii;
    float4 effect;     // logical offset.xy, softness, strength
    float4 color;      // sRGB color; alpha includes owner opacity
    float4 scale_kind; // device scale.xy, 1=outer, 2=inner
};

// Fragment storage buffer 0 maps to t0 / space2 in SDL_GPU's HLSL convention.
StructuredBuffer<ShadowRecord> records : register(t0, space2);

struct Input {
    // Keep the pixel input hardware signature aligned with the shared solid
    // vertex shader used by gradient and shadow draws.
    float4 position : SV_Position;
    float4 color : TEXCOORD0;
    float2 uv : TEXCOORD1;
};

float rounded_rect_sdf(float2 sample_position, ShadowRecord record) {
    float2 local_position = sample_position - record.source_bounds.xy;
    float2 half_size = record.source_bounds.zw * 0.5;
    float radius = record.corner_radii.x;
    if (local_position.x >= half_size.x) {
        radius = record.corner_radii.y;
        if (local_position.y >= half_size.y) { radius = record.corner_radii.z; }
    } else if (local_position.y >= half_size.y) {
        radius = record.corner_radii.w;
    }
    float2 q = abs(local_position - half_size) - (half_size - radius.xx);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

float4 PSMain(Input input) : SV_Target0 {
    // UI projection is orthographic with positive clip W. Keep the system
    // value live so the D3D12 stage signature matches the shared vertex shader.
    if (input.position.w <= 0.0) { return float4(0.0, 0.0, 0.0, 0.0); }
    uint shadow_index = uint(input.uv.y);
    if (shadow_index == 0u) { return float4(0.0, 0.0, 0.0, 0.0); }

    ShadowRecord record = records[shadow_index - 1u];
    float2 sample_position = input.position.xy / record.scale_kind.xy;
    float source_distance = rounded_rect_sdf(sample_position, record);
    float shifted_distance = rounded_rect_sdf(sample_position - record.effect.xy, record);
    float softness = record.effect.z;
    if (softness <= 0.0) { return float4(0.0, 0.0, 0.0, 0.0); }

    float distance = 0.0;
    if (record.scale_kind.z < 1.5) {
        // Exterior-only semantics: the owner face is painted after this layer
        // and deliberately occludes it, including for translucent owners.
        if (source_distance < -SHADOW_BOUNDARY_EPSILON) {
            return float4(0.0, 0.0, 0.0, 0.0);
        }
        distance = max(shifted_distance, 0.0);
    } else {
        if (source_distance > SHADOW_BOUNDARY_EPSILON) {
            return float4(0.0, 0.0, 0.0, 0.0);
        }
        distance = max(-shifted_distance, 0.0);
    }
    if (distance >= softness * 3.0) { return float4(0.0, 0.0, 0.0, 0.0); }
    float normalized = distance / softness;
    float coverage = record.effect.w * exp(-0.5 * normalized * normalized);
    return float4(record.color.rgb, record.color.a * coverage);
}
