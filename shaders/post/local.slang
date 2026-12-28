// Local exposure: how bright each neighbourhood is, kept apart by brightness so that nothing leaks across an edge. `final` lifts
// deep shade and holds back glare by it, as an eye does that looks from one to the other, while small contrasts stay.
#include "../fx/fx.slang"
#include "local_grid.slang"
//# pipe local_meter compute=local_meter
//# pipe local_smooth compute=local_smooth

groupshared int sums[LOCAL_BINS];
groupshared uint counts[LOCAL_BINS];

// a.x: the filtered picture. A group is a tile: 256 looks, each into the two bins it lies between.
[shader("compute")] [numthreads(8, 8, 1)]
void local_meter(uint3 g: SV_GroupID, uint3 id: SV_GroupThreadID, uint i: SV_GroupIndex) {
    FrameData* f = pc.f;
    if (i < LOCAL_BINS) { sums[i] = 0; counts[i] = 0; }
    GroupMemoryBarrierWithGroupSync();
    if (any(g.xy >= local_size(f))) return;
    for (uint k = 0; k < 4; k++) {
        float2 uv = (g.xy * LOCAL_TILE + id.xy * 4.0 + float2(k & 1, k >> 1) * 2 + 1) / f.out_size;
        if (any(uv > 1)) continue;
        float l = clamp(log2(max(luma(tex2d[pc.a.x].SampleLevel(samplers[CLAMP], uv, 0).rgb) * f.exposure.ratio, 1e-6)), LOCAL_LOW, LOCAL_LOW + LOCAL_SPAN);
        float b = (l - LOCAL_LOW) / LOCAL_SPAN * (LOCAL_BINS - 1);
        uint low = min(uint(b), LOCAL_BINS - 2);
        for (uint n = 0; n < 2; n++) {
            float w = n == 0 ? 1 - (b - low) : b - low;
            InterlockedAdd(sums[low + n], int(l * w * 1024));
            InterlockedAdd(counts[low + n], uint(w * 1024));
        }
    }
    GroupMemoryBarrierWithGroupSync();
    if (i < LOCAL_BINS) rw3d[FX_LOCAL][uint3(g.xy, i)] = float4(sums[i], counts[i], 0, 0) / (256 * 1024.0);
}

// Some hundred pixels about each place, one bin up and down.
[shader("compute")] [numthreads(4, 4, 4)]
void local_smooth(uint3 id: SV_DispatchThreadID) {
    int3 size = int3(local_size(pc.f), LOCAL_BINS), p = int3(id);
    if (any(p >= size)) return;
    float2 sum = 0;
    for (int z = -1; z < 2; z++) for (int y = -3; y < 4; y++) for (int x = -3; x < 4; x++) {
        int3 q = p + int3(x, y, z);
        if (all(q >= 0) && all(q < size)) sum += tex3d[FX_LOCAL][q].rg * exp(-(x * x + y * y) * 0.18 - z * z * 0.9);
    }
    rw3d[FX_LOCAL + 1][id] = float4(sum, 0, 0);
}
