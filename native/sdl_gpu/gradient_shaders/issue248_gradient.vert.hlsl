cbuffer VertexUniforms : register(b0, space1) {
    float4x4 proj_view;
    float4x4 model;
};

struct Input {
    // SDL_GPU binds the native 3/4/2-float vertex declaration to these
    // consecutive TEXCOORD semantics, matching the shared text vertex layout.
    float3 position : TEXCOORD0;
    float4 color : TEXCOORD1;
    float2 uv : TEXCOORD2;
};

struct Output {
    float4 position : SV_Position;
    float4 color : TEXCOORD0;
    float2 uv : TEXCOORD1;
};

Output VSMain(Input input) {
    Output output;
    float4 local_position = float4(input.position.xy, 0.0, 1.0);
    output.position = mul(proj_view, mul(model, local_position));
    output.color = input.color;
    output.uv = input.uv;
    return output;
}
