struct GradientRecord {
    uint4 metadata;
    float4 positions[2];
    float4 colors[8];
};

// Fragment storage buffer 0 maps to t0 / space2 in SDL_GPU's HLSL convention.
StructuredBuffer<GradientRecord> records : register(t0, space2);

struct Input {
    // Match the vertex stage's hardware signature: SV_Position occupies the
    // first D3D12 register, followed by the two interpolated payloads.
    float4 position : SV_Position;
    float4 color : TEXCOORD0;
    float2 uv : TEXCOORD1;
};

float stop_position(uint record_index, uint stop_index) {
    GradientRecord record = records[record_index];
    return stop_index < 4u
        ? record.positions[0][stop_index]
        : record.positions[1][stop_index - 4u];
}

float4 PSMain(Input input) : SV_Target0 {
    // UI projection is orthographic with positive clip W. Keep the position
    // system value live so DXIL stage registers align with the vertex output.
    if (input.position.w <= 0.0) { return float4(0.0, 0.0, 0.0, 0.0); }
    // A 1-based table ID is stored in color.r above the [0,1] range used by
    // ordinary surface colors. color.g identifies owner-relative radial UVs.
    uint gradient_index = input.color.r > 1.5
        ? uint(input.color.r) - 1u
        : 0u;
    if (gradient_index == 0u) { return input.color; }

    uint record_index = gradient_index - 1u;
    uint count = min(records[record_index].metadata.x, 8u);
    if (count < 2u) { return input.color; }

    bool radial = input.color.g > 0.5;
    float t = saturate(radial ? length(input.uv) : input.uv.x);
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
    float amount = saturate((t - left_position) / (right_position - left_position));
    float4 color = lerp(
        records[record_index].colors[left_index],
        records[record_index].colors[right_index],
        amount);
    return float4(color.rgb, color.a * input.color.a);
}
