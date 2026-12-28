// The depth pyramid: each texel holds the farthest depth under it. Texel p of level k covers the pixels p << (k + 1).
#include "../shared/frame.slang"
//# pipe pyramid compute=pyramid

groupshared float cache[16][16];

// a.x: first level to write, 0 or 5. Five levels a dispatch.
[shader("compute")] [numthreads(16, 16, 1)]
void pyramid(uint3 id: SV_DispatchThreadID, uint3 l: SV_GroupThreadID) {
    FrameData* f = pc.f;
    uint base = pc.a.x;
    uint2 s = id.xy * 2;
    float d;
    if (base == 0) {
        Texture2D<float4> t = tex2d[IMG_DEPTH];
        uint2 e = f.size - 1;
        d = min(min(t[min(s, e)].r, t[min(s + uint2(1, 0), e)].r), min(t[min(s + uint2(0, 1), e)].r, t[min(s + 1, e)].r));
    } else {
        RWTexture2D<float> t = rw_r[IMG_PYRAMID + base - 1];
        uint2 e = max(f.pyramid >> (base - 1), 1) - 1;
        d = min(min(t[min(s, e)], t[min(s + uint2(1, 0), e)]), min(t[min(s + uint2(0, 1), e)], t[min(s + 1, e)]));
    }
    rw_r[IMG_PYRAMID + base][id.xy] = d;
    cache[l.y][l.x] = d;
    for (uint k = 1; k < 5; k++) {
        GroupMemoryBarrierWithGroupSync();
        uint n = 16 >> k;
        if (any(l.xy >= n)) continue;
        uint stride = 1u << (k - 1);
        uint2 a = l.xy * 2 * stride;
        d = min(min(cache[a.y][a.x], cache[a.y][a.x + stride]), min(cache[a.y + stride][a.x], cache[a.y + stride][a.x + stride]));
        cache[a.y][a.x] = d;
        rw_r[IMG_PYRAMID + base + k][(id.xy - l.xy) / (1u << k) + l.xy] = d;
    }
}
