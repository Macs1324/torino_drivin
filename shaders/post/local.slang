// Local exposure: a small picture of how bright each neighbourhood is, smoothed without crossing edges. `final` lifts deep shade
// and holds back glare by it, as an eye does that looks from one to the other, while small contrasts stay.
#include "../fx/fx.slang"
//# pipe local_meter compute=local_meter
//# pipe local_smooth compute=local_smooth

uint2 local_size(FrameData* f) { return (f.out_size + 15) / 16; }

// a.x: the filtered picture. Mean logarithm of the exposed luminance over 16 x 16 pixels.
[shader("compute")] [numthreads(8, 8, 1)]
void local_meter(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= local_size(f))) return;
    float sum = 0;
    for (uint i = 0; i < 16; i++) {
        float2 uv = (id.xy * 16.0 + float2(i & 3, i >> 2) * 4 + 2) / f.out_size;
        sum += log2(max(luma(tex2d[pc.a.x].SampleLevel(samplers[CLAMP], uv, 0).rgb) * f.exposure.ratio, 1e-4));
    }
    rw_r[FX_LOCAL][id.xy] = sum / 16;
}

// a.x: picture to read, a.y: to write, a.z: distance between taps.
[shader("compute")] [numthreads(8, 8, 1)]
void local_smooth(uint3 id: SV_DispatchThreadID) {
    int2 size = int2(local_size(pc.f));
    if (any(int2(id.xy) >= size)) return;
    float mid = tex2d[pc.a.x][id.xy].r, sum = 0, weight = 0;
    for (int y = -2; y < 3; y++) for (int x = -2; x < 3; x++) {
        float l = tex2d[pc.a.x][clamp(int2(id.xy) + int2(x, y) * int(pc.a.z), 0, size - 1)].r, d = l - mid;
        float w = exp(-(x * x + y * y) * 0.22 - d * d * 0.35);
        sum += l * w;
        weight += w;
    }
    rw_r[pc.a.y][id.xy] = sum / weight;
}
