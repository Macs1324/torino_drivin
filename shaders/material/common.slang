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

// Smooth value noise, 0 to 1. The numbers come from a picture of 256 x 256: to roll all four took a hundred instructions, and a wet wall asks
// sixteen times.
float blobs(float2 p) {
    float2 i = floor(p), t = p - i;
    t = t * t * (3 - 2 * t);
    float4 h = tex2d[FX_SPECKS].GatherRed(samplers[WRAP], (i + 1) / 256);
    return lerp(lerp(h.w, h.z, t.x), lerp(h.x, h.y, t.x), t.y);
}
// The same from numbers rolled here, without end, for what is seen as a whole from afar.
float far_blobs(float2 p) {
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

// ---- Fallen leaves ----

// Metres from the rim of a leaf inwards and how near a vein is; `q` from its middle, the tip towards +x, `len` half its length.
float2 leaf_at(float2 q, float len, uint kind) {
    q /= len;
    float in_, vein;
    if (kind == 0) {
        // Plane and maple: five pointed lobes from the top of the stalk.
        float2 p = q + float2(0.45, 0);
        float a = atan2(abs(p.y), p.x), r = length(p), best = 0.34, side = 9;
        for (uint i = 0; i < 3; i++) {
            float d = abs(a - i * 0.92), long_ = i == 0 ? 1.42 : i == 1 ? 1.22 : 0.80;
            best = max(best, long_ * (1 - saturate(d / 0.62)) + 0.40 * saturate(1 - d / 1.1));
            side = min(side, r * d);
        }
        best = min(best, a > 2.5 ? 0.22 : 9) + 0.035 * (abs(frac(a * 7.3) - 0.5) - 0.25);
        in_ = (best - r) * 0.6;
        vein = saturate(1 - side / 0.030);
    } else {
        // Lime, elm and beech: an egg with a point and teeth.
        float x = clamp(q.x, -1, 1), wide = 0.66 * pow(saturate(1 - x * x), 0.7) * (1 - 0.38 * x) + 0.022 * (abs(frac(x * 9) - 0.5) - 0.25);
        in_ = abs(q.x) > 1 ? 1 - abs(q.x) : wide - abs(q.y);
        vein = max(saturate(1 - abs(q.y) / 0.025), 0.6 * saturate(1 - abs(frac((q.x - abs(q.y) * 0.8) * 4) - 0.5) / 0.09));
    }
    // The stalk.
    float2 s = float2(q.x + 1.25, q.y - 0.05 * (q.x + 1.25));
    return float2(max(in_, min(0.02 - abs(s.y), 0.42 - abs(s.x))) * len, vein);
}
struct Litter { float3 base; float cover, shade; float2 tilt; };
// Leaves lying about at `p` in metres: `much` is the share of the cells that hold one, above one half they lie in heaps. `lie` counts for the
// lie of the leaf, `cover` is 1 on one, `shade` what the leaves near by keep off the ground. Beyond the size of a leaf only its mean colour is left.
Litter litter(float2 p, float much, float texel) {
    Litter r = { float3(0.20, 0.115, 0.032), 0, 0, float2(0, 0) };
    if (much <= 0.01) return r;
    float show = saturate(1.8 - texel / 0.018);
    if (show > 0) {
        uint layers = much > 0.4 ? 4 : much > 0.12 ? 2 : 1;
        for (uint layer = 0; layer < layers; layer++) {
            float2 g = p / 0.22 + layer * float2(0.43, 0.61), c = floor(g);
            uint h = hash(uint(int(c.x)) * 7919u ^ hash(uint(int(c.y)) + (71 + layer) * 193u));
            if ((h & 0xffff) / 65535.0 > much) continue;
            h = hash(h);
            uint kind = (h >> 28) < 6 ? 0 : 1;
            float a = (h & 255) * 0.02464, len = (kind == 0 ? 0.050 : 0.034) + 0.022 * (h >> 8 & 255) / 255.0;
            float2 q = (g - c - 0.5 - (float2(h >> 3 & 255, h >> 13 & 255) / 255 - 0.5) * 0.34) * 0.22, t = float2(cos(a), sin(a));
            q = float2(q.x * t.x + q.y * t.y, q.y * t.x - q.x * t.y);
            // One edge curls up and shows narrower.
            float curl = 0.15 + 0.35 * (h >> 20 & 15) / 15.0;
            q.y *= 1 + curl * saturate(q.y / len) + 0.12;
            float2 k = leaf_at(q, len, kind), k2 = leaf_at(q + float2(0.004, 0.005), len * 1.06, kind);
            float cover = saturate(k.x / max(texel, 1e-4) + 0.5);
            r.shade = max(r.shade, saturate(k2.x / 0.008 + 0.35) * (1 - cover));
            float age = (h >> 11 & 255) / 255.0;
            float3 dry = age < 0.45 ? lerp(float3(0.40, 0.25, 0.045), float3(0.33, 0.17, 0.035), age / 0.45) : age < 0.88 ? lerp(float3(0.22, 0.115, 0.038), float3(0.115, 0.066, 0.034), (age - 0.45) / 0.43) : float3(0.20, 0.21, 0.050);
            // Brown spots, dry rims, pale veins.
            dry *= lerp(0.62, 1.12, blobs(q * 90 + age * 40)) * lerp(0.62, 1, saturate(k.x / 0.006)) * (1 + 0.45 * k.y * saturate(1.6 - texel / 0.002));
            r.shade *= 1 - cover;
            r.base = lerp(r.base, dry, cover);
            r.cover = max(r.cover, cover);
            float2 up = float2(0.25 * ((h >> 24 & 15) / 15.0 - 0.5), curl * (q.y / len) * 1.6 + 0.2 * k.y);
            r.tilt = lerp(r.tilt, up.x * t + up.y * float2(-t.y, t.x), cover);
        }
    }
    // The same amount of colour where no leaf is seen any more.
    float mean = much * (much > 0.4 ? 0.55 : 0.12);
    r.base = lerp(float3(0.20, 0.115, 0.032), r.base, show);
    r.cover = lerp(mean, r.cover, show);
    r.shade *= show;
    r.tilt *= show;
    return r;
}
// Where leaves fall: 0 in the open, up to 1 round the foot of a tree; and where a fountain keeps the paving wet. The map covers what the one of the streets does.
float2 fall_at(FrameData* f, float2 at) {
    uint t = fx_of(f).fall;
    return t == 0 ? float2(0.15, 0) : tex2d[NonUniformResourceIndex(t)].SampleLevel(samplers[CLAMP], (at - float2(-1728, -1152)) / 3840.0, 0).rg;
}

struct Tap { float2 uv, dx, dy; };
// Share of the lamps that burn. Under a dark sky they do so long before the sun is down.
float dusk(FrameData* f) { return fx_of(f).dusk; }
// How far the eye has settled to the night: lights behind windows are as strong as the hour needs.
float night_of(FrameData* f) { return saturate((0.06 - f.sun_dir.y) * 12); }

float4 tap(uint t, Tap s) { return tex2d[NonUniformResourceIndex(t)].SampleGrad(samplers[WRAP_ANISO], s.uv, s.dx, s.dy); }
// Masks of wear, see tools/tex/faces.py: cracks, spots, runs, clouds.
float4 wear(FrameData* f, float2 uv, float2 dx, float2 dy) { return tex2d[NonUniformResourceIndex(fx_of(f).wear)].SampleGrad(samplers[WRAP_SOFT], uv, dx, dy); }
