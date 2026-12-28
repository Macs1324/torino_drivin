// From a triangle hit to surface values. Used by the resolve and by the glass pass.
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
// Water darkens what soaks it up, smooths what it covers, fills the joints first and then the low places.
void rain_on(FrameData* f, GpuMaterial m, inout Surface r, float3 n, float3 at, float texel) {
    float up = saturate(n.y * 1.6 - 0.3), open = open_to_rain(f, at + n * 0.15);
    bool ground = (m.model & 8192) != 0;
    // Walls catch little; feet of walls get the splash.
    float wet = f.wet * open * lerp(0.35, 1, up);
    if (wet <= 0.002) return;
    float dark = dot(r.base, float3(0.3, 0.6, 0.1)), soak = wet * m.porosity;
    r.base *= lerp(1, 0.5, soak);
    r.base = lerp(dot(r.base, float3(0.3, 0.6, 0.1)), r.base, 1 + 0.35 * soak);
    if (up <= 0) { r.rough = lerp(r.rough, r.rough * 0.7, wet); return; }
    // A film: some stones hold more of it than others.
    float film = 0.10 + 0.22 * saturate(r.rough) * (0.6 + 0.8 * blobs(at.xz * 1.7 + 11));
    r.rough = lerp(r.rough, min(r.rough, film), wet * up);
    float far = length(at.xz - f.eye.xz);
    if (!ground && m.puddle == 0) { r.normal = normalize(lerp(r.normal, n, 0.5 * wet)); return; }
    float close = saturate(1 - far / 120), slow = blobs(at.xz * 0.23 + 3) * 0.55 + blobs(at.xz * 0.61 + 19) * 0.3 + blobs(at.xz * 2.7) * 0.15;
    // Heights in millimetres: how the paving has settled, its joints, the grain of the stone, the gutter.
    float h = (slow - 0.42) * 26 - (1 - r.occlusion) * 5 * close + (dark - 0.18) * 7 * close - gutter(f, at) * 9 + (1 - n.y) * 900;
    float level = lerp(-9, 3.0, saturate(f.puddle)), deep = level - h;
    float pool = smoothstep(-0.6, 1.8, deep) * open * saturate(f.puddle * 5) * smoothstep(0.985, 0.998, n.y);
    r.rough = lerp(r.rough, 0.03, pool);
    float3 flat = normalize(n + (pool > 0.05 ? rings(f, at.xz, texel) : 0));
    r.normal = normalize(lerp(lerp(r.normal, n, 0.45 * wet), flat, pool));
    r.base *= 1 - 0.3 * pool;
    r.occlusion = lerp(r.occlusion, 1, pool);
}

struct Tap { float2 uv, dx, dy; };
float dusk(FrameData* f) { return saturate((0.06 - f.sun_dir.y) * 12); }

float4 tap(uint t, Tap s) { return tex2d[NonUniformResourceIndex(t)].SampleGrad(samplers[WRAP_ANISO], s.uv, s.dx, s.dy); }

// Interior mapping: the picture is a 4 x 4 atlas of rooms behind the window plane, see docs/formats-tex.md.
// `night` holds the same rooms with their lamps on, `lit` says how much of it shows. `side` is a cell's width in pixels.
float4 room(uint atlas, uint night, float lit, float side, float2 uv, float3 view_t, uint seed, float2 grad) {
    float2 p = uv * 2 - 1;
    float3 d = float3(view_t.xy, max(view_t.z, 0.05));
    // The box -1..1, -1..1, 0..2.
    float3 t = float3((select(d.xy > 0, 1.0, -1.0) - p) / select(abs(d.xy) < 1e-4, 1e-4, d.xy), 2 / d.z);
    float3 q = float3(p, 0) + d * min(t.x, min(t.y, t.z));
    float2 c = 0.5 + 0.5 * q.xy * 2 / (2 + q.z);
    c = clamp(float2(c.x, 1 - c.y), 0.004, 0.996);
    uint pick = hash(seed) % 16;
    float lod = clamp(log2(max(length(grad), 1e-6) * side), 0, 6);
    float2 at = (float2(pick % 4, pick / 4) + c) / 4;
    return tex2d[NonUniformResourceIndex(night != 0 && lit > 0.5 ? night : atlas)].SampleLevel(samplers[CLAMP], at, lod);
}

// `GpuInstance.flags` of vehicles, as in actors/scene.blood.
static const uint CAR_LEFT = 0x1000, CAR_RIGHT = 0x2000, CAR_BRAKE = 0x8000, CAR_HIGH = 0x20000;

// Base colour with aluminium flakes under clear lacquer. White and yellow paints have no metal in them.
void paint(FrameData* f, inout Surface r, GpuInstance* it, float3 local, float hurt, float grain, float3 t, float3 b) {
    r.coat = 1;
    float bright = luma(r.base), metal = 0.62 * smoothstep(0.62, 0.35, bright);
    r.metal = max(r.metal, metal);
    r.rough = lerp(r.rough, 0.36, metal);
    r.base = pow(r.base, 1.08) * lerp(1, 1.25, metal);
    // Flakes tilt every way; a pixel that holds many of them sees only their mean.
    float near = length(ddx_local(f, it, local));
    float show = saturate(1.6 - near / 0.0016) * metal;
    if (show > 0) {
        int3 c = int3(floor(local / 0.0011));
        uint h = hash(uint(c.x) * 7919 ^ hash(uint(c.y) * 104729 ^ hash(uint(c.z))));
        float2 tilt = float2(h & 1023, h >> 10 & 1023) / 1023 - 0.5;
        r.normal = normalize(r.normal + (t * tilt.x + b * tilt.y) * 0.16 * show);
        r.base *= 1 + (float(h >> 20 & 255) / 255 - 0.5) * 0.5 * show;
    }
    // Where metal folded, the lacquer broke and primer shows.
    if (hurt > 0.05) {
        float2 q = local.xz * 9 + local.y * 7;
        float torn = smoothstep(0.80, 0.86, blobs(q * float2(1, 7)) * 0.45 + blobs(q * float2(9, 4)) * 0.3 + hurt * 0.38);
        r.base = lerp(r.base, float3(0.09, 0.088, 0.085), torn);
        r.coat *= 1 - torn * 0.9;
        r.metal *= 1 - torn * 0.6;
        r.rough = lerp(r.rough, 0.6, torn);
    }
}
// Width of a pixel at a moving thing, in metres of its model.
float3 ddx_local(FrameData* f, GpuInstance* it, float3 local) {
    float3 at = float3(it.transform[3], it.transform[7], it.transform[11]) + local - f.eye;
    return length(at) * 2 / (f.focal_y * f.size.y);
}

// Beads of rain on lacquer and glass: the slope of small lenses, in the plane given by t and b.
float3 beads(FrameData* f, float3 local, float3 n, float3 t, float3 b, float texel) {
    float much = saturate(max(fx_of(f).rain * 1.4, f.wet - 0.5));
    if (much <= 0 || texel > 0.006) return 0;
    float2 slope = 0, p = float2(local.x + local.y * 0.31, local.z + local.y * 0.77);
    for (uint layer = 0; layer < 2; layer++) {
        float side = layer == 0 ? 0.021 : 0.0093;
        float2 q = p / side, c = floor(q);
        uint h = hash(uint(int(c.x)) * 7919 ^ hash(uint(int(c.y)) + layer * 977));
        if ((h & 255) / 255.0 > much * 0.6) continue;
        float2 o = q - c - 0.5 - (float2(h >> 8 & 255, h >> 16 & 255) / 255 - 0.5) * 0.4;
        float r = length(o) / (0.14 + 0.2 * (h >> 24) / 255.0);
        if (r < 1) slope += o * 4.5 * smoothstep(1, 0.7, r);
    }
    return (t * slope.x + b * slope.y) * saturate(2 - texel / 0.003);
}

// Road dirt climbs from the sills and the tail; bits 20 to 23 of the flags say how much.
void dirt(FrameData* f, inout Surface r, GpuInstance* it, float3 local) {
    float much = (it.flags >> 20 & 15) / 15.0;
    if (much <= 0 || (it.flags & 0x40000) != 0) return;
    float2 q = local.zx + local.y;
    float low = saturate(1.15 - local.y * 1.15), veil = low * low * 0.8 + 0.25;
    float spots = blobs(q * 7) * 0.5 + blobs(q * 23) * 0.3 + blobs(q * 71) * 0.2;
    float k = saturate(much * veil * (0.35 + 1.5 * spots)) * (1 - 0.5 * f.wet);
    r.base = lerp(r.base, float3(0.13, 0.112, 0.09), k * 0.85);
    r.rough = lerp(r.rough, 0.85, k);
    r.metal *= 1 - k;
    r.coat *= 1 - k;
}

// A far wall draws its windows: surround, sill, shutters, sashes, string courses and shop fronts, each as soft as a pixel is wide.
// Returns false where there is glass.
float box1(float x, float lo, float hi, float w) { return saturate((x - lo) / w + 0.5) * saturate((hi - x) / w + 0.5); }
bool wall(inout Surface r, Tap s, float2 c, bool shop, float2 open, uint seed, uint house, float2 w) {
    float v = frac(s.uv.y);
    r.rough = 0.9;
    float3 trim = saturate(r.base * 1.12 + 0.05);
    // String course and the shade under it.
    r.base = lerp(r.base, trim, box1(v, 0, 0.035, w.y));
    r.base *= 1 - 0.35 * box1(v, 0.965, 0.995, w.y);
    if (shop) {
        float y = s.uv.y;
        float3 board = hash_colour(seed) * float3(0.10, 0.09, 0.07) + 0.012;
        float front = box1(c.x, -0.37, 0.37, w.x) * box1(y, -1, -0.08, w.y);
        float glass = box1(c.x, -0.33, 0.33, w.x) * box1(y, -0.8, -0.2, w.y) * (1 - box1(abs(c.x), 0, 0.012, w.x));
        if (glass > 0.5 && (house + seed) % 5 != 0) return false;
        r.base = lerp(r.base, board, front);
        r.rough = lerp(r.rough, 0.45, front);
        // The sign over the window, or a closed shutter.
        r.base = lerp(r.base, lerp(board, float3(0.6, 0.55, 0.42), 0.35 * box1(y, -0.165, -0.115, w.y) * box1(abs(c.x), 0, 0.2, w.x)), front * step(-0.19, y));
        if (glass > 0.5) r.base = float3(0.20, 0.20, 0.19) * (0.8 + 0.2 * sin(y * 260) * saturate(1.5 - w.y * 80));
        return true;
    }
    float inner = open.x * 0.5, y = c.y;
    r.base = lerp(r.base, trim, box1(c.x, -inner - 0.035, inner + 0.035, w.x) * box1(y, -0.03, open.y + 0.045, w.y));
    r.base = lerp(r.base, trim * 1.06, box1(c.x, -inner - 0.055, inner + 0.055, w.x) * box1(y, -0.04, -0.005, w.y));
    r.base *= 1 - 0.4 * box1(c.x, -inner - 0.05, inner + 0.05, w.x) * box1(y, -0.065, -0.04, w.y);
    uint how = hash(seed + 41) % 8;   // 0 and 1: closed, 2: none, else open against the wall
    float3 slat = (house & 3) == 0 ? float3(0.055, 0.085, 0.058) : (house & 3) == 1 ? float3(0.10, 0.075, 0.05) : float3(0.27, 0.25, 0.20);
    slat *= 0.82 + 0.3 * sin(y * 330) * saturate(1.5 - w.y * 100);
    float leafs = how < 2 ? box1(c.x, -inner, inner, w.x) : how == 2 ? 0 : box1(abs(c.x), inner + 0.01, open.x, w.x);
    leafs *= box1(y, 0, open.y, w.y);
    r.base = lerp(r.base, slat * (1 - 0.6 * box1(abs(c.x), 0, 0.008, w.x)), leafs);
    r.rough = lerp(r.rough, 0.6, leafs);
    if (how < 2) return true;
    float hole = box1(c.x, -inner, inner, w.x) * box1(y, 0, open.y, w.y);
    // Sashes: a frame, a middle post, one bar.
    float bars = 1 - box1(c.x, -inner + 0.018, inner - 0.018, w.x) * box1(y, 0.022, open.y - 0.022, w.y) * (1 - box1(abs(c.x), 0, 0.010, w.x)) * (1 - box1(y, open.y * 0.68, open.y * 0.68 + 0.018, w.y));
    if (hole > 0.5 && bars < 0.5) return false;
    r.base = lerp(r.base, float3(0.46, 0.44, 0.39) * (y > open.y - 0.05 ? 0.45 : 0.85), hole);
    r.rough = lerp(r.rough, 0.5, hole);
    return true;
}

// `n`, `tangent` in relative space; `to_eye` a unit vector; `flip` for the back of a two-sided face.
// `local` is the place in the model at rest, `hurt` how deep it was pushed in.
Surface surface(FrameData* f, GpuMaterial m, GpuInstance* it, Tap s, float3 n, float4 tangent, float3 to_eye, bool back, float3 place, float3 local = 0, float hurt = 0) {
    Surface r;
    r.model = m.model & 255;
    if ((m.model & 4096) != 0) { s.uv *= m.uv_scale; s.dx *= m.uv_scale; s.dy *= m.uv_scale; }
    float4 tint = float4(m.tint[0], m.tint[1], m.tint[2], m.tint[3]);
    if ((m.model & 256) != 0) tint.rgb *= rgb8(it.tint);
    r.base = tint.rgb;
    r.rough = tint.w;
    r.metal = m.params[0];
    r.occlusion = 1;
    r.coat = 0;
    r.emission = 0;
    float3 t = normalize(tangent.xyz - n * dot(n, tangent.xyz)), b = cross(n, t) * tangent.w;
    r.normal = n;
    if (r.model == 2) {
        bool far = (m.model & 16384) != 0;
        uint seed = it.seed;
        if (far) {
            // A wall that draws its own windows: uv counts bays and storeys.
            float2 at = floor(s.uv), c = float2(s.uv.x - at.x - 0.5, s.uv.y - at.y - m.params[2]);
            seed = hash(uint(int(at.x)) * 7919 + uint(int(at.y)) * 104729 + it.seed);
            bool shop = s.uv.y < 0;
            Tap w = { s.uv * 4.4 * m.uv_scale, s.dx * 4.4 * m.uv_scale, s.dy * 4.4 * m.uv_scale };
            if (m.albedo != 0) r.base *= tap(m.albedo, w).rgb;
            float2 wide = max(abs(s.dx) + abs(s.dy), 1e-4);
            if (wall(r, s, c, shop, float2(m.params[0], m.params[1]), seed, it.seed, wide)) {
                r.metal = 0;
                r.model = 0;
            } else {
                r.base = 0.02;
                s.uv = shop ? float2(c.x / 0.66 + 0.5, (s.uv.y + 0.8) / 0.6) : float2(c.x / m.params[0] + 0.5, c.y / m.params[1]);
                if (shop) m.model |= 2048;
                m.params[0] = 1; m.params[1] = 0.8; m.params[2] = 0.55; m.params[3] = 120;
            }
        }
        if (r.model == 2) {
            // Behind the pane; the pane itself reflects like glass.
            Fx* fx = fx_of(f);
            bool shop = (m.model & 2048) != 0, fine = shop ? fx.shops2 != 0 : fx.rooms2 != 0;
            uint atlas = m.albedo != 0 && !far ? m.albedo : shop ? (fine ? fx.shops2 : f.shops) : (fine ? fx.rooms2 : f.rooms);
            uint night = !fine ? 0 : shop ? fx.shops2_night : fx.rooms2_night;
            bool on = dusk(f) > (hash(seed + 5) & 255) / 255.0 * 0.6 + 0.2 && ((m.model & 2048) != 0 || (hash(seed + 9) & 7) < 3);
            float4 q = atlas == 0 ? float4(0.1, 0.1, 0.1, 1) : room(atlas, night, on ? 1 : 0, fine ? 512 : 1024, s.uv, float3(dot(-to_eye, t), dot(-to_eye, b), dot(to_eye, n)), seed, max(abs(s.dx), abs(s.dy)));
            r.rough = 0.04;
            r.metal = 0;
            r.coat = 1;
            // Little of the day gets in; goods near a shop's glass catch most of it. Two in five panes have a curtain.
            r.base = r.base * 0.5 + q.rgb * (shop ? lerp(0.16, 0.5, smoothstep(0.75, 0.15, s.uv.y)) : 0.10);
            uint veil = (m.model & 2048) != 0 ? 0 : hash(seed + 31) % 5;
            if (veil > 2) {
                float fold = 0.85 + 0.15 * sin(s.uv.x * 40), in_front = veil == 3 ? 1 : smoothstep(0.22, 0.26, abs(s.uv.x - 0.5));
                r.base = lerp(r.base, float3(0.30, 0.29, 0.26) * fold, in_front * 0.8);
            }
            if (on && m.params[3] > 0) {
                // Warm rooms, a few cold ones, and some with only one lamp on.
                float3 lamp = (hash(seed + 21) & 15) == 0 ? float3(0.62, 0.8, 1) : float3(m.params[0], m.params[1], m.params[2]);
                float pooled = lerp(0.35, 1, saturate(1.3 - length(s.uv - float2(0.3 + 0.4 * (hash(seed + 3) & 1), 0.8))));
                // A picture taken by lamp light brings its own warmth and pools of light.
                r.base = saturate(night != 0 ? lerp(1, lamp, 0.35) * q.rgb * (veil > 2 ? 0.7 : 1) : lamp * (q.rgb * q.rgb * 1.6 + 0.02) * pooled);
                r.emission = m.params[3] * (night != 0 ? 0.16 : 0.22) * (0.45 + (hash(seed + 13) & 255) / 255.0);
            }
            // By day most shops have their lamps on too; it shows where the street is in shade.
            else if (shop && m.params[3] > 0 && (hash(seed + 17) & 7) > 1) r.emission = 900;
            r.normal = n;
            return r;
        }
    } else if (m.albedo != 0) r.base *= tap(m.albedo, s).rgb;
    if (m.arm != 0 && (m.model & 16384) == 0) {
        float3 a = tap(m.arm, s).rgb;
        r.occlusion = a.r;
        r.rough *= a.g;
        r.metal *= a.b;
    }
    if (m.normal != 0 && (m.model & 16384) == 0) {
        float2 xy = (tap(m.normal, s).rg * 2 - 1) * (m.params[1] == 0 ? 1 : m.params[1]);
        r.normal = normalize(t * xy.x + b * xy.y + n * sqrt(saturate(1 - dot(xy, xy))));
    }
    // Plaster ages: rain and soot darken it in broad clouds and runs, sun bleaches it, and mended places keep another tone.
    if ((m.model & 4096) != 0 && m.porosity > 0.75 && abs(n.y) < 0.3) {
        float side = place.x * n.z - place.z * n.x;
        float2 w = float2(side, place.y);
        float cloud = blobs(w * 0.21 + 7) * 0.6 + blobs(w * 0.83 + 31) * 0.4, runs = blobs(float2(side * 2.3, place.y * 0.17) + 53);
        r.base *= lerp(0.80, 1.10, cloud) * lerp(0.90, 1.03, runs);
        float mend = smoothstep(0.71, 0.73, blobs(w * float2(0.31, 0.44) + 97));
        r.base *= lerp(float3(1, 1, 1), float3(1.07, 1.05, 1.02), mend);
    }
    if (r.model == 1) paint(f, r, it, local, hurt, length(max(abs(s.dx), abs(s.dy))), t, b);
    if ((m.model & 2048) != 0) {
        float3 c = float3(m.params[0], m.params[1], m.params[2]);
        float peak = max(c.r, max(c.g, c.b));
        r.metal = 0;
        // Lamp groups of vehicles follow the instance; everything else burns from dusk on.
        uint group = m.model >> 16;
        float on = group > 4 ? 0 : group != 0 ? it.flags >> (7 + group) & 1 : dusk(f);
        if (group == 1 && (it.flags & CAR_HIGH) != 0) on = 1.8;
        // The same lens burns low as a rear lamp and high as a brake lamp.
        if (group == 2) on = (it.flags & CAR_BRAKE) != 0 ? 1 : on * 0.06;
        if (group == 3 && (it.flags & (local.x < 0 ? CAR_LEFT : CAR_RIGHT)) != 0) on = 1;
        // Classes 5 to 7 are the red, green and yellow of a signal.
        if (group > 4 && (it.flags & 16) != 0) on = float(f.signal_count == 0 ? group == 6 : it.seed < f.signal_count && f.signals[it.seed] == group - 5);
        r.emission = m.params[3] * peak * on;
        if (r.emission > 0) r.base = c / max(peak, 1e-4);
    }
    if (m.model >> 16 == 0 || r.model == 1) dirt(f, r, it, local);
    if (r.model == 1) r.normal = normalize(r.normal + beads(f, local, n, t, b, ddx_local(f, it, local).x) * r.coat);
    // Dry stone that soaks up water has open grains: it does not shine like a photograph's gloss map says.
    if (n.y > 0.7) r.rough = max(r.rough, 0.68 * smoothstep(0.1, 0.4, m.porosity) * (1 - r.metal));
    if (f.wet > 0 && r.metal < 0.5) rain_on(f, m, r, n, place, length(max(abs(s.dx), abs(s.dy))) / max(m.uv_scale, 1e-3));
    r.base = saturate(r.base);
    r.rough = clamp(r.rough, 0.03, 1);
    if (back) r.normal = -r.normal;
    // A normal map may turn a normal away from the eye; a mirror there would look inside the thing.
    float away = dot(r.normal, to_eye);
    if (away < 0.02) r.normal = normalize(r.normal + to_eye * (0.02 - away));
    return r;
}

struct Packed { float4 gb0; uint gb1; float4 gb2; };
Packed pack(Surface s) {
    Packed p;
    p.gb0 = float4(sqrt(s.base), s.occlusion);
    uint2 o = uint2(round(saturate(oct_encode(s.normal) * 0.5 + 0.5) * 4095));
    p.gb1 = o.x | o.y << 12 | uint(round(sqrt(s.rough) * 255)) << 24;
    p.gb2 = float4(s.metal, s.coat, saturate(log2(1 + s.emission) / 20), s.model / 255.0);
    return p;
}
Surface unpack(uint2 p) {
    float4 a = tex2d[IMG_GB0][p], c = tex2d[IMG_GB2][p];
    uint b = tex_u[IMG_GB1][p];
    Surface s;
    s.base = a.rgb * a.rgb;
    s.occlusion = a.a;
    s.normal = oct_decode(float2(b & 4095, b >> 12 & 4095) / 4095 * 2 - 1);
    float r = (b >> 24) / 255.0;
    s.rough = max(r * r, 0.03);
    s.metal = c.r;
    s.coat = c.g;
    s.emission = exp2(c.b * 20) - 1;
    s.model = uint(round(c.a * 255));
    return s;
}
