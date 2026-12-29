// What a surface is, rain and the tools that ground, walls and things share.
#pragma once
#include "../geom/mesh.slang"
#include "../fx/fx.slang"

struct Surface {
    float3 base;
    float occlusion;
    float3 normal;    // shading, relative space
    float rough;
    float metal;
    float coat;       // clear coat weight
    float emission;   // cd/m2, times base
    uint model;
    float low;        // millimetres under the tops of the paving, for water
    float behind;     // m along the view from the surface to what is seen through it
};

// ---- Rain ----

// Smooth value noise, 0 to 1.
float blobs(float2 p) {
    float2 i = floor(p), t = p - i;
    t = t * t * (3 - 2 * t);
    float4 h;
    for (uint k = 0; k < 4; k++) h[k] = (hash(uint(int(i.x) + int(k & 1)) * 7919 ^ hash(uint(int(i.y) + int(k >> 1)))) & 0xffff) / 65535.0;
    return lerp(lerp(h.x, h.y, t.x), lerp(h.z, h.w, t.x), t.y);
}

// 1 where rain falls on a place in the world, 0 under a roof, soft at the drip line. From the maps `cover` rolls.
float open_to_rain(FrameData* f, float3 at) {
    float far = max(abs(at.x - f.eye.x), abs(at.z - f.eye.z));
    if (far > 1000) return 1;
    uint level = far < 62 ? 0 : 1;
    float step = level == 0 ? 0.25 : 2.0;
    float* map = f.light.cover + level * COVER_SIDE * COVER_SIDE;
    // Wind carries drops a little way in, more here and less there.
    float2 o = level == 0 ? (float2(blobs(at.xz * 2.3), blobs(at.zx * 2.1 + 40)) - 0.5) * 0.7 : 0, g = (at.xz + o) / step - 0.5;
    float sum = 0, all = 0;
    int2 low = int2(floor(g));
    for (int y = -1; y < 3; y++) for (int x = -1; x < 3; x++) {
        int2 q = low + int2(x, y);
        float2 d = abs(g - float2(q)) / 2;
        float w = saturate(1 - d.x) * saturate(1 - d.y);
        uint2 k = uint2(q) & (COVER_SIDE - 1);
        sum += w * (map[k.y * COVER_SIDE + k.x] < at.y + 0.6 ? 1 : 0);
        all += w;
    }
    return smoothstep(0.1, 0.9, sum / all);
}
// How much higher the ground is close by: water stands in the gutter under a kerb.
float gutter(FrameData* f, float3 at) {
    if (max(abs(at.x - f.eye.x), abs(at.z - f.eye.z)) > 60) return 0;
    float best = 0;
    for (uint i = 0; i < 8; i++) {
        float r = i < 4 ? 0.3 : 0.75, a = i * PI / 2 + (i < 4 ? 0 : PI / 4);
        uint2 k = uint2(int2(floor((at.xz + r * float2(cos(a), sin(a))) / 0.25))) & (COVER_SIDE - 1);
        float up = f.light.cover[k.y * COVER_SIDE + k.x] - at.y;
        if (up > 0.05 && up < 0.35) best = max(best, 1 - r * 0.8);
    }
    return best;
}
// Rings of raindrops on standing water: each cell gets a drop now and then. `texel` is a pixel's width in metres.
float3 rings(FrameData* f, float2 p, float texel) {
    float rain = fx_of(f).rain;
    float2 slope = 0;
    if (rain <= 0.01 || texel > 0.03) return 0;
    for (uint layer = 0; layer < 3; layer++) {
        float2 q = p / 0.19 + layer * float2(0.37, 0.71), b = floor(q);
        uint h = hash(uint(int(b.x)) * 7919 ^ hash(uint(int(b.y)) + layer * 193));
        float t = f.seconds * 1.4 + (h & 255) / 255.0;
        h = hash(h + uint(floor(t)));
        if ((h & 255) / 255.0 > rain) continue;
        float2 o = q - b - 0.5 - (float2(h >> 8 & 255, h >> 16 & 255) / 255 - 0.5) * 0.5;
        float r = length(o), age = frac(t), x = (r - age * 0.42) * 34;
        slope += o / max(r, 1e-3) * sin(x) * exp(-x * x * 0.12) * (1 - age) * smoothstep(0.5, 0.35, r);
    }
    return float3(slope.x, 0, slope.y) * 0.35 * saturate(1.5 - texel / 0.012);
}
// How the paving has settled, 0 to 1, in hollows of one to three metres. The noise is turned and bent, or its lattice would draw
// puddles with straight edges along every street that runs with the map.
float settled_ground(float2 p) {
    p = float2(p.x * 0.83 - p.y * 0.56, p.x * 0.56 + p.y * 0.83);
    p += 0.9 * (float2(blobs(p * 0.71 + 5), blobs(p * 0.67 + 47)) - 0.5);
    float2 q = float2(p.x * 0.78 + p.y * 0.62, p.y * 0.78 - p.x * 0.62);
    return blobs(p * 0.31 + 3) * 0.45 + blobs(q * 0.83 + 19) * 0.33 + blobs(p * 2.3 + 71) * 0.15 + blobs(q * 7.1) * 0.07;
}
// Water darkens what soaks it up, smooths what it covers, fills the joints first and then the low places.
void rain_on(FrameData* f, GpuMaterial m, inout Surface r, float3 n, float3 at, float texel) {
    float up = saturate(n.y * 1.6 - 0.3), open = open_to_rain(f, at + n * 0.15);
    bool ground = (m.model & 8192) != 0;
    // Walls catch little; feet of walls get the splash.
    float wet = f.wet * open * lerp(0.35, 1, up);
    if (wet <= 0.002) return;
    // When the rain has stopped stone dries in patches: high places first, then the hollows, the joints and the foot of the kerb last.
    float dries = ground && up > 0 ? saturate(1 - fx_of(f).rain * 8) * smoothstep(0.95, 0.75, f.wet) : 0;
    if (dries > 0) {
        float high = settled_ground(at.xz) * 0.7 + blobs(at.xz * 3.7 + 13) * 0.2 + blobs(at.xz * 11) * 0.1 - gutter(f, at) * 0.25 - saturate(r.low / 9) * 0.12 * saturate(1 - length(at.xz - f.eye.xz) / 60);
        // `f.wet` falls evenly; the share of the ground that is still wet falls with it.
        wet = lerp(wet, open * smoothstep(-0.07, 0.07, 0.22 + f.wet * 0.62 - high), dries);
        if (wet <= 0.002) return;
    }
    float dark = dot(r.base, float3(0.3, 0.6, 0.1)), soak = wet * m.porosity;
    r.base *= lerp(1, 0.5, soak);
    r.base = lerp(dot(r.base, float3(0.3, 0.6, 0.1)), r.base, 1 + 0.35 * soak);
    if (up <= 0) { r.rough = lerp(r.rough, r.rough * 0.7, wet); return; }
    // A film: some stones hold more of it than others.
    float film = 0.10 + 0.22 * saturate(r.rough) * (0.6 + 0.8 * blobs(at.xz * 1.7 + 11));
    r.rough = lerp(r.rough, min(r.rough, film), wet * up);
    float far = length(at.xz - f.eye.xz);
    if (!ground && m.puddle == 0) { r.normal = normalize(lerp(r.normal, n, 0.5 * wet)); return; }
    float close = saturate(1 - far / 120), slow = settled_ground(at.xz);
    // Heights in millimetres: how the paving has settled, its joints, the grain of the stone, the gutter.
    float h = (slow - 0.38) * 34 - r.low * close + (dark - 0.18) * 7 * close - gutter(f, at) * 9 + (1 - n.y) * 900;
    float level = lerp(-10, -0.5, saturate(f.puddle)), deep = level - h;
    // Beyond the edge the stone is soaked first and shines later: a dark band a few centimetres wide.
    float rim = smoothstep(-3.5, 0, deep) * open * saturate(f.puddle * 5);
    r.base *= 1 - 0.28 * rim * saturate(m.porosity * 1.5);
    r.rough = lerp(r.rough, min(r.rough, 0.16), rim * 0.7);
    float pool = smoothstep(-0.8, 2.6, deep) * open * saturate(f.puddle * 5) * smoothstep(0.985, 0.998, n.y);
    r.rough = lerp(r.rough, 0.03, pool);
    float3 flat = normalize(n + (pool > 0.05 ? rings(f, at.xz, texel) : 0));
    r.normal = normalize(lerp(lerp(r.normal, n, 0.25 * wet), flat, pool));
    r.base *= 1 - 0.3 * pool;
    r.occlusion = lerp(r.occlusion, 1, pool);
}

struct Tap { float2 uv, dx, dy; };
// Share of the lamps that burn. Under a dark sky they do so long before the sun is down.
float dusk(FrameData* f) { return fx_of(f).dusk; }
// How far the eye has settled to the night: lights behind windows are as strong as the hour needs.
float night_of(FrameData* f) { return saturate((0.06 - f.sun_dir.y) * 12); }

float4 tap(uint t, Tap s) { return tex2d[NonUniformResourceIndex(t)].SampleGrad(samplers[WRAP_ANISO], s.uv, s.dx, s.dy); }
// Masks of wear, see tools/tex/faces.py: cracks, spots, runs, clouds.
float4 wear(FrameData* f, float2 uv, float2 dx, float2 dy) { return tex2d[NonUniformResourceIndex(fx_of(f).wear)].SampleGrad(samplers[WRAP_SOFT], uv, dx, dy); }
