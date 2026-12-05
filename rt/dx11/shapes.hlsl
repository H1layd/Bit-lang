cbuffer Shape : register(b0) {
    float4 box;
    float4 tint;
    float4 viewport; // width, height, radius, reserved
};
struct Pixel { float4 position : SV_Position; float2 local : TEXCOORD0; };
Pixel vertex(uint id : SV_VertexID) {
    const float2 corners[6] = { float2(0,0),float2(1,0),float2(0,1),float2(0,1),float2(1,0),float2(1,1) };
    Pixel p;
    p.local = corners[id] * box.zw;
    float2 xy = box.xy + p.local;
    p.position = float4(xy.x * 2.0 / viewport.x - 1.0, 1.0 - xy.y * 2.0 / viewport.y, 0, 1);
    return p;
}
float4 pixel(Pixel p) : SV_Target {
    float coverage = 1.0;
    if (viewport.z > 0) {
        float2 q = abs(p.local - box.zw * 0.5) - (box.zw * 0.5 - viewport.z);
        float distance = length(max(q,0)) + min(max(q.x,q.y),0) - viewport.z;
        coverage = saturate(0.5 - distance);
    }
    return float4(tint.rgb, tint.a * coverage);
}

Texture2D<float> text_mask : register(t0);
float4 text_pixel(Pixel p) : SV_Target {
    float coverage = text_mask.Load(int3(int2(p.local), 0));
    return float4(tint.rgb, tint.a * coverage);
}
