#include <metal_stdlib>

using namespace metal;

struct GradientRecord {
    uint4 metadata;
    float4 positions[2];
    float4 colors[8];
};

struct FragmentInput {
    float4 color [[user(locn0)]];
    float2 uv [[user(locn1)]];
};

float stop_position(const device GradientRecord& record, uint index)
{
    return index < 4u ? record.positions[0][index] : record.positions[1][index - 4u];
}

fragment float4 PSMain(
    FragmentInput input [[stage_in]],
    const device GradientRecord* records [[buffer(0)]])
{
    // Gradient mesh vertices carry their 1-based table ID in color.r above
    // one; ordinary surface colors stay in [0,1].
    uint gradient_index = input.color.r > 1.5f ? uint(input.color.r) - 1u : 0u;
    if (gradient_index == 0u) { return input.color; }

    const device GradientRecord& record = records[gradient_index - 1u];
    uint count = min(record.metadata.x, 8u);
    if (count < 2u) { return input.color; }

    bool radial = input.color.g > 0.5f;
    float t = clamp(radial ? length(input.uv) : input.uv.x, 0.0, 1.0);
    uint right_index = count - 1u;
    for (uint index = 1u; index < count; ++index) {
        if (t <= stop_position(record, index)) {
            right_index = index;
            break;
        }
    }
    uint left_index = right_index - 1u;
    float left_position = stop_position(record, left_index);
    float right_position = stop_position(record, right_index);
    // Runtime validation requires strictly increasing stop positions, so the
    // positive interval is safe to divide directly. Keep this identical to
    // the CPU reference even for very closely spaced valid stops.
    float amount = clamp((t-left_position)/(right_position-left_position), 0.0, 1.0);
    float4 color = mix(record.colors[left_index], record.colors[right_index], amount);
    return float4(color.rgb, color.a*input.color.a);
}
