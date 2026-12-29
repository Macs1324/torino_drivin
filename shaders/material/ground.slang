// The ground laid stone by stone, and the paint and iron on it. Classes as `paving` in render/geom/geo.blood gives them.
// Joints and rims are drawn from their geometry, each as soft as a pixel is wide; only the grain of the stone is a picture.
#pragma once
#include "common.slang"

static const uint ON_MARK = 12, ON_RAIL = 13, ON_MANHOLE = 14, ON_DRAIN = 15;
static const uint ASPHALT = 16, SLAB = 17, SETT = 18, PAVE = 19, PAVE_ASPHALT = 20, MARBLE = 21, TRACKBED = 22, COURT = 23;

float unit(uint h) { return (h & 0xffff) / 65535.0; }
uint cell_of(int a, int b, uint salt) { return hash(uint(a) * 7919u ^ hash(uint(b) + salt * 193u)); }

// Distance to the middle of the nearest lane in metres, 4 when far, and which way its street runs.
float lane_at(FrameData* f, float2 at, float texel) { return tex2d[NonUniformResourceIndex(fx_of(f).street)].SampleLevel(samplers[CLAMP], (at - float2(-1728, -1152)) / 3840.0, clamp(log2(texel / 0.7), 0, 6)).r * 4; }
float2 street_at(FrameData* f, float2 at) {
    float k = round(tex2d[NonUniformResourceIndex(fx_of(f).street)].SampleLevel(samplers[POINT_CLAMP], (at - float2(-1728, -1152)) / 3840.0, 0).g * 31.875);
    float a = radians(27.3 + 5.625 * k);
    return float2(cos(a), sin(a));
}

// One stone: where the place lies in it, half its size, its number. `lean` turns a step over the ground into one in the stone's own
// axes: how much longer the ring of an arc is than its chord, and how far the row climbs a metre.
struct Stone { float2 q, half; uint id; float2 lean; };
// How stones of a class are laid: size along x and y, joint, rounding of the corners, depth of the joints, width of the worn rim; metres.
struct Laying { float2 size; float joint, corner, deep, rim; bool arcs; };
Laying laying_of(uint kind) {
    Laying l = { float2(0.82, 0.43), 0.011, 0.012, 0.012, 0.012, false };
    if (kind == SETT) { l.size = 0.0903; l.joint = 0.005; l.corner = 0.013; l.deep = 0.008; l.rim = 0.024; l.arcs = true; }
    if (kind == PAVE) { l.size = float2(1.12, 0.70); l.joint = 0.007; l.corner = 0.008; l.deep = 0.007; l.rim = 0.008; }
    if (kind == MARBLE) { l.size = float2(0.95, 0.64); l.joint = 0.004; l.corner = 0.004; l.deep = 0.003; l.rim = 0.005; }
    if (kind == TRACKBED) { l.size = float2(0.92, 0.46); l.joint = 0.013; l.corner = 0.014; l.deep = 0.013; }
    return l;
}
static const float ARC_WIDE = 1.30, ARC_R = 0.9192;   // 1.3 / (2 sin 45)

// `p` in metres, y along the street. Courses lie across it, each stone with its own length.
Stone stone_at(Laying l, float2 p) {
    Stone s;
    s.lean = float2(1, 0);
    if (l.arcs) {
        float col = floor(p.x / ARC_WIDE + 0.5), x = p.x - col * ARC_WIDE, rise = sqrt(ARC_R * ARC_R - x * x);
        // Every strip of arcs was begun by another man, at another place.
        float a = asin(clamp(x / ARC_R, -1, 1)) / (PI / 2) * 16 + 8 + col * 16, y = (p.y - rise) / l.size.y + 7 * unit(cell_of(int(col), 5, 17));
        s.lean = float2(ARC_R / rise, x / rise);
        float row = floor(y);
        a += 0.5 * (int(row) & 1);
        float k = floor(a);
        s.q = float2(a - k - 0.5, y - row - 0.5) * l.size;
        s.id = cell_of(int(k), int(row), 3);
        // Split by hand, no two are alike.
        s.half = l.size * (0.5 - float2(0.05, 0.05) * float2(unit(s.id), unit(s.id >> 12)));
        return s;
    }
    float row = floor(p.y / l.size.y);
    float low = (row + 0.16 * (unit(cell_of(int(row), 0, 11)) - 0.5)) * l.size.y;
    if (p.y < low) row -= 1;
    else if (p.y >= (row + 1 + 0.16 * (unit(cell_of(int(row) + 1, 0, 11)) - 0.5)) * l.size.y) row += 1;
    low = (row + 0.16 * (unit(cell_of(int(row), 0, 11)) - 0.5)) * l.size.y;
    float high = (row + 1 + 0.16 * (unit(cell_of(int(row) + 1, 0, 11)) - 0.5)) * l.size.y;
    float x = p.x / l.size.x + 0.5 * (int(row) & 1) + 0.3 * (unit(cell_of(int(row), 1, 12)) - 0.5), k = floor(x);
    if (x < k + 0.44 * (unit(cell_of(int(k), int(row), 13)) - 0.5)) k -= 1;
    else if (x >= k + 1 + 0.44 * (unit(cell_of(int(k) + 1, int(row), 13)) - 0.5)) k += 1;
    float left = k + 0.44 * (unit(cell_of(int(k), int(row), 13)) - 0.5), right = k + 1 + 0.44 * (unit(cell_of(int(k) + 1, int(row), 13)) - 0.5);
    s.q = float2(x - (left + right) / 2, 0) * l.size.x;
    s.q.y = p.y - (low + high) / 2;
    s.half = float2((right - left) * l.size.x, high - low) / 2;
    s.id = cell_of(int(k), int(row), 5);
    return s;
}
// Metres from the rim of a stone inwards, negative in the joint.
float rim_at(Laying l, Stone s) {
    float2 d = abs(s.q) - (s.half - l.joint / 2 - l.corner);
    return l.corner - length(max(d, 0)) - min(max(d.x, d.y), 0);
}
// Height over the bottom of the joints, 0 to 1.
float height_at(Laying l, float2 p) {
    Stone s = stone_at(l, p);
    float d = rim_at(l, s), up = saturate(d / l.rim);
    float top = up * (2 - up);
    if (l.arcs) { float2 k = s.q / s.half; top *= 1 - 0.22 * dot(k, k); }
    return top * (1 - 0.16 * unit(s.id >> 7));
}
// Follows the eye's ray down into the joints: at most ten steps of the layout. Returns the shift in metres.
float2 sink(Laying l, float2 p, float3 v, float jitter, float share) {
    float2 way = -v.xy / max(v.z, 0.14) * l.deep * share;
    const uint steps = l.arcs ? 6 : 10;
    float was = 1, h0 = 1;
    for (uint i = 1; i <= steps; i++) {
        float t = (i - jitter * 0.9) / steps, ray = 1 - t, h = height_at(l, p + way * t);
        if (h >= ray) {
            float a = h - ray, b = was - h0;
            return way * (t - (a + b > 1e-5 ? a / (a + b) : 0) / steps);
        }
        was = ray; h0 = h;
    }
    return way;
}

// Leaves blown together, each a small blade. Returns colour and cover.
float4 litter(FrameData* f, float2 p, float much, float texel) {
    if (much <= 0.02 || texel > 0.02) return 0;
    float4 r = 0;
    for (uint layer = 0; layer < 2; layer++) {
        float2 g = p / 0.15 + layer * float2(0.43, 0.61), c = floor(g);
        uint h = cell_of(int(c.x), int(c.y), 71 + layer);
        if (unit(h) > much) continue;
        h = hash(h);
        float a = unit(h) * 2 * PI, len = 0.030 + 0.030 * unit(h >> 8);
        float2 q = (g - c - 0.5 - (float2(unit(h >> 3), unit(h >> 13)) - 0.5) * 0.45) * 0.15;
        q = float2(q.x * cos(a) + q.y * sin(a), q.y * cos(a) - q.x * sin(a));
        float along = saturate(q.x / (2 * len) + 0.5), wide = len * 0.62 * sqrt(along * (1 - along)) * 2 * (0.72 + 0.28 * cos(along * 38));
        float cover = saturate((wide - abs(q.y)) / max(texel, 1e-4) + 0.5) * step(abs(q.x), len);
        float3 dry = lerp(float3(0.20, 0.105, 0.035), float3(0.42, 0.25, 0.05), unit(h >> 11)) * (0.75 + 0.5 * smoothstep(0, 0.004, abs(q.y)));
        r = lerp(r, float4(dry, 1), cover * saturate(2 - texel / 0.01));
    }
    return r;
}

// Fills `r` for ground of class `kind`. `at` is the place in the world, `v` the way to the eye, `dx` and `dy` metres a pixel.
// `down` comes back as millimetres under the tops of the stones, for water.
void ground(FrameData* f, GpuMaterial m, uint kind, inout Surface r, float3 at, float3 v, float3 n, float2 dx, float2 dy, uint2 pixel) {
    float2 along = street_at(f, at.xz), across = float2(-along.y, along.x);
    float2 p = float2(dot(at.xz, across), dot(at.xz, along));
    float2 sx = float2(dot(dx, across), dot(dx, along)), sy = float2(dot(dy, across), dot(dy, along));
    float2 wide = max(sqrt(sx * sx + sy * sy), 1e-4);
    float texel = min(length(dx), length(dy)), far = length(at - f.eye);
    bool stones = kind == SLAB || kind == SETT || kind == PAVE || kind == MARBLE || kind == TRACKBED;
    bool road = kind == ASPHALT || kind == SLAB || kind == SETT || kind == TRACKBED;
    float lane = road ? lane_at(f, at.xz, max(wide.x, wide.y)) : 4;
    // Tyres polish two tracks beside the middle of each lane; oil drips between them.
    float wander = blobs(at.xz * 0.11) * 0.3 - 0.15;
    float track = road ? exp(-pow((lane + wander - 0.78) / 0.30, 2)) : 0, oil = road ? exp(-pow((lane + wander) / 0.26, 2)) : 0;
    float used = road ? saturate(1.5 - lane * 0.5) : 0;
    bool open = far > 60 || open_sky(f, at + float3(0, 0.1, 0)) > 0.5;
    float4 cloud = wear(f, p / 9.1, sx / 9.1, sy / 9.1), wide_cloud = wear(f, p / 53.0 + 0.3, sx / 53, sy / 53);
    float dirty = cloud.a * 0.55 + wide_cloud.a * 0.45;
    float tint = 1;
    float3 up_n = float3(0, 0, 1);
    if (stones) {
        Laying l = laying_of(kind);
        float near = saturate(2 - far / (kind == SETT ? 5.5 : 9)) * (kind == MARBLE ? 0 : 1);
        float3 e = float3(dot(v.xz, across), dot(v.xz, along), v.y);
        float2 q = p;
        float lid = 0, seam = 0, relaid = 0;
        if (kind == SETT) {
            // Laid by eye along a string: the arcs swim, over a stone and over a whole square.
            q += (float2(blobs(p * 0.9), blobs(p * 0.9 + 31)) - 0.5) * 0.09 + (float2(blobs(p * 5), blobs(p * 5 + 17)) - 0.5) * 0.018;
            q += (float2(blobs(p * 0.17 + 9), blobs(p * 0.15 + 53)) - 0.5) * 0.9;
            // Where a pipe was mended the stones went back in straight rows, in fresh sand.
            float2 g = p / float2(8.7, 13.1), c = floor(g);
            uint h = cell_of(int(c.x), int(c.y), 37);
            if (unit(h) < 0.38) {
                h = hash(h);
                bool lies = (h >> 27 & 1) != 0;
                float2 half_ = float2(lerp(0.45, 1.1, unit(h)), lerp(1.2, 4.6, unit(h >> 9)));
                if (lies) half_ = float2(min(half_.y, 3.6), half_.x);
                float2 d2 = abs((g - c - 0.5) * float2(8.7, 13.1) + (float2(unit(h >> 4), unit(h >> 13)) - 0.5) * 1.2) - half_ - (blobs(p * 2.3) - 0.5) * 0.10;
                float d = max(d2.x, d2.y);
                lid = saturate(-d / max(texel, 1e-4) + 0.5);
                seam = saturate((0.03 - abs(d)) / max(texel, 0.012) + 0.5) * saturate(0.06 / max(texel, 1e-4));
                relaid = lid * lerp(0.4, 1, unit(h >> 6));
                if (lid > 0.5) {
                    l.arcs = false;
                    l.size = float2(0.098, 0.0903);
                    if (lies) { q = float2(q.y, -q.x); e.xy = float2(e.y, -e.x); up_n.z = -1; sx = float2(sx.y, -sx.x); sy = float2(sy.y, -sy.x); wide = wide.yx; }
                }
            }
        }
        if (near > 0 && e.z > 0.05) q += sink(l, q, e, ign(float2(pixel), f.frame), near);
        Stone s = stone_at(l, q);
        // The pixel in the axes of this stone. Along the flanks of an arc the rows run at a slant, and what is narrow across the street is wide there.
        float2 px = float2(sx.x * s.lean.x, sx.y + sx.x * s.lean.y), py = float2(sy.x * s.lean.x, sy.y + sy.x * s.lean.y), size = s.half * 2;
        float2 own = max(sqrt(px * px + py * py), 1e-4), over = own / size;
        // What the pixel still tells of single stones: all of it up to a seventh of one, nothing from two fifths of one on, where only waves of the pattern would be left.
        float2 clear = 1 - smoothstep(0.14, 0.38, over);
        float most = max(own.x, own.y);
        // The wear of rims: chips where the clouds of a fine mask eat in.
        float4 fine = wear(f, q / 1.37, sx / 1.37, sy / 1.37);
        float rim = rim_at(l, s) - (kind == MARBLE ? 0.001 : 0.007) * smoothstep(0.45, 0.95, fine.a) * smoothstep(0.03, 0, rim_at(l, s));
        // Share of the pixel that is stone: exact near by, the mean of the pattern where a pixel holds whole stones.
        float2 inside = s.half - l.joint / 2 - abs(s.q);
        float2 box = lerp(1 - l.joint / size, saturate(inside / own + 0.5), clear);
        float stone = lerp(box.x * box.y, saturate(rim / max(texel, 1e-4) + 0.5), saturate(2 - most / l.joint));
        // Rims and tilt.
        float step = clamp(texel * 0.7, 0.0008, 0.01), show = saturate(1.6 - most / l.rim) * min(clear.x, clear.y);
        float h = height_at(l, q);
        if (show > 0) {
            float2 slope = (float2(height_at(l, q + float2(step, 0)), height_at(l, q + float2(0, step))) - h) * l.deep / step;
            up_n.xy -= clamp(slope, -1.2, 1.2) * show * 0.8;
        }
        float solo = 1 - smoothstep(0.3, 1.1, max(over.x, over.y));
        up_n.xy += (float2(unit(s.id >> 3), unit(s.id >> 9)) - 0.5) * (kind == SETT ? 0.07 : kind == MARBLE ? 0.004 : 0.022) * solo;
        // The grain, cut from another place and turned for each stone.
        uint g = hash(s.id);
        float turn = kind == SETT ? unit(g) * 6.283 : (unit(g) - 0.5) * 0.10 + ((g >> 20 & 1) != 0 ? PI : 0);
        float2 c = float2(cos(turn), sin(turn));
        float scale = kind == SETT ? 2.6 : kind == MARBLE ? 1.0 : 0.8;
        #define TURN(a) float2((a).x * c.x + (a).y * c.y, (a).y * c.x - (a).x * c.y)
        Tap k = { TURN(s.q) * scale + float2(unit(g >> 4), unit(g >> 14)), TURN(sx) * scale, TURN(sy) * scale };
        r.base *= tap(m.albedo, k).rgb;
        float3 arm = tap(m.arm, k).rgb;
        float2 xy = (tap(m.normal, k).rg * 2 - 1) * float2(1, -1) * (kind == MARBLE ? 0.35 : 0.9);
        up_n.xy += float2(xy.x * c.x - xy.y * c.y, xy.y * c.x + xy.x * c.y) * stone * (1 - 0.4 * track);
        #undef TURN
        r.rough = arm.g * (kind == MARBLE ? 0.62 : kind == PAVE ? 1.08 : 1.0);
        r.metal = 0;
        // Relief too fine for the pixel still scatters: what the normal loses the roughness gets.
        r.rough = lerp(sqrt(saturate(r.rough * r.rough + (kind == SETT ? 0.16 : kind == MARBLE ? 0 : 0.03))), r.rough, show);
        // Tones: most stones agree, some are warm, some dark, a few new.
        float a = unit(s.id >> 2), w = unit(s.id >> 15);
        float3 tone = lerp(0.80, 1.16, a) * lerp(float3(0.975, 0.995, 1.02), float3(1.045, 1.0, 0.94), w);
        if (kind == SETT) {
            tone = a < 0.45 ? float3(1.10, 0.95, 0.87) : a < 0.72 ? float3(0.83, 0.80, 0.79) : a < 0.93 ? float3(1.24, 1.13, 1.00) : float3(0.67, 0.62, 0.60);
            tone *= 0.82 + 0.36 * w;
        } else if (kind == MARBLE) tone = lerp(0.90, 1.08, a) * lerp(float3(0.98, 1.0, 1.02), float3(1.05, 1.0, 0.93), w);
        else if ((s.id >> 11 & 31) == 0) tone *= 0.68;
        r.base *= lerp(kind == SETT ? float3(1.03, 0.93, 0.87) : 1, tone, solo);
        if (kind == SETT) {
            r.base *= lerp(1, (frac(relaid * 7.3) < 0.5 ? float3(0.72, 0.76, 0.82) : float3(1.30, 1.24, 1.14)), relaid);
            // Feet keep some ways pale; what nobody treads goes dark.
            r.base *= lerp(0.72, 1.20, smoothstep(0.30, 0.70, blobs(p * 0.11 + 23) * 0.6 + wide_cloud.a * 0.4));
        }
        // Tyres and shoes polish the tops; dirt stays where nobody treads.
        r.rough = lerp(r.rough, r.rough * 0.60, track * 0.85 * h);
        r.base *= lerp(1, 0.86, track * 0.7);
        float dust = smoothstep(0.35, 0.9, dirty) * (1 - used * 0.7);
        r.base = lerp(r.base, r.base * float3(0.72, 0.68, 0.62), dust * 0.6);
        // Water leaves its salts and the street its soot, in clouds that care little for the joints.
        float soot = smoothstep(0.62, 0.15, cloud.a * 0.5 + fine.a * 0.25 + wide_cloud.a * 0.25);
        r.base *= lerp(1, kind == MARBLE ? 0.80 : 0.64, soot);
        r.base *= lerp(0.90, 1.08, fine.a);
        // Joints: packed sand, black grease where cars run, moss and grass where they do not.
        float3 fill = lerp(float3(0.060, 0.052, 0.043), float3(0.115, 0.098, 0.076), fine.a) * lerp(1, 0.55, used);
        float moss = open && kind != MARBLE ? smoothstep(0.50, 0.78, cloud.a * 0.6 + fine.a * 0.4) * saturate(1 - used * 1.3) * smoothstep(0.35, 0.7, wide_cloud.a) : 0;
        fill = lerp(fill, float3(0.040, 0.058, 0.016) * (0.6 + 0.9 * fine.g + 0.5 * fine.a), moss * (kind == SETT ? 0.5 : 0.85));
        if (kind == SETT) fill *= lerp(1.05, 2.0, relaid * 0.7);
        if (kind == MARBLE) fill = float3(0.10, 0.095, 0.088) * (0.6 + 0.6 * fine.a);
        // Grime clings to the rim.
        r.base *= 1 - (kind == MARBLE ? 0.18 : 0.38) * (1 - saturate(rim / 0.028)) * show * stone;
        r.base = lerp(fill, r.base, stone);
        r.rough = lerp(0.95, r.rough, stone);
        r.occlusion = lerp(lerp(0.45, 1, stone), 1, 0.3 * (1 - show));
        r.base *= 1 - 0.42 * seam;
        up_n.xy *= lerp(0.5, 1, stone);
        // Turned back from the axes of the straight rows.
        if (up_n.z < 0) { up_n = float3(-up_n.y, up_n.x, 1); sx = float2(-sx.y, sx.x); sy = float2(-sy.y, sy.x); }
        r.low = (1 - h) * l.deep * 1000 * stone + (1 - stone) * l.deep * 1000;
    } else {
        // Asphalt and river cobbles: two cuts of the scan, turned against each other, in patches.
        float s0 = m.uv_scale;
        float2x2 turn = { 0.788, 0.616, -0.616, 0.788 };
        Tap a = { p * s0, sx * s0, sy * s0 }, b2 = { mul(turn, p) * s0 * 0.83 + 0.37, mul(turn, sx) * s0 * 0.83, mul(turn, sy) * s0 * 0.83 };
        float mix_ = smoothstep(0.44, 0.56, blobs(p * 0.37) * 0.7 + cloud.a * 0.3);
        float3 ca = tap(m.albedo, a).rgb, cb = tap(m.albedo, b2).rgb;
        r.base *= lerp(ca, cb, mix_);
        float3 arm = lerp(tap(m.arm, a).rgb, tap(m.arm, b2).rgb, mix_);
        float2 na = tap(m.normal, a).rg * 2 - 1, nb = tap(m.normal, b2).rg * 2 - 1;
        nb = float2(0.788 * nb.x + 0.616 * nb.y, 0.788 * nb.y - 0.616 * nb.x);
        up_n.xy += lerp(na, nb, mix_) * float2(1, -1) * (1 - 0.35 * track);
        r.occlusion = arm.r;
        r.rough *= arm.g;
        r.metal = 0;
        r.low = 2 * (1 - arm.r);
        if (kind != COURT) {
            r.base *= lerp(0.74, 1.24, dirty);
            // Where the road was opened and closed again: a darker lid with a seam of tar.
            float2 g = p / float2(6.3, 11.7), c = floor(g);
            uint h = cell_of(int(c.x), int(c.y), 29);
            if (unit(h) < (kind == ASPHALT ? 0.24 : 0.16)) {
                h = hash(h);
                float2 half_ = float2(lerp(0.35, 1.5, unit(h)), lerp(0.6, 3.4, unit(h >> 9))), d2 = abs((g - c - 0.5) * float2(6.3, 11.7)) - half_ - (blobs(p * 3.1) - 0.5) * 0.07;
                float d = max(d2.x, d2.y), lid = saturate(-d / max(texel, 1e-4) + 0.5), seam = saturate((0.028 - abs(d)) / max(texel, 1e-4) + 0.5);
                r.base = lerp(r.base, r.base * lerp(0.58, 0.86, unit(h >> 5)), lid);
                r.base = lerp(r.base, 0.018, seam * 0.85);
                r.rough = lerp(lerp(r.rough, r.rough * 1.04, lid), 0.62, seam * 0.8);
            }
            // Cracks, some of them filled with tar.
            float4 net = wear(f, p / 6.7 + 0.21, sx / 6.7, sy / 6.7);
            float crack = smoothstep(0.25, 0.9, net.r) * smoothstep(0.55, 0.70, wide_cloud.a);
            r.base *= 1 - 0.72 * crack;
            r.occlusion *= 1 - 0.5 * crack;
            r.low += 5 * crack;
            r.base *= lerp(1, 0.86, track * 0.8);
            r.rough = lerp(r.rough, r.rough * 0.8, track * 0.8);
        }
    }
    // Drips and stains.
    float4 spots = wear(f, p / 3.3 + 0.11, sx / 3.3, sy / 3.3);
    if (road) {
        float drip = saturate(oil * (0.30 * cloud.a + 0.9 * spots.g) + 0.25 * oil * blobs(p * float2(1.3, 0.21)));
        r.base *= 1 - 0.55 * drip;
        r.rough = lerp(r.rough, 0.42, 0.45 * drip * spots.g);
    } else if (kind != COURT) {
        // Chewing gum trodden flat, drinks spilt; under arcades no rain ever washes them off.
        float gum = smoothstep(0.35, 0.7, spots.g) * (open ? 0.45 : 0.8);
        r.base = lerp(r.base, lerp(0.035, 0.24, step(0.72, blobs(floor(p * 9) + 0.5))), gum * 0.55);
        float spill = smoothstep(0.55, 0.9, wear(f, p / 14.0 + 0.6, sx / 14, sy / 14).g) * (open ? 0.12 : 0.30);
        r.base *= 1 - spill;
        r.rough = lerp(r.rough, 0.35, spill * 0.4);
        if (!open) r.base *= lerp(0.80, 1.0, dirty);
    }
    // Dust and leaves gather under the kerb and along walls.
    if (far < 45 && open) {
        float edge = gutter(f, at) * (road ? 1 : 0.6);
        float silt = saturate(edge * (0.5 + 0.9 * cloud.a) - 0.15) * saturate(2 - far / 22);
        r.base = lerp(r.base, float3(0.105, 0.088, 0.066) * (0.7 + 0.6 * spots.a), silt * 0.55);
        r.rough = lerp(r.rough, 0.95, silt * 0.7);
        float season = fx_of(f).season;
        float4 leaf = litter(f, p, saturate((0.035 + edge * 0.55) * season * smoothstep(0.35, 0.75, wide_cloud.a + edge * 0.3)) * (1 - used * 0.8), texel);
        r.base = lerp(r.base, leaf.rgb, leaf.a);
        r.rough = lerp(r.rough, 0.65, leaf.a);
    }
    float3 q3 = float3(up_n.x * across + up_n.y * along, 0).xzy;
    r.normal = normalize(n * up_n.z + q3 - n * dot(n, q3));
}

// Lays paint or iron over the ground in `r`. `s` counts across and along the piece as its picture does.
// `t` and `b` are the piece's own axes.
void lay_on(FrameData* f, GpuMaterial m, uint kind, inout Surface r, Tap s, float3 at, float3 n, float3 t, float3 b, float2 dx, float2 dy) {
    float texel = min(length(dx), length(dy));
    if (kind == ON_RAIL) {
        // Across in metres from the outer edge: seam, head, groove, lip, seam.
        float x = s.uv.x * 0.24, w = max(max(abs(s.dx.x), abs(s.dy.x)) * 0.24, 2e-4), y = s.uv.y * 1.92;
        #define BAND(lo, hi) (saturate((x - (lo)) / w + 0.5) * saturate(((hi) - x) / w + 0.5))
        float rough_ = (blobs(float2(x * 40, y * 1.7)) - 0.5) * 0.012;
        float seam = BAND(0.030 + rough_, 0.186 + rough_ * 1.5), head = BAND(0.050, 0.106), groove = BAND(0.106, 0.143), lip = BAND(0.143, 0.164), shine = BAND(0.059, 0.099);
        float4 q = wear(f, float2(x, y) / 1.1, float2(s.dx.x * 0.24, s.dx.y * 1.92) / 1.1, float2(s.dy.x * 0.24, s.dy.y * 1.92) / 1.1);
        #undef BAND
        r.base = lerp(r.base, float3(0.034, 0.032, 0.030) * (0.7 + 0.9 * q.a), seam * 0.8);
        r.rough = lerp(r.rough, 0.75, seam * 0.8);
        r.normal = normalize(lerp(r.normal, n, 0.8 * seam));
        float3 rust = float3(0.105, 0.058, 0.034) * (0.6 + 0.8 * q.a);
        float iron = max(head, lip);
        float3 steel = lerp(rust, float3(0.56, 0.55, 0.53), shine * 0.92);
        r.base = lerp(r.base, steel, iron);
        r.metal = lerp(0, lerp(0.35, 1, shine), iron);
        r.rough = lerp(r.rough, lerp(0.62, 0.20 + 0.10 * q.b, shine), iron);
        r.normal = normalize(r.normal + t * ((x - 0.079) * 9 * head));
        r.base = lerp(r.base, float3(0.012, 0.011, 0.010), groove);
        r.rough = lerp(r.rough, 0.9, groove);
        r.metal *= 1 - groove;
        r.occlusion = lerp(lerp(r.occlusion, 1, iron), 0.35, groove);
        r.low = lerp(lerp(r.low, 0, iron), 30, groove);
        return;
    }
    float4 c = m.albedo != 0 ? tap(m.albedo, s) : 1;
    if (kind == ON_MARK) {
        // Paint goes from the tops first, never reached the joints, and thins where tyres run.
        float lane = lane_at(f, at.xz, 1), track = exp(-pow((lane - 0.78) / 0.34, 2));
        float4 q = wear(f, at.xz / 1.9, dx / 1.9, dy / 1.9), big = wear(f, at.xz / 17.0 + 0.4, dx / 17, dy / 17);
        float thin = q.a * 0.62 + big.a * 0.38, need = 0.20 + 0.16 * track + 0.10 * saturate(r.low / 6);
        float soft = 0.05 + 0.4 * saturate(texel / 0.05);
        float keep = smoothstep(need - soft, need + soft, thin) * (1 - 0.8 * q.r) * (1 - 0.7 * smoothstep(0.5, 0.9, q.g)) * lerp(1, 0.12, smoothstep(2.5, 8, r.low));
        float a = c.a * keep * 0.94;
        float3 paint = c.rgb * float3(m.tint[0], m.tint[1], m.tint[2]) * lerp(0.62, 0.95, big.a) * lerp(1, 0.86, track);
        r.base = lerp(r.base, paint, a);
        r.rough = lerp(r.rough, 0.62, a);
        // A film of plastic fills the grain.
        r.normal = normalize(lerp(r.normal, n, a * 0.55));
        r.occlusion = lerp(r.occlusion, 1, a * 0.7);
        return;
    }
    // Iron covers and gratings lie in a bed of mortar.
    float3 arm = m.arm != 0 ? tap(m.arm, s).rgb : float3(1, 1, 0);
    float a = kind == ON_DRAIN ? 1 : saturate((c.a - 0.5) * 3 + 0.5);
    float4 q = wear(f, at.xz / 1.9, dx / 1.9, dy / 1.9);
    r.base = lerp(r.base, r.base * 0.35, saturate(c.a * 4) * (1 - a));
    r.base = lerp(r.base, c.rgb * float3(m.tint[0], m.tint[1], m.tint[2]) * lerp(float3(0.8, 0.66, 0.55), 1, q.a), a);
    r.rough = lerp(r.rough, m.tint[3] * arm.g, a);
    r.metal = lerp(r.metal, m.params[0] != 0 ? m.params[0] * arm.b : arm.b, a);
    r.occlusion = lerp(r.occlusion, arm.r, a);
    r.low = lerp(r.low, 4 * (1 - arm.r), a);
    if (m.normal != 0) {
        float2 xy = tap(m.normal, s).rg * 2 - 1;
        r.normal = normalize(lerp(r.normal, normalize(t * xy.x + b * xy.y + n * sqrt(saturate(1 - dot(xy, xy)))), a));
    }
}
