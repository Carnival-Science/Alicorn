#include <metal_stdlib>

using namespace metal;

constant float SHADOW_BOUNDARY_EPSILON = 0.0001;

struct ShadowRecord {
    float4 source_bounds;
    float4 corner_radii;
    float4 effect;     // logical offset.xy, softness, strength
    float4 color;      // alpha includes owner opacity
    float4 scale_kind; // device scale.xy, 1=outer, 2=inner
};

struct FragmentInput {
    float4 color [[user(locn0)]];
    float2 uv [[user(locn1)]];
};

float rounded_rect_sdf(float2 point, const device ShadowRecord& record)
{
    float2 local = point - record.source_bounds.xy;
    float2 half_size = record.source_bounds.zw * 0.5;
    float radius = record.corner_radii.x;
    if (local.x >= half_size.x) {
        radius = record.corner_radii.y;
        if (local.y >= half_size.y) { radius = record.corner_radii.z; }
    } else if (local.y >= half_size.y) {
        radius = record.corner_radii.w;
    }
    float2 q = abs(local - half_size) - (half_size - float2(radius));
    return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

fragment float4 PSMain(
    FragmentInput input [[stage_in]],
    float4 position [[position]],
    const device ShadowRecord* records [[buffer(0)]])
{
    uint shadow_index = uint(input.uv.y);
    if (shadow_index == 0u) { return float4(0.0); }
    const device ShadowRecord& record = records[shadow_index - 1u];
    float2 point = position.xy / record.scale_kind.xy;
    float source_distance = rounded_rect_sdf(point, record);
    float shifted_distance = rounded_rect_sdf(point - record.effect.xy, record);
    float softness = record.effect.z;
    if (softness <= 0.0) { return float4(0.0); }

    float distance = 0.0;
    if (record.scale_kind.z < 1.5) {
        // Exterior-only semantics: the owner face is painted after this layer
        // and deliberately occludes the shadow even when that face is translucent.
        if (source_distance < -SHADOW_BOUNDARY_EPSILON) { return float4(0.0); }
        distance = max(shifted_distance, 0.0);
    } else {
        if (source_distance > SHADOW_BOUNDARY_EPSILON) { return float4(0.0); }
        distance = max(-shifted_distance, 0.0);
    }
    if (distance >= softness * 3.0) { return float4(0.0); }
    float normalized = distance / softness;
    float coverage = record.effect.w * exp(-0.5 * normalized * normalized);
    return float4(record.color.rgb, record.color.a * coverage);
}
