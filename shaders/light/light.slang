// Shading shared by the light pass and the glass pass. Lit values leave multiplied by the exposure.
#pragma once
#include "../material/surface.slang"
#include "../atmos/air.slang"

float ggx_d(float nh, float a) { float d = nh * nh * (a * a - 1) + 1; return a * a / (PI * d * d); }
float ggx_v(float nl, float nv, float a) {
    float k = a * a;
    return 0.5 / max(nl * sqrt(nv * nv * (1 - k) + k) + nv * sqrt(nl * nl * (1 - k) + k), 1e-5);
}
// Written out: `pow` with a whole number is a logarithm and an exponential to the card.
float fifth(float x) { float q = x * x; return q * q * x; }
float3 fresnel(float3 f0, float c) { float k = fifth(1 - c); return f0 + (saturate(f0.g * 50) - f0) * k; }

// Reflectance of the split sum: scale of f0 and what is added (Karis).
float2 env_brdf(float rough, float nv) {
    float4 r = rough * float4(-1, -0.0275, -0.572, 0.022) + float4(1, 0.0425, 1.04, -0.04);
    float a = min(r.x * r.x, exp2(-9.28 * nv)) * r.x + r.y;
    return float2(-1.04, 1.04) * a + r.zw;
}

float3 irradiance(SkyState* s, float3 n) {
    float b[9] = { 0.282095, 0.488603 * n.y, 0.488603 * n.z, 0.488603 * n.x, 1.092548 * n.x * n.y, 1.092548 * n.y * n.z, 0.315392 * (3 * n.z * n.z - 1), 1.092548 * n.x * n.z, 0.546274 * (n.x * n.x - n.y * n.y) };
    float3 e = 0;
    for (uint k = 0; k < 9; k++) e += s.sh[k].rgb * b[k];
    return max(e, 0);
}
float3 sky_mirror(float3 r, float rough) { return tex_cube[IMG_SKYSPEC].SampleLevel(samplers[CLAMP], r, rough * 4).rgb; }

uint cascade_of(FrameData* f, float3 p, out float3 uvz) {
    for (uint i = 0; i < CASCADES; i++) {
        float3 c = mul(f.views[i + 1].clip_from_rel, float4(p, 1)).xyz;
        if (all(abs(c.xy) < 0.97)) { uvz = float3(c.xy * 0.5 + 0.5, c.z); return i; }
    }
    uvz = 0;
    return CASCADES;
}

// The geometric normal from depth: the shadow's offset must not follow the normal map.
float3 flat_normal(FrameData* f, uint2 p, float d, float3 at, float3 fallback) {
    int2 e = int2(f.size) - 1;
    Texture2D<float4> t = tex2d[IMG_DEPTH];
    float l = t[max(int2(p) - int2(1, 0), 0)].r, r = t[min(int2(p) + int2(1, 0), e)].r, u = t[max(int2(p) - int2(0, 1), 0)].r, b = t[min(int2(p) + int2(0, 1), e)].r;
    float2 px = 1.0 / f.size, uv = (p + 0.5) * px;
    bool side = abs(l - d) < abs(r - d), top = abs(u - d) < abs(b - d);
    // Depth runs straight over a plane. Where it does not, the side counts whose next pixel goes on in line: at a low angle paint
    // a hair above the road looks closer to it than the road's own next pixel.
    if (abs(l + r - 2 * d) > d * 1e-4) side = abs(2 * l - t[max(int2(p) - int2(2, 0), 0)].r - d) < abs(2 * r - t[min(int2(p) + int2(2, 0), e)].r - d);
    if (abs(u + b - 2 * d) > d * 1e-4) top = abs(2 * u - t[max(int2(p) - int2(0, 2), 0)].r - d) < abs(2 * b - t[min(int2(p) + int2(0, 2), e)].r - d);
    float3 x = side ? at - rel_at(f, uv - float2(px.x, 0), l) : rel_at(f, uv + float2(px.x, 0), r) - at;
    float3 y = top ? at - rel_at(f, uv - float2(0, px.y), u) : rel_at(f, uv + float2(0, px.y), b) - at;
    float3 n = cross(y, x);
    float len = length(n);
    // A thing one pixel wide has only sky beside it, which is infinitely far.
    if (!(len > 1e-12 && len < 1e12)) return fallback;
    n /= len;
    return dot(n, at) > 0 ? -n : n;
}

// Layers 0 to 4 hold what stands, 5 to 7 what moves in the three near cascades. `fixed` is the light without what moves.
float sun_at(FrameData* f, uint k, float2 uv, float z, out float fixed) {
    float lit = tex_layers[IMG_SHADOW].SampleCmpLevelZero(compare[SHADOW_BORDER], float3(uv, still_layer(f, k)), z);
    fixed = lit;
    if (k < 3 && f.dyn_count != 0) lit *= tex_layers[IMG_SHADOW].SampleCmpLevelZero(compare[SHADOW_BORDER], float3(uv, 5 + k), z);
    return lit;
}

// One look at the cascades for a place some ray has found, or -1 where none reaches.
float sun_tap(FrameData* f, float3 p, float3 n) {
    float3 c;
    uint k = cascade_of(f, p + n * 0.05, c);
    if (k == CASCADES) return -1;
    float texel = f.cascade_texel[k], fixed;
    c = mul(f.views[k + 1].clip_from_rel, float4(p + n * max(texel * 2, 0.04), 1)).xyz;
    return sun_at(f, k, c.xy * 0.5 + 0.5, c.z, fixed);
}

// Sunlight that arrives, with a penumbra that grows with the distance to the caster. `passing` is the part that only moving things hide.
float sun_shadow(FrameData* f, float3 p, float3 n, float2 pixel, out uint cascade, out float passing) {
    passing = 0;
    float3 key = f.sun_dir.y < -0.12 ? f.moon_dir : f.sun_dir, c;
    cascade = cascade_of(f, p, c);
    if (cascade == CASCADES) return 1;
    float texel = f.cascade_texel[cascade], slope = saturate(1 - dot(n, key));
    float turn = ign(pixel, f.frame) * 2 * PI;
    float2 x = float2(cos(turn), sin(turn)), y = float2(-x.y, x.x);
    c = mul(f.views[cascade + 1].clip_from_rel, float4(p + n * texel * (0.8 + 2.2 * slope), 1)).xyz;
    c.xy = c.xy * 0.5 + 0.5;
    // Depth spans `range` metres; clip z grows towards the light.
    float range = 1 / length(float3(f.views[cascade + 1].clip_from_rel[2].xyz)), uv_m = 1 / (texel * 2048);
    float radius = 1.5 * texel;
    if (cascade < 3) {
        float gap = 0, found = 0;
        float search = min(0.6, 24 * texel);
        for (uint i = 0; i < 6; i++) {
            float r = sqrt((i + 0.5) / 6), a = i * 2.399963;
            float2 o = (x * cos(a) + y * sin(a)) * r * search * uv_m;
            float d = tex_layers[IMG_SHADOW].SampleLevel(samplers[POINT_CLAMP], float3(c.xy + o, still_layer(f, cascade)), 0);
            if (f.dyn_count != 0) d = max(d, tex_layers[IMG_SHADOW].SampleLevel(samplers[POINT_CLAMP], float3(c.xy + o, 5 + cascade), 0));
            if (d > c.z + (texel + r * search * slope) / range) { gap += (d - c.z) * range; found++; }
        }
        if (found == 0) return 1;
        // The sun is 0.53 degrees wide.
        radius = clamp(gap / found * 0.0047, 1.2 * texel, search);
    }
    float lit = 0, all = 0;
    static const uint COUNT[4] = { 4, 6, 10, 16 };
    const uint N = COUNT[level_of(f, 2) & 3];
    // The widest four looks come first: where they agree on full light or full shade, the others would too.
    turn += (N - 1) * 2.399963;
    float2 d = float2(cos(turn), sin(turn)) * radius;
    for (uint n = 0; n < N; n++) {
        if (n == 4 && (lit == 0 || lit == 4)) return lit / 4;
        float r = sqrt((N - n - 0.5) / N);
        float2 o = d * r * uv_m;
        // The next look back along the spiral.
        d = float2(d.x * -0.7373688 + d.y * 0.6754903, d.y * -0.7373688 - d.x * 0.6754903);
        float fixed;
        lit += sun_at(f, cascade, c.xy + o, c.z + r * radius * slope * 0.5 / range, fixed);
        all += fixed;
    }
    passing = (all - lit) / N;
    return lit / N;
}

// Height of what the picture shows on the line to `at`, at the depth `z`: paint and iron lie flat and shade nothing.
float above(FrameData* f, float3 at, float z) { return at.y * z / max(dot(at, f.ahead), 1e-3); }

// What the cascades are too coarse for: where a foot, a tyre or a kerb touches the ground.
float contact(FrameData* f, float3 p, float3 n, float3 key, float2 pixel) {
    float z = dot(p, f.ahead);
    if (z > 45) return 1;
    float reach = 0.12 + 0.012 * z, lift = ign(pixel + 3.3, f.frame);
    float3 from = p + n * (0.004 + 0.0008 * z);
    const uint STEPS = 8;
    float shade = 0;
    // On the picture and in height the steps are even.
    float4 at = mul(f.clip_from_rel, float4(from, 1)), way = mul(f.clip_from_rel, float4(key * reach, 0));
    for (uint i = 0; i < STEPS; i++) {
        float4 c = at + way * ((i + lift) / STEPS);
        float2 uv = c.xy / c.w * 0.5 + 0.5;
        if (c.w < f.near || any(uv < 0) || any(uv >= 1)) break;
        float d = tex2d[IMG_DEPTH][uint2(uv * f.size)].r;
        float over = d == 0 ? -1 : c.w - f.near / d;
        float low = 0.004 + 0.0015 * z, deep = 0.10 + 0.01 * z;
        if (over <= low || over >= deep) continue;
        // Each bound is a slope and no step: where a look just meets or just misses, single pixels would stand out as dots.
        float hit = saturate((over - low) / (2 * low)) * saturate((deep - over) / (0.4 * deep)) * saturate((above(f, from + key * (reach * (i + lift) / STEPS), c.w - over) - p.y - 0.035) / 0.03);
        shade = max(shade, hit * (1 - 0.6 * float(i * i) / (STEPS * STEPS)));
        if (hit > 0.95) break;
    }
    return 1 - shade * saturate((45 - z) / 15);
}

// One layer lit by a small far source.
float3 direct(Surface s, float3 v, float3 l, float3 f0, float3 diffuse, float share) {
    float nl = dot(s.normal, l), nv = max(dot(s.normal, v), 1e-3);
    if (s.model == 3) {
        // A leaf scatters to both sides, and the leaves of a twig stand every way: no hard edge between lit and unlit.
        float front = saturate((nl + 0.3) / 1.3), behind = saturate((0.35 - nl) / 1.35), glint = pow(saturate(dot(normalize(v + l), s.normal)), 24) * 0.04;
        return (diffuse * front + s.base * float3(1.3, 1.2, 0.4) * 0.75 * behind + glint) / PI * share;
    }
    // Under skin light spreads, red the farthest, and it leaks past the edge of the shade.
    float3 soft = s.model == 7 ? pow(saturate((nl + float3(0.24, 0.11, 0.07)) / (1 + float3(0.24, 0.11, 0.07))), float3(1.27, 1.11, 1.06)) : nl;
    if (nl <= 0) return s.model == 7 ? diffuse / PI * soft * share : 0;
    float3 h = normalize(v + l);
    // Hair is no smooth cap: each strand turns its own way, so the highlight is broad, weak and has the colour of the hair, also where the sun grazes it.
    bool hair = s.model == 8;
    float a = max(s.rough * s.rough, hair ? 0.45 : 0.0025), nh = saturate(dot(s.normal, h)), vh = saturate(dot(v, h));
    float3 spec = ggx_d(nh, a) * ggx_v(nl, nv, a) * (hair ? f0 * lerp(1, s.base / max(luma(s.base), 0.01), 0.7) * lerp(0.35, 1.1, saturate(luma(s.base) * 4)) : fresnel(f0, vh) * (s.model == 3 ? 0.15 : 1));
    float3 c = diffuse / PI * (1 - fresnel(f0, vh)) * soft + spec * nl;
    if (s.coat > 0) {
        float k = 0.04 + 0.96 * fifth(1 - vh);
        c = c * (1 - k * s.coat) + s.coat * k * ggx_d(nh, 0.003) * ggx_v(nl, nv, 0.003) * nl;
    }
    return c * share;
}

// `direct` for a small lamp on what has one plain layer, without the square roots and quotients that the loop over the lamps can share.
struct Plain { float3 f0, matt; float a2, nv, true_nv, veil; };
Plain plain_of(Surface s, float3 v, float3 f0, float3 diffuse) {
    Plain q;
    float a = max(s.rough * s.rough, 0.0025);
    q.f0 = f0; q.matt = diffuse / PI; q.a2 = a * a; q.true_nv = dot(s.normal, v); q.nv = max(q.true_nv, 1e-3);
    q.veil = sqrt(q.nv * q.nv * (1 - q.a2) + q.a2);
    return q;
}
float3 lamp_on(Plain q, float nl, float vl) {
    // v + l without its length, whose square is `hh`.
    float hh = max(2 + 2 * vl, 1e-6), nh = max(q.true_nv + nl, 0), d = min(nh * nh, hh) * (q.a2 - 1) + hh;
    float3 f = fresnel(q.f0, min(0.5 * sqrt(hh), 1));
    float glint = q.a2 * hh * hh * 0.5 / (PI * d * d * max(nl * q.veil + q.nv * sqrt(nl * nl * (1 - q.a2) + q.a2), 1e-5));
    return (q.matt * (1 - f) + f * glint) * nl;
}

struct Lit { float3 colour; float shadow; float passing; uint cascade; };

// `LightRec.tint` holds the same, ready made.
float3 kelvin(float t) {
    // Planck by a fit, normalised to luminance 1.
    t = clamp(t, 1500, 12000) / 100;
    float3 c = t <= 66 ? float3(1, saturate(0.39008 * log(t) - 0.63184), t <= 19 ? 0 : saturate(0.54321 * log(t - 10) - 1.19625))
                       : float3(saturate(1.29294 * pow(t - 60, -0.13320)), saturate(1.12989 * pow(t - 60, -0.07551)), 1);
    c = pow(c, 2.2);
    return c / luma(c);
}

// Two numbers a pixel that fill the square evenly over the frames and share nothing with the neighbours' (R2 sequence).
float2 spread_at(uint2 p, uint frame, uint salt) {
    uint h = hash(p.x + hash(p.y + salt)), g = hash(h + 1);
    return frac(float2(h & 0xffffff, g & 0xffffff) / 16777216.0 + float2(0.7548776662, 0.5698402910) * (frame & 1023));
}
// A microfacet normal among those the eye can see (Heitz 2018).
float3 facet_of(float3 n, float3 v, float a, float2 u) {
    float3 t = normalize(cross(abs(n.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0), n)), b = cross(n, t);
    float3 w = normalize(float3(a * dot(v, t), a * dot(v, b), dot(v, n)));
    float l = w.x * w.x + w.y * w.y;
    float3 t1 = l > 0 ? float3(-w.y, w.x, 0) / sqrt(l) : float3(1, 0, 0), t2 = cross(w, t1);
    float r = sqrt(u.x), p = 2 * PI * u.y, x = r * cos(p), y = r * sin(p), s = 0.5 * (1 + w.z);
    y = (1 - s) * sqrt(max(1 - x * x, 0)) + s * y;
    float3 h = x * t1 + y * t2 + sqrt(max(1 - x * x - y * y, 0)) * w;
    return normalize(t * h.x * a + b * h.y * a + n * max(h.z, 0));
}
// Rougher than this a surface mirrors only the mean of what is around it.
static const float ROUGH_END = 0.42;
// How much of the mirror rays counts: rough stone still shows the sky at a low angle.
float mirror_share(float rough, float nv) { float end = lerp(0.85, ROUGH_END, smoothstep(0.05, 0.4, nv)); return smoothstep(end, end - 0.12, rough); }
// Which of its four pixels a place of the half-size pictures stands for in this frame.
uint2 half_pixel(FrameData* f, uint2 p) { uint k = f.frame & 3; return min(p * 2 + uint2(k == 1 || k == 2, k == 1 || k == 3), f.size - 1); }

// ---- Lamps ----

// What a low-beam headlamp sends along `d`, as a factor on an even ball of light. A real one is shaped for the road: even light from
// the bumper to the cut-off, which climbs to the right, and a trace above it for signs. The full beam adds a spear along the axis.
float beam(LightRec* q, float3 d) {
    float z = dot(d, q.dir);
    if (z < 0.2) return 0;
    float3 side = normalize(cross(q.dir, float3(0, 1, 0)));
    float h = dot(d, side) / z, v = (d.y - q.dir.y * z) / z, under = 0.10 * clamp(h - 0.02, 0, 0.10) - v;
    // Where this ray meets a level road, and the candela that give `EVEN` lux there; the far end gets what the lamp can do.
    static const float HIGH = 0.65, EVEN = 5, MOST = 11000;
    float far = HIGH / max(under + 0.016, 0.016), want = EVEN * far * far * far / HIGH;
    float cd = want * MOST / (want + MOST) * smoothstep(1.0, 4.5, far) * smoothstep(-0.007, 0.006, under);
    cd *= exp(-h * h * lerp(3.5, 22, saturate(far / 32)));
    cd += 60 * exp(-h * h * 4 - v * v * 30);
    float low = cd * (4 * PI / 1200);
    return q.range > 100 ? low * 0.6 + 260 * exp(-(h * h * 60 + v * v * 160)) : low;
}
// A street lamp as a factor on an even ball of light, whose mean it keeps; `down` is 1 straight below it. The paving ten metres off gets as much
// as the paving at its foot, and what is beside and above it a fifth.
float street_optic(float down) { float c = max(down, 0.42); return 0.18 + 0.60 * smoothstep(0.0, 0.35, down) / (c * c); }
// Illuminance on a plane that faces the lamp, lux.
float3 lamp_light(LightRec* q, float3 to_lamp, float d2) {
    float window = saturate(1 - pow(d2 / (q.range * q.range), 2));
    if (window <= 0) return 0;
    float cone = 1;
    if (q.kind == 4) cone = street_optic(to_lamp.y);
    else if (q.kind == 2) cone = beam(q, -to_lamp);
    else if (q.kind == 3) { float e = cos(q.cone), t = saturate((dot(-to_lamp, q.dir) - e) / max(1 - e, 0.002)); cone = t * t * t * 3.6 / max(1 - e, 0.002); }
    else if (q.kind != 0) { float e = cos(q.cone); cone = smoothstep(e, lerp(e, 1, 0.4), dot(-to_lamp, q.dir)) / max(1 - e, 0.02) * 2; }
    return float3(q.tint & 1023, q.tint >> 10 & 1023, q.tint >> 20) * (4.0 / 1023) * (q.lumens / (4 * PI) * cone * window * window / max(d2, 0.02));
}
uint* grid_at(FrameData* f, float3 at) {
    float2 c = (at.xz - f.eye.xz) / GRID_CELL + GRID_SIDE * 0.5;
    if (f.light_count == 0 || any(c < 0) || any(c >= GRID_SIDE)) return nullptr;
    uint2 k = uint2(c);
    return f.light.grid + (k.y * GRID_SIDE + k.x) * GRID_ROOM;
}
// The floodlights that may reach a place, a count and their numbers, or null. They count at any distance, unlike street lamps.
static const uint FLOOD_COLUMNS = 240, FLOOD_ROWS = 240, FLOOD_ROOM = 32;
static const float2 MAP_LOW = float2(-1728, -1152);
uint* floods_at(FrameData* f, float3 at) {
    if (f.light.flood_count == 0) return nullptr;
    float2 c = (at.xz - MAP_LOW) / 16;
    bool off = any(c < 0) || c.x >= FLOOD_COLUMNS || c.y >= FLOOD_ROWS;
    uint* q = f.light.floods + (off ? FLOOD_COLUMNS * FLOOD_ROWS : uint(c.y) * FLOOD_COLUMNS + uint(c.x)) * FLOOD_ROOM;
    if (q[0] == 0) return nullptr;
    return q;
}
// Street lamps near a place, then its floodlights.
struct Lamps { uint* near; uint* far; uint street, count; };
Lamps lamps_at(FrameData* f, float3 at) {
    Lamps r;
    r.near = grid_at(f, at);
    r.far = floods_at(f, at);
    r.street = r.near == nullptr ? 0 : r.near[0];
    r.count = r.street + (r.far == nullptr ? 0 : r.far[0]);
    return r;
}
LightRec* lamp_of(FrameData* f, Lamps l, uint i) {
    return i < l.street ? f.lights + l.near[i + 1] : (LightRec*)(f.light.floods + (FLOOD_COLUMNS * FLOOD_ROWS + 1) * FLOOD_ROOM) + l.far[i - l.street + 1];
}

// Light of the street lamps, lux, on what lies beyond the lamps that are lights of their own.
float3 glow_cell(FrameData* f, int2 c, float y, float3 n) {
    if (any(c < 0) || c.x >= 960 || c.y >= 960) return 0;
    float4 a = f.light.glow[(c.y * 960 + c.x) * 2], b = f.light.glow[(c.y * 960 + c.x) * 2 + 1];
    if (a.z <= 0) return 0;
    // Above and below the lamps their light falls off and comes at a slant.
    float up = a.w - y, k = b.x * b.x / (b.x * b.x + up * up);
    return b.yzw * (max(n.x * a.x + n.z * a.y + n.y * a.z * up / b.x, 0) * k * sqrt(k) + 0.06 * a.z * k) * street_optic(up * sqrt(k) / b.x);
}
float3 glow_on(FrameData* f, float3 at, float3 n, float away) {
    float share = f.lamps_far <= 0 ? 0 : saturate((away / f.lamps_far - 0.8) * 5);
    if (share <= 0) return 0;
    float2 g = (at.xz - MAP_LOW) / 4 - 0.5;
    int2 c = int2(floor(g));
    float2 t = g - c;
    return share * lerp(lerp(glow_cell(f, c, at.y, n), glow_cell(f, c + int2(1, 0), at.y, n), t.x), lerp(glow_cell(f, c + int2(0, 1), at.y, n), glow_cell(f, c + 1, at.y, n), t.x), t.y);
}
// What the half-size light passes found around a pixel.
// `gloss` is the same light about the mirrored direction; `mirror` what the mirror rays saw, negative without any.
struct Around { float3 light; float lamps; float3 gloss; float3 mirror; };
Around around_at(FrameData* f, uint2 p, float3 rel, float3 n) {
    uint2 half = (f.size + 1) / 2;
    float2 g = (p + 0.5) * 0.5 - 0.5;
    int2 low = int2(floor(g));
    float2 t = g - low;
    float4 a = 0;
    float3 b = 0;
    float sum = 0, z = dot(rel, f.ahead), slope = max(abs(dot(n, normalize(rel))), 0.05);
    for (uint k = 0; k < 4; k++) {
        int2 o = int2(k & 1, k >> 1), q = clamp(low + o, 0, int2(half) - 1);
        float4 m = tex2d[IMG_KEEP + (f.frame & 1)][q];
        if (m.x == 0) continue;
        float w = ((o.x == 1 ? t.x : 1 - t.x) * (o.y == 1 ? t.y : 1 - t.y) + 0.02) * (exp(-abs(m.x - z) / (z * 0.004 / slope + 0.01)) + 1e-4) * (pow(saturate(dot(oct_decode(m.zw), n)), 8) + 1e-3);
        a += tex2d[IMG_GI_B][q] * w;
        b += tex2d[IMG_GI_B2][q].xyz * w;
        sum += w;
    }
    Around r = { float3(0), 1, float3(0), float3(-1) };
    float4 mirror = tex2d[IMG_MIRROR + (f.frame & 1)][p];
    if (mirror.a > 0) r.mirror = mirror.rgb / f.exposure.now;
    if (sum <= 0) return r;
    a /= sum;
    b /= sum;
    // The full-size normal leans towards the light or away from it.
    float3 lean = a.yzw / max(a.x, 1e-6);
    float even = max(length(lean), 1e-3), k = (0.45 + 0.8 * dot(lean, n)) / (0.45 + 0.8 * min(even, 0.67));
    float3 c = max(float3(a.x + b.x - b.y, a.x + b.y, a.x - b.x - b.y), 0);
    r.light = c * clamp(k, 0.35, 1.5);
    r.gloss = c * clamp((0.45 + 0.8 * dot(lean, reflect(normalize(rel), n))) / (0.45 + 0.8 * min(even, 0.67)), 0.2, 1.8);
    r.lamps = b.z;
    return r;
}

// `around.lamps` is the part of the lamps' light that gets here.
Lit light_up(FrameData* f, Surface s, float3 p, float3 geo_n, float ao, float2 pixel, Around around, bool body) {
    // The picture is balanced for the lamps at night, which would turn their light on leaves to lime: a crown under a lantern is olive.
    if (s.model == 3) s.base = lerp(s.base, luma(s.base) * float3(1.12, 0.96, 0.62), 0.6 * saturate(-0.2 - f.sun_dir.y * 10));
    float3 v = normalize(-p), f0 = lerp(0.04, s.base, s.metal), diffuse = s.base * (1 - s.metal);
    float nv = saturate(dot(s.normal, v));
    Lit r;
    float3 key = f.sun_dir.y < -0.12 ? f.moon_dir : f.sun_dir;
    // A head has coarse triangles, and each would turn to the sun or away on its own: bodies go by their smooth normal, a little off the skin.
    float3 side = body ? s.normal : geo_n, off = body ? p + side * 0.012 : p;
    bool faces = dot(side, key) > (s.model == 7 ? -0.3 : 0) || s.model == 3;
    r.shadow = r.passing = 0;
    r.cascade = CASCADES;
    // The first metre of a crown lets the sun through.
    // Waves tear the shade of a roof on a river apart: each look asks a place some metres off.
    if (s.model == 5) { float2 o = spread_at(uint2(pixel), f.frame, 71) - 0.5; off += float3(o.x, 0, o.y) * min(length(p) * 0.12, 9); }
    // Under rain clouds and by a thin moon even the brightest glint would stay below one step of the screen: then nobody asks for its shadow.
    if (faces) {
        float veil = cloud_shade(f, p), a = max(s.rough * s.rough, 0.0025);
        if (luma(f.sky.sun) * veil * f.exposure.now * (0.32 + 0.003 / (a * a) + 300 * s.coat) > 0.0003)
            r.shadow = sun_shadow(f, s.model == 3 ? p + key * 0.8 : off, side, pixel, r.cascade, r.passing) * veil;
    }
    if (r.shadow > 0 && s.model != 3) r.shadow *= contact(f, off, side, key, pixel);
#ifdef HAVE_RAYS
    // The far bank hides a low sun from the river, and the shadow maps end before it: the glitter would lie in bands with hard ends.
    if (s.model == 5 && r.shadow > 0 && key.y < 0.35 && dot(p, p) > 900 && dot(normalize(v + key), s.normal) > 0.97) r.shadow *= clear_way(f.eye + off + float3(0, 0.1, 0), key, 900, MASK_FIXED);
#endif
    float3 c = direct(s, v, key, f0, diffuse, r.shadow) * f.sky.sun;

    Lamps lamps = lamps_at(f, f.eye + p);
    c += diffuse / PI * glow_on(f, f.eye + p, s.normal, length(p));
    // Where next to none of their light arrives, as behind a wall, nobody could tell them apart.
    if (lamps.count != 0 && around.lamps > 0.002) {
        float3 sum = 0;
        float least = s.rough > 0.35 ? 0.003 * PI * luma(around.light) : 0;
        bool plain = s.coat <= 0 && s.model != 3 && s.model != 7 && s.model != 8;
        Plain flat = plain_of(s, v, f0, diffuse);
        for (uint i = 0; i < lamps.count; i++) {
            LightRec* q = lamp_of(f, lamps, i);
            float3 d = q.pos - f.eye - p;
            float d2 = dot(d, d);
            if (d2 >= q.range * q.range) continue;
            if (dot(s.normal, d) <= 0 && s.model != 3 && s.model != 7) continue;
            float3 l = d / sqrt(d2);
            float3 falls = lamp_light(q, l, d2);
            // While the sky is still bright most lamps add nothing that anybody could see.
            if (falls.g * around.lamps <= least) continue;
            if (q.kind != 2) { sum += (plain ? lamp_on(flat, dot(s.normal, l), dot(v, l)) : direct(s, v, l, f0, diffuse, 1)) * falls; continue; }
            // What stands right before a headlamp gets a hundred times the light of the street. The light is pressed together and not what comes back
            // from it, or a black tyre and a white bumper would end in the same milky grey.
            falls /= 1 + 0.25 * saturate(dot(s.normal, l)) * luma(falls) * f.exposure.now;
            // A wet road mirrors an oncoming lamp many times over white: its lobe is as wide as a lens at least, and keeps what tells puddle from film.
            float rough = s.rough;
            s.rough = sqrt(rough * rough + 0.026);
            float3 e = direct(s, v, l, f0, diffuse, 1) * falls;
            s.rough = rough;
            // By a power and not to a limit, or the streak would be one even column.
            sum += e / pow(1 + 1.5 * luma(e) * f.exposure.now, 0.7);
        }
        c += sum * around.lamps;
    }

    // The rays know no people and lose the foot of a table in their filter: what stands close to a ground shades it more than a slice of the
    // depth picture tells.
    ao *= lerp(ao, 1, smoothstep(0.65, 1.0, ao));
    ao *= s.occlusion;
    // Under crowns and on slopes rays find next to nothing at night; the eye still makes out the ground there.
    // Not where it is set for lamps: the shade of a lit street would turn blue.
    float used = night_lift(f) > 1 ? smoothstep(2.0, 0.6, f.exposure.ev) : 0;
    if (used > 0) around.light = max(around.light, irradiance(f.sky, s.normal) * 1.5 * used * (1 - 1 / night_lift(f)));
    bool leaf = s.model == 3;
    if (leaf) {
        ao = lerp(ao, s.occlusion, 0.7);
        // The rays start inside the crown and find it darker than it is: the sky shines in between the leaves.
        around.light = max(around.light, irradiance(f.sky, normalize(s.normal + float3(0, 0.7, 0))) * 0.6 * s.occlusion);
    }
    // Light that bounced inside a crevice has its colour (Jimenez). The rays saw the large shapes already.
    float3 a = 2.0404 * diffuse - 0.3324, b = -4.7951 * diffuse + 0.6417, k = 2.7552 * diffuse + 0.6903;
    // Under a roof the probes give too much of the day: calibrated on arcade walls against whole paths.
    // A cornice is no roof: two metres before the wall the sky is open. Its edge on the squares of the map stood as stripes down the wall.
    float roof = saturate(f.sun_dir.y * 12);
    // Somebody is under a roof as a whole: along the flat normals of a face the triangles of a brow would look for the sky each on its own.
    if (roof > 0) roof *= 1 - open_sky(f, f.eye + p + (body ? 0 : geo_n * 0.6), true);
    if (roof > 0 && !body && abs(geo_n.y) < 0.7) roof *= 1 - open_sky(f, f.eye + p + geo_n * 2.4, true);
    around.light *= 1 - 0.45 * roof;
    around.gloss *= 1 - 0.45 * roof;
    float3 open = lerp(1, max(ao, ((ao * a + b) * ao + k) * ao), 0.9);
    c += diffuse * around.light * open;
    // Leaves pass on what falls on their back.
    if (leaf) c += diffuse * float3(1.2, 1.3, 0.5) * 0.9 * around.light * open;
    float2 e = env_brdf(s.rough, nv) * (s.model == 8 ? float2(1, 0.4) : 1);
    float3 back = reflect(-v, s.normal);
    float dim = saturate(pow(nv + ao, exp2(-16 * s.rough - 1)) - 1 + ao);
    // Multiple scattering: what one bounce loses returns coloured by f0 (Fdez-Aguera).
    float3 once = f0 * e.x + e.y;
    // The sky on hair has its colour too, or dark hair goes grey from above.
    if (s.model == 8) once *= lerp(1, min(s.base / max(luma(s.base), 0.01), 2.0), 0.7) * lerp(0.45, 1, saturate(luma(s.base) * 4));
    float all = e.x + e.y;
    float3 spec = once * (1 + f0 * (1 / all - 1));
    float under = 1;
    if (s.coat > 0) {
        // Two panes throw back twice as much as one; by day that is an even grey over every dark room, so the inner one is left out, and of
        // the outer one a third: what the rays bring back is cruder than the goods behind the glass, and must not lie over them.
        float low = s.model == 2 ? 0.05 : 0.055, coat = (low + (1 - low) * pow(1 - nv, 5)) * s.coat * (s.model == 2 ? 0.67 : 1);
        under = 1 - coat;
        c = c * under + (around.mirror.r >= 0 ? around.mirror * saturate(0.3 + ao * 1.2) : sky_mirror(back, 0.02) * saturate(ao * 1.5)) * coat;
    }
    // A rough surface mirrors about what lights it.
    float3 seen = around.gloss;
    // The river lies open: where no ray came back it shows the sky.
    if (s.model == 5 && s.rough < 0.36 && around.mirror.r < 0 && s.normal.y > 0.7) { seen = sky_mirror(float3(back.x, abs(back.y), back.z), s.rough); dim = 1; }
    // Flakes under lacquer throw back a blurred picture of the street.
    if (s.coat > 0.4 && s.metal > 0.1 && around.mirror.r >= 0) seen = lerp(seen, around.mirror, 0.45);
    // Dry stone mirrors little that does not light it too: what is far brighter came through a wall the rays do not know.
    // Brushed brass in the shade does not shine like a lamp because one ray in ten met a sunlit wall.
    if (around.mirror.r >= 0 && s.coat < 0.4 && (s.rough > 0.4 || s.metal > 0.5 && s.rough > 0.12)) around.mirror *= min(1, lerp(3.5, 2, smoothstep(0.12, 0.4, s.rough)) * luma(around.gloss) / max(luma(around.mirror), 1e-6));
    if (around.mirror.r >= 0 && s.coat < 0.4) { float k = mirror_share(s.rough, nv); seen = lerp(seen, around.mirror, k); dim = lerp(dim, 1, k); }
    c += seen * spec * dim * under * (leaf ? 0.35 : 1);
    c += s.base * s.emission;
    r.colour = c;
    return r;
}

static const float FOG_FAR = 180;
static const uint3 FOG_SIZE = uint3(160, 90, 48);
// Slices grow with the distance: slice coordinate 0 to 1 from metres and back.
float fog_slice(float m) { return log2(1 + saturate(m / FOG_FAR) * 31) / 5; }
float fog_metres(float w) { return (exp2(w * 5) - 1) / 31 * FOG_FAR; }

float3 through_air(FrameData* f, float3 c, float2 uv, float far_m) {
    // Froxels as far as they reach, with shafts and lamps; the table of the air behind them.
    if (far_m > FOG_FAR) {
        float4 a = tex3d[IMG_AERIAL].SampleLevel(samplers[CLAMP], float3(uv, sqrt(saturate(far_m / 8000)) - 0.5 / 32), 0);
        float4 b = tex3d[IMG_AERIAL].SampleLevel(samplers[CLAMP], float3(uv, sqrt(FOG_FAR / 8000) - 0.5 / 32), 0);
        float left = 1 / max(b.a, 1e-3);
        c = c * min(a.a * left, 1) + max(a.rgb - b.rgb, 0) * left;
    }
    float4 near = tex3d[FX_FOG_SUM].SampleLevel(samplers[CLAMP], float3(uv, fog_slice(far_m)), 0);
    return c * near.a + near.rgb;
}
// Rain and mist carry the light of the lamps over the roofs too: sky and hills lie behind them.
float3 through_mist(FrameData* f, float3 c, float2 uv) { return lerp(c, through_air(f, c, uv, FOG_FAR), saturate(2 * max(fx_of(f).rain, fx_of(f).fog))); }
