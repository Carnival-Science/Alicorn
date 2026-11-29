#include <metal_stdlib>
#include <simd/simd.h>

using namespace metal;

struct VertexUniforms {
    float4x4 proj_view;
    float4x4 model;
};

struct VertexInput {
    float3 position [[attribute(0)]];
    float4 color [[attribute(1)]];
    float2 uv [[attribute(2)]];
};

struct VertexOutput {
    float4 position [[position]];
    float4 color [[user(locn0)]];
    float2 uv [[user(locn1)]];
};

vertex VertexOutput VSMain(
    VertexInput input [[stage_in]],
    constant VertexUniforms& uniforms [[buffer(0)]])
{
    VertexOutput output;
    float4 local_position = float4(input.position.xy, 0.0, 1.0);
    output.position = uniforms.proj_view * (uniforms.model * local_position);
    output.color = input.color;
    output.uv = input.uv;
    return output;
}
