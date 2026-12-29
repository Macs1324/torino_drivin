// What years of weather do to walls, stone, bronze and paint. Classes as `paving` in render/geom/geo.blood gives them.
#pragma once
#include "common.slang"

static const uint PLASTER = 24, TRIM = 25, STONE = 26, POLISHED = 27, BRONZE = 28, BRICK = 29, PAINTED = 30, STAINED = 31, TILES = 32;

// Where a place on a wall stands: metres above the ground, how much a ledge close above hides it, and if a roof does.
struct Stand { float foot, ledge, roof; };
Stand stand_at(FrameData* f, float3 at, float3 n, float y) {
    Stand s = { y, 0, 0 };
    float far = max(abs(at.x - f.eye.x), abs(at.z - f.eye.z));
    if (far > 1000) return s;
    float2 out_ = normalize(n.xz + 1e-5);
    uint level = far < 60 ? 0 : 1;
    float step = level == 0 ? 0.25 : 2.0, low = 1e6;
    float* map = f.light.cover + level * COVER_SIDE * COVER_SIDE;
    // A ceiling is under a roof wherever it hangs. Elsewhere the squares of the map are blended, or their stairs show as an edge.
    float roof = 1;
    bool below = n.y < -0.6;
    for (uint i = 0; i < 3; i++) {
        float2 q = (at.xz + out_ * (level == 0 ? (i == 0 ? 0.30 : i == 1 ? 0.8 : 2.2) : 2.2 + 1.5 * i)) / step - 0.5, t = frac(q);
        float hid = 0, ledge = 0;
        for (uint c = 0; c < 4; c++) {
            uint2 k = uint2(int2(floor(q)) + int2(c & 1, c >> 1)) & (COVER_SIDE - 1);
            float top = map[k.y * COVER_SIDE + k.x], share = ((c & 1) != 0 ? t.x : 1 - t.x) * ((c >> 1) != 0 ? t.y : 1 - t.y);
            if (top > at.y) ledge += share * saturate(1 - (top - at.y) / 1.6);
            if (top >= at.y + 0.05) hid += share;
            if (share > 0.2) low = min(low, top);
        }
        if (i == 0 && level == 0 && !below) s.ledge = ledge;
        roof *= hid;
    }
    s.roof = below ? 1 : roof;
    if (!below && low < at.y + 0.05) s.foot = max(at.y - low, 0);
    return s;
}

// `w` and its derivatives: metres along the wall and up. On a wall that is round (`turn` from 0 to 1, by chance) they are measured along the nearest of
// sixteen fixed directions: along its own, the marks would race past, since the world's origin is hundreds of metres away. `y` is the height in the model, for where no ground shows.
void weather(FrameData* f, uint kind, inout Surface r, float3 at, float3 n, float y, float2 sx, float2 sy, float bottom, float2 slab = 0, float turn = -1) {
    float2 out_ = normalize(n.xz + float2(1e-5, 0));
    if (turn >= 0) { float a = floor(atan2(out_.y, out_.x) * (8 / PI) + 0.5 + (turn - 0.5) * 0.45) * (PI / 8); out_ = float2(cos(a), sin(a)); }
    float2 w = float2(at.x * out_.y - at.z * out_.x, at.y);
    // Treads and tops look nowhere: there the map itself is the measure.
    if (n.y > 0.75) w = at.xz;
    float grey = luma(r.base), texel = max(length(sx), length(sy));
    #define WEAR(sizex, sizey, o) wear(f, w / float2(sizex, sizey) + o, sx / float2(sizex, sizey), sy / float2(sizex, sizey))
    float4 big = WEAR(23.0, 17.0, 0.13);
    if (kind == BRONZE) {
        // Rain keeps the green where it runs and lies; hands, wind and shelter keep the brown metal.
        float4 q = WEAR(2.3, 4.1, 0.2), fine = WEAR(0.7, 0.7, 0.6);
        float k = saturate(0.34 + 0.35 * n.y + 0.6 * (q.b - 0.4) + 0.7 * (fine.a - 0.5) + 0.9 * (1 - r.occlusion));
        k = smoothstep(0.25, 0.75, k);
        r.base = lerp(float3(0.22, 0.135, 0.075) * (0.7 + 0.6 * fine.a), float3(0.20, 0.33, 0.26) * (0.65 + 0.6 * q.a), k);
        r.metal = lerp(0.9, 0.05, k);
        r.rough = lerp(0.40 + 0.12 * fine.a, 0.82, k);
        return;
    }
    if (kind == TILES) {
        // Burnt clay: no two tiles of one colour, whole patches laid again later, soot and lichen where the wet stays.
        float2 p = at.xz + at.y * 0.7;
        #define ROOF(size, o) wear(f, p / size + o, float2(max(length(sx), length(sy)) / size, 0), float2(0, max(length(sx), length(sy)) / size))
        float4 wide = ROOF(27.0, 0.21), q = ROOF(4.3, 0.4), fine = ROOF(0.9, 0.7);
        #undef ROOF
        float2 cell = floor(p / float2(0.24, 0.40));
        float one = (hash(uint(int(cell.x)) * 7919 ^ hash(uint(int(cell.y)))) & 255) / 255.0;
        float seen = saturate(1.4 - texel / 0.12);
        r.base *= lerp(0.72, 1.16, wide.a * 0.5 + q.a * 0.5) * lerp(1, lerp(0.72, 1.28, one), seen);
        r.base = lerp(r.base, r.base * float3(1.28, 1.02, 0.80), smoothstep(0.62, 0.72, blobs(p * 0.17 + 23)) * 0.6);
        r.base = lerp(r.base, float3(0.115, 0.12, 0.085) * (0.7 + 0.6 * fine.a), smoothstep(0.42, 0.85, q.b * 0.6 + fine.a * 0.4) * lerp(0.25, 0.6, wide.a));
        return;
    }
    if (kind == PAINTED) {
        // Sun bleaches paint, hands and dust dull it.
        float4 q = WEAR(1.7, 2.9, 0.4);
        r.base *= lerp(0.82, 1.10, big.a * 0.4 + q.a * 0.6);
        r.base = lerp(r.base, float3(0.15, 0.135, 0.115), 0.22 * q.b * saturate(1.2 - abs(n.y)) + 0.35 * saturate(n.y) * q.a);
        r.rough = saturate(r.rough * lerp(0.85, 1.3, q.a));
        return;
    }
    if (n.y > 0.75) {
        // Tops of ledges: soot and lichen.
        float4 q = WEAR(1.9, 1.9, 0);
        r.base *= lerp(0.55, 0.95, q.a);
        return;
    }
    Stand s = stand_at(f, at + n * 0.05, n, y);
    if (slab.y > 0) {
        // Cut stone in courses: every slab from another part of the block, thin dark joints between them.
        float row = floor(y / slab.y), x = slab.x > 0 ? w.x / slab.x + 0.5 * (uint(int(row)) & 1) : 0;
        float pick = (hash(uint(int(floor(x))) * 7919 ^ hash(uint(int(row)))) & 255) / 255.0;
        r.base *= lerp(0.90, 1.07, pick) * lerp(float3(1.02, 1, 0.97), float3(0.98, 1, 1.02), frac(pick * 7));
        float d = min(frac(y / slab.y), 1 - frac(y / slab.y)) * slab.y;
        if (slab.x > 0) d = min(d, min(frac(x), 1 - frac(x)) * slab.x);
        float wide = max(0.003, texel * 0.7), joint = (1 - smoothstep(wide, wide * 2, d)) * min(1, 0.004 / wide);
        r.base *= 1 - 0.6 * joint;
        r.occlusion *= 1 - 0.4 * joint;
        r.rough = lerp(r.rough * lerp(0.85, 1.15, pick), 0.9, joint);
    }
    float4 mid = WEAR(5.3, 4.7, 0.31), runs = WEAR(3.7, 13.0, 0.57);
    float open = 1 - s.roof;
    if (kind == POLISHED) {
        // Polished slabs: a joint now and then is dull, feet are splashed.
        r.base *= lerp(0.90, 1.05, mid.a);
        r.rough = clamp(r.rough * lerp(0.75, 1.3, mid.a), 0.12, 0.7);
        float splash = saturate(1 - s.foot / 0.35) * (0.4 + 0.6 * mid.a);
        r.base = lerp(r.base, float3(0.10, 0.09, 0.075), splash * 0.45);
        r.rough = lerp(r.rough, 0.8, splash * 0.7);
        return;
    }
    bool soft = kind == PLASTER || kind == TRIM || kind == STAINED;
    // Sun and rain bleach some places, soot stays in others.
    float cloud = big.a * 0.6 + mid.a * 0.4;
    r.base *= lerp(float3(0.80, 0.79, 0.79), float3(1.09, 1.075, 1.05), cloud);
    if (soft) {
        // Mended and painted over in another mix.
        // The roller leaves straight edges a little off plumb, softened by later coats.
        float2 q = w + 0.10 * (float2(blobs(w * 2.1), blobs(w * 2.3 + 31)) - 0.5);
        float mend = smoothstep(0.66, 0.74, blobs(q * float2(0.31, 0.44) + 97));
        r.base *= lerp(float3(1, 1, 1), float3(1.06, 1.05, 1.04), mend);
        float mend2 = smoothstep(0.70, 0.78, blobs(q * float2(0.52, 0.37) + 11));
        r.base = lerp(r.base, luma(r.base) * float3(1.04, 0.99, 0.88), mend2 * 0.16);
    }
    // Dark runs where water leaves a ledge or a sill, pale ones where it washes the wall.
    float under = max(s.ledge * open, bottom);
    // Only here and there does it run down an open wall.
    float run = smoothstep(0.30, 0.90, runs.b) * (0.16 * smoothstep(0.45, 0.8, blobs(float2(w.x * 0.27, 9))) + 0.84 * saturate(under * 1.3) * lerp(0.35, 1, blobs(float2(w.x * 0.9, 3)))) * lerp(0.4, 1, big.a) * (0.25 + 0.75 * open);
    r.base *= lerp(1, soft ? float3(0.62, 0.60, 0.57) : float3(0.50, 0.49, 0.47), run * 0.75);
    r.base *= 1 - 0.20 * s.ledge * open;
    // Under a roof soot of many winters lies, thickest high up.
    r.base *= lerp(float3(1, 1, 1), float3(0.70, 0.68, 0.65), s.roof * (0.35 + 0.65 * saturate((y - 3) / 3)) * lerp(0.6, 1, mid.a));
    // The foot: damp climbs from the ground, leaves salt at its edge and lifts the plaster.
    float reach = 0.35 + 1.15 * mid.a + 0.4 * (blobs(float2(w.x * 1.3, 5)) - 0.5), damp = smoothstep(reach, reach * 0.35, s.foot);
    float2 grain = float2(0, 0);
    if (s.foot < 2.6 && soft) {
        float4 fine = WEAR(1.3, 1.3, 0.83);
        r.base *= lerp(1, float3(0.70, 0.69, 0.66), damp * 0.8);
        float salt = exp(-pow((s.foot - reach * 0.95) / 0.16, 2)) * smoothstep(0.35, 0.75, fine.a);
        r.base = lerp(r.base, float3(0.62, 0.60, 0.56), salt * 0.45);
        // Fallen plaster shows the rough coat under it, with a lit and a dark rim.
        float line_ = smoothstep(1.5, 0.25, s.foot) * smoothstep(0.0, 0.22, s.foot + 0.06) * 0.36 + mid.a * 0.30 + fine.a * 0.28, width = max(texel * 2.5, 0.012);
        float bare = smoothstep(0.66 - width, 0.66 + width, line_) * (kind == STAINED ? 0 : 1);
        r.base = lerp(r.base, lerp(float3(0.27, 0.225, 0.175), float3(0.30, 0.155, 0.10), smoothstep(0.76, 0.80, line_)) * (0.65 + 0.6 * fine.a), bare);
        r.occlusion *= 1 - 0.45 * bare * (1 - smoothstep(0.66, 0.70, line_));
        r.rough = lerp(r.rough, 0.95, bare);
    } else if (!soft) r.base *= lerp(1, float3(0.66, 0.65, 0.62), damp * 0.75);
    // Splashes of the street.
    float splash = smoothstep(0.55, 0.0, s.foot - 0.25 * mid.a) * (0.5 + 0.5 * runs.a);
    r.base = lerp(r.base, float3(0.105, 0.095, 0.08), splash * 0.5);
    if (soft) {
        float crack = smoothstep(0.3, 0.95, WEAR(5.3, 5.3, 0.45).r) * smoothstep(0.66, 0.86, big.a) * saturate(1.6 - texel / 0.012);
        r.base *= 1 - 0.38 * crack;
        r.occlusion *= 1 - 0.35 * crack;
    }
    #undef WEAR
}
