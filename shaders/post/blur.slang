// Motion blur after McGuire 2012 and Jimenez 2014: the largest motion of a tile decides how far each pixel looks.
#include "../fx/fx.slang"
//# pipe blur_tiles compute=blur_tiles
//# pipe blur_wide compute=blur_wide
//# pipe blur compute=blur

static const uint TILE = 40;

[shader("compute")] [numthreads(8, 8, 1)]
void blur_tiles(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    uint2 n = (f.out_size + TILE - 1) / TILE;
    if (any(id.xy >= n)) return;
    float2 best = 0;
    float most = -1;
    for (uint y = 0; y < 14; y++) for (uint x = 0; x < 14; x++) {
        float2 uv = (id.xy + (float2(x, y) + 0.5) / 14) * TILE / f.out_size;
        float2 m = tex2d[IMG_MOTION][min(uint2(uv * f.size + f.jitter), f.size - 1)].rg * f.out_size;
        float l = dot(m, m);
        if (l > most) { most = l; best = m; }
    }
    rw_rg[FX_TILES][id.xy] = best;
}

// The same with the eight tiles about it, once for all pixels of a tile.
[shader("compute")] [numthreads(8, 8, 1)]
void blur_wide(uint3 id: SV_DispatchThreadID) {
    int2 n = int2((pc.f.out_size + TILE - 1) / TILE);
    if (any(int2(id.xy) >= n)) return;
    float2 wide = 0;
    for (int y = -1; y < 2; y++) for (int x = -1; x < 2; x++) {
        float2 m = tex2d[FX_TILES][clamp(int2(id.xy) + int2(x, y), 0, n - 1)].rg;
        if (dot(m, m) > dot(wide, wide)) wide = m;
    }
    rw_rg[FX_WIDE][id.xy] = wide;
}

// Motion of a pixel while the shutter is open, in output pixels, never more than 2 % of the picture's height.
float2 open(FrameData* f, float2 m) {
    m *= fx_of(f).shutter;
    float l = length(m), most = f.out_size.y * 0.02;
    return l > most ? m * most / l : m;
}

// A place that was hidden a moment ago has few samples yet, and single pixels stand out in it as dots. Until its past is long enough
// it lends from its neighbours: a dot is cut to what stands around it, and the youngest take half of their mean.
float3 settled(Texture2D<float4> t, int2 p, int2 last) {
    float4 c = t[p];
    float young = smoothstep(25, 21, age_of(c.a));
    if (young <= 0) return c.rgb;
    float3 lo = 1e9, hi = 0, mean = 0;
    for (uint k = 0; k < 4; k++) {
        float3 e = t[clamp(p + int2(k == 0 ? 1 : k == 1 ? -1 : 0, k == 2 ? 1 : k == 3 ? -1 : 0), 0, last)].rgb;
        lo = min(lo, e);
        hi = max(hi, e);
        mean += e / 4;
    }
    float3 r = clamp(c.rgb, lo, hi);
    float new_ = smoothstep(4, 2, age_of(c.a));
    r = lerp(r, mean, 0.6 * smoothstep(9, 3, age_of(c.a)));
    if (new_ > 0) {
        // The outline of a walker has one picture to be drawn from: nine places of it, or it runs in steps.
        float3 slant = 0;
        for (uint k = 0; k < 4; k++) slant += t[clamp(p + int2(k & 1, k >> 1) * 2 - 1, 0, last)].rgb / 4;
        r = lerp(r, c.rgb * 0.25 + mean * 0.5 + slant * 0.25, new_);
    }
    return lerp(c.rgb, r, young);
}

// a.x: the filtered picture. Its alpha goes on to `final`.
[shader("compute")] [numthreads(8, 8, 1)]
void blur(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= f.out_size)) return;
    Texture2D<float4> t = tex2d[pc.a.x];
    float2 wide = open(f, tex2d[FX_WIDE][id.xy / TILE].rg);
    float3 c = settled(t, int2(id.xy), int2(f.out_size) - 1);
    float reach = length(wide);
    // A smear of two pixels nobody sees, but its weights come from the small depth picture and would break up smooth edges.
    float share = smoothstep(2, 6, reach);
    if (share <= 0) { rw2d[FX_BLUR][id.xy] = float4(c, t[id.xy].a); return; }
    float2 at = id.xy + 0.5, scale = float2(f.size) / f.out_size;
    uint2 last = f.size - 1;
    // The small picture stands where its jitter put it.
    uint2 own = min(uint2(at * scale + f.jitter), last);
    float d0 = f.near / max(tex2d[IMG_DEPTH][own].r, 1e-7), v0 = length(open(f, tex2d[IMG_MOTION][own].rg * f.out_size));
    float weight = 1 / max(v0, 1) , j = ign(id.xy, f.frame) - 0.5;
    float3 sum = c * weight;
    // Looks two pixels apart at most: nothing smooths them after this pass, and a wider step shows as rows of dots.
    uint N = uint(clamp(reach * 0.6 + 3, 4, 16));
    for (uint i = 0; i < N; i++) {
        float s = (i + 0.5 + j) / N - 0.5;
        float2 p = at + wide * s;
        if (any(p < 0) || any(p >= float2(f.out_size))) continue;
        uint2 q = min(uint2(p * scale + f.jitter), last);
        float d = f.near / max(tex2d[IMG_DEPTH][q].r, 1e-7), v = length(open(f, tex2d[IMG_MOTION][q].rg * f.out_size)), far = abs(s) * reach;
        // Something in front smears over us; what is behind shows only where we ourselves move.
        float front = saturate(1 - (d - d0) / (0.05 * d0)), back = saturate(1 - (d0 - d) / (0.05 * d0));
        float w = front * saturate(1 - far / max(v, 0.5)) + back * saturate(1 - far / max(v0, 0.5)) + 2 * smoothstep(1.05, 0.95, far / max(v * 0.5, 0.5)) * smoothstep(1.05, 0.95, far / max(v0 * 0.5, 0.5));
        w /= max(v, 1);
        sum += t.SampleLevel(samplers[CLAMP], p / f.out_size, 0).rgb * w;
        weight += w;
    }
    rw2d[FX_BLUR][id.xy] = float4(lerp(c, sum / weight, share), t[id.xy].a);
}
