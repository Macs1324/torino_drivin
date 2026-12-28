// Glare: five halvings and back.
#include "../shared/frame.slang"
//# pipe bloom_down compute=bloom_down
//# pipe bloom_up compute=bloom_up

// a.x: source image, a.y: its level, a.z: level to write.
[shader("compute")] [numthreads(8, 8, 1)]
void bloom_down(uint3 id: SV_DispatchThreadID) {
    uint w, h;
    rw2d[IMG_BLOOM + pc.a.z].GetDimensions(w, h);
    float2 px = 1.0 / float2(w, h), uv = (id.xy + 0.5) * px;
    float3 sum = 0;
    float weight = 0;
    if (pc.a.z == 0) {
        for (uint i = 0; i < 4; i++) {
            float3 c = tex2d[pc.a.x].SampleLevel(samplers[CLAMP], uv + (float2(i & 1, i >> 1) - 0.5) * px, 0).rgb;
            // A lamp's glass is hundreds of times brighter than the street: its glow must not wash the picture.
            c /= 1 + luma(c) / 90;
            float k = 1 / (1 + luma(c));
            sum += c * k;
            weight += k;
        }
    } else {
        RWTexture2D<float4> t = rw2d[IMG_BLOOM + pc.a.z - 1];
        uint2 s;
        t.GetDimensions(s.x, s.y);
        for (int y = -1; y < 3; y++) for (int x = -1; x < 3; x++) {
            float k = (x == 0 || x == 1 ? 3 : 1) * (y == 0 || y == 1 ? 3 : 1);
            sum += t[clamp(int2(id.xy * 2) + int2(x, y), 0, int2(s) - 1)].rgb * k;
            weight += k;
        }
    }
    rw2d[IMG_BLOOM + pc.a.z][id.xy] = float4(sum / weight, 1);
}

// a.z: level to add to, from the one below it.
[shader("compute")] [numthreads(8, 8, 1)]
void bloom_up(uint3 id: SV_DispatchThreadID) {
    RWTexture2D<float4> t = rw2d[IMG_BLOOM + pc.a.z + 1], o = rw2d[IMG_BLOOM + pc.a.z];
    uint2 s, d;
    t.GetDimensions(s.x, s.y);
    o.GetDimensions(d.x, d.y);
    if (any(id.xy >= d)) return;
    float2 p = (id.xy + 0.5) / d * s - 0.5, b = floor(p), k = p - b;
    // Quadratic weights over 3 x 3 texels.
    b = floor(p + 0.5); k = p - b;
    float3 wx = float3(0.5 * (0.5 - k.x) * (0.5 - k.x), 0.75 - k.x * k.x, 0.5 * (0.5 + k.x) * (0.5 + k.x)), wy = float3(0.5 * (0.5 - k.y) * (0.5 - k.y), 0.75 - k.y * k.y, 0.5 * (0.5 + k.y) * (0.5 + k.y));
    float3 sum = 0;
    for (int y = 0; y < 3; y++) for (int x = 0; x < 3; x++) sum += t[clamp(int2(b) + int2(x, y) - 1, 0, int2(s) - 1)].rgb * wx[x] * wy[y];
    o[id.xy] = float4(lerp(o[id.xy].rgb, sum, 0.6), 1);
}
