// From a triangle hit to surface values. Used by the resolve and by the glass pass.
#pragma once
#include "common.slang"
#include "ground.slang"
#include "wall.slang"
#include "car.slang"

#include "window.slang"
#include "kinds.slang"

// People: the picture's alpha says what is cloth or hair, and every person wears own colours. Models 8, 9 and 10 are bodies, heads and hair of avatars, 11 is a generated person in one piece.
static const float3 WORN[16] = {
    float3(0.012, 0.012, 0.014), float3(0.020, 0.026, 0.048), float3(0.055, 0.058, 0.062), float3(0.16, 0.16, 0.155), float3(0.56, 0.54, 0.50), float3(0.30, 0.235, 0.155), float3(0.062, 0.036, 0.020), float3(0.045, 0.055, 0.030),
    float3(0.060, 0.105, 0.19), float3(0.15, 0.022, 0.025), float3(0.025, 0.030, 0.034), float3(0.42, 0.36, 0.27), float3(0.018, 0.055, 0.060), float3(0.28, 0.10, 0.045), float3(0.24, 0.30, 0.38), float3(0.033, 0.030, 0.030) };
// What a barber left, by number: black, chestnut, fair, copper, silver. It is in the seed of who has been there (`with_cut` in game/hook_places.blood).
static const float3 CUT[5] = { float3(0.010, 0.009, 0.010), float3(0.070, 0.036, 0.018), float3(0.27, 0.175, 0.080), float3(0.105, 0.036, 0.015), float3(0.36, 0.36, 0.37) };
// The skin of a body under another's face: hundredths of red, green and blue, see `packed_tint` in cook/asset/people.blood.
float3 tint(float packed) { uint n = uint(packed); return n == 0 ? float3(1) : float3(n & 255, n >> 8 & 255, n >> 16) / 100; }
// Somebody of the crowd (`dress_of` in traffic/people.blood): hair and trousers are free too. Every other one keeps the hair of the picture.
static const uint ANYBODY = 0x5b;
static const uint HAIR_OF[16] = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 2, 2, 2, 3, 4, 5 };
// Trousers, shoes, scarf and cap: a colour for the brightness of the picture, and how much of it.
static const float4 OTHERS[8] = { float4(1, 1, 1, 0), float4(1, 1, 1, 0), float4(0.62, 0.76, 1.12, 0.85), float4(1.35, 1.32, 1.25, 0.9), float4(1.35, 1.00, 0.70, 0.8), float4(0.52, 0.50, 0.50, 0.9), float4(1.10, 1.08, 0.66, 0.8), float4(1.25, 0.78, 0.76, 0.6) };
void person(inout Surface r, GpuMaterial m, uint seed, float cloth) {
    uint cut = seed >> 16 == 0x4a17 ? min(seed >> 8 & 255, 5u) : 0;
    if (seed >> 16 == 0x4a17) seed &= 255;
    bool anybody = seed >> 24 == ANYBODY;
    if (anybody) seed &= 0xffffff;
    uint h = hash(seed * 7 + 5), kind = r.model, g = anybody ? hash(h + 11) : 0;
    if (anybody) cut = HAIR_OF[g & 15];
    r.model = 0;
    float light = luma(r.base), dice = (h >> 8 & 255) / 255.0;
    if (kind == 11) {
        // 0 skin, 1/3 hair, 2/3 other clothes, 1 the coat. Roughness is in the picture.
        // From the scarf to the coat the colour runs over half a texel: a hard step showed the squares of the picture.
        float over = saturate((cloth - 0.75) * 6);
        // White shoes stay white.
        if (cloth > 0.5) r.base = lerp(r.base, light * OTHERS[g >> 4 & 7].rgb, OTHERS[g >> 4 & 7].w * saturate((0.45 - light) * 4));
        if (cloth > 0.5) r.base = lerp(r.base * lerp(1, 0.7 + 0.6 * dice, 0.8), (h >> 16) % 5 < 4 ? WORN[h >> 20 & 15] * clamp(pow(light / m.params[2], 0.9), 0.2, 2.2) : r.base * (0.75 + 0.45 * dice), over);
        else if (cloth > 0.17 && cut > 0) {
            // The picture calls a little of brow and collar hair as well: what is skin by its colour, or bluish as the lining, keeps it.
            float skin = saturate((light - 0.05) * 25) * saturate((r.base.r / max(r.base.b, 0.004) - 1.7 + 0.5 * saturate((light - 0.10) * 10)) * 2.5), lining = saturate((r.base.b * 1.06 - r.base.r) * 60);
            r.base = lerp(CUT[cut - 1] * clamp(pow(light / 0.05, 0.6), 0.45, 1.9), r.base, max(skin, lining));
        }
        else if (cloth > 0.17) r.base *= (h >> 18 & 3) == 0 ? float3(0.55, 0.52, 0.50) : lerp(float3(0.85, 0.82, 0.8), float3(1.25, 1.12, 1.0), dice);
        else r.model = 7;
        if (cloth > 0.17 && cloth <= 0.5) r.model = 8;
    } else if (kind == 8) {
        float above = saturate(cloth * 4 - 2.5), worn = saturate(cloth * 4 - 0.6);
        if (m.params[2] > 0) {
            // One in three keeps the clothes of the picture.
            if ((h >> 16) % 3 != 0) r.base = lerp(r.base, WORN[h >> 20 & 15] * clamp(pow(light / m.params[2], 0.85), 0.25, 1.9), above);
            else r.base *= lerp(1, 0.75 + 0.4 * dice, above);
            // Trousers and shoes: lighter, darker, bluer or greyer.
            float3 other = (h & 3) == 0 ? light * float3(1.05, 1, 0.92) : (h & 3) == 1 ? light * float3(0.62, 0.62, 0.68) : r.base * (0.55 + 0.7 * dice);
            r.base = lerp(r.base, other, worn * (1 - above));
        }
        r.rough = lerp(0.5, 0.86, worn);
        if (worn < 0.5) { r.model = 7; r.base *= tint(m.params[3]); }
    } else {
        float hair = kind == 10 ? 1 : cloth;
        if (m.params[2] > 0) {
            // Darker or a little warmer. Never far from the picture: some locks are no hair to it, and they stayed behind as black blots on grey.
            r.base *= lerp(1, lerp(float3(0.7), float3(1.22, 1.1, 0.98), dice), hair);
        }
        r.rough = lerp(0.52, 0.70, hair);
        if (hair < 0.5) { r.model = 7; r.base *= tint(m.params[3]); } else r.model = 8;
    }
    // No two skins are alike, but neck and hands are those of the face.
    if (r.model == 7) r.base *= kind == 11 || m.params[3] > 0 ? lerp(float3(0.88, 0.84, 0.80), float3(1.02, 1.01, 1.0), (h >> 24) / 255.0) : lerp(float3(0.80, 0.74, 0.68), float3(1.04, 1.02, 1.0), (h >> 24) / 255.0);
    // In a cab the light comes through panes on every side. There the wrap about an ear or a hand has no dark side to end on and glows red.
    // The picture calls the rim of an ear and of the nape hair, and as hair it glows even more.
    bool rim = r.model == 8 && light > 0.14 && r.base.r > 1.7 * r.base.b;
    if ((r.model == 7 || rim) && kind == 11 && m.params[3] == 1) { r.model = 0; r.base = lerp(luma(r.base), r.base, 0.65) * 0.85; }
}

// A far wall draws its windows: surround, sill, shutters, sashes, string courses and shop fronts, each as soft as a pixel is wide.
// Returns false where there is glass.
float box1(float x, float lo, float hi, float w) { return saturate((min(hi, x + w * 0.5) - max(lo, x - w * 0.5)) / w); }
// What `storey_row` in cook/mesh/room.blood says of the storey: `told` is false for walls that have no parts near by.
struct Storey { bool told, arcaded, door, high; float3 slat, stone; uint how, head, gate; float rail, slot, h; };
bool wall(inout Surface r, Tap s, float2 c, bool shop, float2 open, uint seed, uint house, float2 w, uint key, uint pair, bool homely, uint manner, Storey st) {
    float v = frac(s.uv.y);
    r.rough = 0.9;
    // 1: a great front, without shutters and shops. 2: a courtyard, with doors, garages and windows below.
    bool great = manner == 1, court = manner == 2;
    float3 trim = st.told && any(st.stone > 0) ? st.stone : saturate(r.base * 1.12 + 0.05);
    // String course and the shade under it.
    r.base = lerp(r.base, trim, box1(v, 0, 0.035, w.y));
    r.base *= 1 - 0.35 * box1(v, 0.965, 0.995, w.y);
    if (shop) {
        float y = s.uv.y;
        uint trade = great ? 17 : far_trade(key, uint(int(floor(s.uv.x))) & 63, homely), roll = dice(key, uint(int(floor(s.uv.x))) & 63, 6);
        if (court) {
            trade = 17; homely = roll % 8 < 4;
            if (roll % 8 == 7) return true;
            if (roll % 8 > 3) {
                // A plain door, or a wide one of ribbed steel or planks for a car or a workshop.
                float half_ = roll % 8 == 4 ? 0.13 : 0.36, lid = roll % 8 == 4 ? -0.42 : -0.34;
                float leaf_ = box1(c.x, -half_, half_, w.x) * box1(y, -1, lid, w.y);
                float3 paint = (roll >> 4 & 3) == 0 ? float3(0.035, 0.065, 0.045) : (roll >> 4 & 3) == 1 ? float3(0.11, 0.065, 0.035) : float3(0.20, 0.20, 0.19);
                float ribs = roll % 8 == 4 ? 1 : 0.85 + 0.15 * sin((roll >> 6 & 1) != 0 ? y * 260 : c.x * 180) * saturate(1.5 - max(w.x, w.y) * 60);
                r.base = lerp(r.base, trim, box1(c.x, -half_ - 0.03, half_ + 0.03, w.x) * box1(y, -1, lid + 0.03, w.y));
                r.base = lerp(r.base, paint * ribs * (1 - 0.5 * box1(abs(c.x), 0, 0.008, w.x)), leaf_);
                r.rough = lerp(r.rough, 0.55, leaf_);
                return true;
            }
        }
        uint here = uint(int(floor(s.uv.x)));
        if (st.told && st.gate != 0 && !st.door && here == st.gate) { trade = 17; homely = great = false; }
        if (st.told && st.door && here == st.gate) {
            // The door of a house of flats, with a light over it.
            float leaf_ = box1(c.x, -0.19, 0.19, w.x) * box1(y, -1, -0.32, w.y);
            r.base = lerp(r.base, trim, box1(c.x, -0.24, 0.24, w.x) * box1(y, -1, -0.27, w.y));
            r.base = lerp(r.base, y > -0.45 ? float3(0.03, 0.03, 0.03) : float3(0.075, 0.042, 0.024) * (1 - 0.5 * box1(abs(c.x), 0, 0.01, w.x)), leaf_);
            r.rough = lerp(r.rough, 0.5, leaf_);
            return true;
        }
        if (trade == 17 && (great || homely)) {
            // No shop: a barred window in a stone frame, over a cellar light.
            r.base = lerp(r.base, trim, box1(c.x, -0.20, 0.20, w.x) * box1(y, -0.735, -0.27, w.y));
            float pane = box1(c.x, -0.157, 0.157, w.x) * box1(y, -0.70, -0.30, w.y), bars_ = 0.35 * saturate(1.5 - w.x * 40) * step(0.75, frac(c.x * 22));
            r.base = lerp(r.base, 0.035 + 0.25 * bars_ + 0.06 * box1(abs(c.x), 0, 0.012, w.x), max(pane, box1(c.x, -0.128, 0.128, w.x) * box1(y, -0.96, -0.88, w.y)));
            r.rough = lerp(r.rough, 0.35, pane);
            return true;
        }
        if (trade == 17) {
            // A carriage gate: green leaves under a round head.
            float head = -0.43 + 0.2 * sqrt(saturate(1 - c.x * c.x * 7.5)), leaf_ = box1(c.x, -0.365, 0.365, w.x) * box1(y, -1, head, w.y);
            r.base = lerp(r.base, trim, box1(c.x, -0.43, 0.43, w.x) * box1(y, -1, head + 0.05, w.y));
            r.base = lerp(r.base, float3(0.022, 0.045, 0.030) * (y > -0.68 ? 0.45 : 1) * (1 - 0.5 * box1(abs(c.x), 0, 0.01, w.x)), leaf_);
            r.rough = lerp(r.rough, 0.5, leaf_);
            return true;
        }
        float3 board = hash_colour(seed) * float3(0.10, 0.09, 0.07) + 0.012;
        float front = box1(c.x, -0.37, 0.37, w.x) * box1(y, -1, -0.08, w.y);
        float glass = box1(c.x, -0.33, 0.33, w.x) * box1(y, -0.8, -0.2, w.y) * (1 - box1(abs(c.x), 0, 0.012, w.x));
        if (glass > 0.5 && trade < 16) return false;
        r.base = lerp(r.base, board, front);
        r.rough = lerp(r.rough, 0.45, front);
        // The sign over the window, or a closed shutter.
        r.base = lerp(r.base, lerp(board, float3(0.6, 0.55, 0.42), 0.35 * box1(y, -0.165, -0.115, w.y) * box1(abs(c.x), 0, 0.2, w.x)), front * step(-0.19, y));
        if (glass > 0.5) r.base = float3(0.20, 0.20, 0.19) * (0.8 + 0.2 * sin(y * 260) * saturate(1.5 - w.y * 80));
        return true;
    }
    // As `Placer.front` rolls it.
    uint roll = dice(key, uint(int(floor(s.uv.x))) / pair & 63, 10 + uint(floor(s.uv.y)));
    float inner = open.x * 0.5, y = c.y;
    r.base = lerp(r.base, trim, box1(c.x, -inner - 0.035, inner + 0.035, w.x) * box1(y, -0.03, open.y + 0.045, w.y));
    r.base = lerp(r.base, trim * 1.06, box1(c.x, -inner - 0.055, inner + 0.055, w.x) * box1(y, -0.04, -0.005, w.y));
    r.base *= 1 - 0.4 * box1(c.x, -inner - 0.05, inner + 0.05, w.x) * box1(y, -0.065, -0.04, w.y);
    // The first floor of the old houses has pediments, the others a ledge over each window.
    bool noble = st.told ? st.head > 1 : !great && !court && s.uv.y < 1;
    if (st.told) great = false;
    if (!great && !noble && (!st.told || st.head == 1)) r.base *= 1 - 0.35 * box1(c.x, -inner - 0.06, inner + 0.06, w.x) * box1(y, open.y + 0.05, open.y + 0.075, w.y);
    if (great || noble) {
        // A pediment on its own shade.
        r.base = lerp(r.base, trim * 1.06, box1(c.x, -inner - 0.10, inner + 0.10, w.x) * box1(y, open.y + 0.05, open.y + 0.085 + 0.06 * saturate(1 - abs(c.x) / (inner + 0.10)), w.y));
        r.base *= 1 - 0.35 * box1(c.x, -inner - 0.08, inner + 0.08, w.x) * box1(y, open.y + 0.025, open.y + 0.05, w.y);
    }
    // How much of the opening leaves or a blind cover from above, and whether leaves lie open beside it, as `Placer.front` rolls it.
    float cover = roll % 100 > 85 && !great ? 1 : 0;
    bool beside = !great && cover == 0;
    if (st.told) {
        uint d = roll % 100;
        cover = st.how == 0 ? (d < 64 ? 0 : d < 78 && st.high ? 0.5 : d < 86 ? 0.8 : 1) : st.how == 1 ? (d < 14 ? 0.45 : d < 25 ? 0.86 : d < 44 ? 0.17 : 0) : st.how == 2 && d < 22 ? 0.45 : 0;
        beside = st.how == 0 && d < (st.high ? 78 : 64);
    }
    // The paint of the modules near by: `manner` 3 is green, 4 brown.
    float3 slat = manner == 3 ? float3(0.10, 0.13, 0.095) : manner == 4 ? float3(0.11, 0.055, 0.03) : float3(0.27, 0.25, 0.20);
    if (st.told) slat = st.how == 0 ? st.slat : float3(0.19, 0.19, 0.185);
    slat *= 0.82 + 0.3 * sin(y * 330) * saturate(1.5 - w.y * 100);
    bool split = st.told && st.how == 0 && cover == 0.5;
    float leafs = beside ? box1(abs(c.x), inner + 0.01, open.x, w.x) * box1(y, 0, split ? open.y * 0.5 : open.y, w.y) : 0;
    float lid = cover == 0 ? 0 : box1(c.x, -inner, inner, w.x) * box1(y, st.how == 0 && cover == 0.8 ? 0 : open.y * (1 - cover), open.y, w.y) * (cover == 0.8 ? box1(abs(c.x), inner * 0.2, 1, w.x) : 1);
    leafs = max(leafs, lid);
    r.base = lerp(r.base, slat * (1 - 0.6 * box1(abs(c.x), 0, 0.008, w.x)), leafs);
    r.rough = lerp(r.rough, 0.6, leafs);
    if (lid > 0.5) return true;
    // A balcony: the slab with its shade below, and the rail that lets half of the wall through.
    if (st.told && st.rail > 0) {
        uint bay = uint(int(floor(s.uv.x))) & 63, floor_ = uint(floor(s.uv.y)), rank = dice(key, 31, 6) % 5;
        if (floor_ == 0 ? bay % uint(st.rail) == 0 : !st.arcaded && (bay + key) % 3 == 0 && (floor_ == 1 ? rank > 0 : floor_ == 2 && rank > 2)) {
            float half_ = (frac(st.rail) > 0 ? 0.88 : 1.28) / st.slot, up = y * st.h, soft = w.y * st.h;
            float wide = box1(c.x, -half_, half_, w.x);
            r.base *= 1 - 0.45 * wide * box1(up, -0.75, -0.22, soft);
            r.base = lerp(r.base, trim, wide * box1(up, -0.22, -0.06, soft));
            float rail = wide * (0.42 * box1(up, -0.06, 0.90, soft) + 0.5 * box1(up, 0.88, 0.94, soft));
            r.base = lerp(r.base, 0.025, rail);
            if (rail > 0.3 && beside == false && lid < 0.5 && abs(c.x) < inner) return true;
        }
    }
    float hole = box1(c.x, -inner, inner, w.x) * box1(y, 0, open.y, w.y);
    // Sashes: a frame, a middle post, one bar.
    float bars = 1 - box1(c.x, -inner + 0.018, inner - 0.018, w.x) * box1(y, 0.022, open.y - 0.022, w.y) * (1 - box1(abs(c.x), 0, 0.010, w.x)) * (1 - box1(y, open.y * 0.68, open.y * 0.68 + 0.018, w.y));
    if (hole > 0.5 && bars < 0.5) return false;
    r.base = lerp(r.base, float3(0.46, 0.44, 0.39) * (y > open.y - 0.05 ? 0.45 : 0.85), hole);
    r.rough = lerp(r.rough, 0.5, hole);
    return true;
}

// `n`, `tangent` in relative space; `to_eye` a unit vector; `flip` for the back of a two-sided face.
// `local` is the place in the model at rest, `hurt` how deep it was pushed in, `see` is for windows only. `over` is what lies on ground `m`, if anything: `on` is its tap.
// Ground takes `s` in metres of the world. `K`: the kinds that can come, see kinds.slang; the rest is left out of the program.
Surface surface<let K: uint>(FrameData* f, GpuMaterial m, GpuInstance* it, Tap s, float3 n, float4 tangent, float3 to_eye, bool back, float3 place, float3 local = 0, float hurt = 0, Sight see = {}, GpuMaterial* over = nullptr, Tap on = {}, uint2 pixel = 0) {
    Surface r;
    r.low = 0;
    r.model = m.model & 255;
    if ((m.model & 4096) != 0) { s.uv *= m.uv_scale; s.dx *= m.uv_scale; s.dy *= m.uv_scale; }
    float4 tint = float4(m.tint[0], m.tint[1], m.tint[2], m.tint[3]);
    if ((m.model & 256) != 0) tint.rgb *= rgb8(it.tint);
    r.base = tint.rgb;
    r.rough = tint.w;
    r.metal = m.params[0];
    r.occlusion = 1;
    r.behind = 0;
    r.coat = 0;
    r.emission = 0;
    float3 t = normalize(tangent.xyz - n * dot(n, tangent.xyz)), b = cross(n, t) * tangent.w;
    r.normal = n;
    if ((K & K_WINDOW) != 0 && r.model == 2) {
        bool far = (m.model & 16384) != 0;
        uint seed = it.seed, spot = 0;
        if (far) {
            // A wall that draws its own windows: uv counts bays and storeys.
            float2 at = floor(s.uv), c = float2(s.uv.x - at.x - 0.5, s.uv.y - at.y - m.params[2]);
            uint pair = (see.bits & 2) != 0 ? 2 : 1, house = see.bits >> 4;
            // Walls that have parts near by count as those do: the storeys by their own heights, each window of its own size.
            uint rows = uint(m.params[3]) >> 3, storeys = see.told >> 4;
            m.params[3] = uint(m.params[3]) & 7;
            Storey st = {};
            st.told = rows != 0 && (s.uv.y < 0 || storeys != 0);
            if (st.told) {
                uint paint = see.told & 7, mix = dice(paint, 7, 8);
                // As `wall_tint` mixes it, on the plaster of the parts.
                float g = 0.93 + 0.09 * paint / 7.0;
                uint cut = uint(f.materials[rows].porosity);
                // The colours of `arcade_stone` and `roma_stone`.
                if (cut >= 16) st.stone = cut >> 4 == 5 ? float3(0.413, 0.376, 0.332) : float3(0.617, 0.539, 0.423);
                if ((cut & 8) == 0) r.base *= float3(0.913, 0.896, 0.871) * (g + (float3(mix & 31, mix >> 5 & 31, mix >> 10 & 31) / 31 - 0.5) * 0.08);
                if (s.uv.y < 0) {
                    st.door = (see.told & 8) != 0; st.gate = storeys;
                    // As `foot_tint` chooses it: stone, a darker coat, or the wall's own.
                    uint coat = dice(paint, 11, 2) % 100;
                    // The wall's picture comes on top: its last level is its mean.
                    if (coat < 26) r.base = float3(0.551, 0.507, 0.424) / max(m.albedo != 0 ? tex2d[NonUniformResourceIndex(m.albedo)].SampleLevel(samplers[WRAP], 0.5, 15).rgb : 1, 0.05); else if (coat < 44) r.base *= 0.8;
                }
                else {
                    st.arcaded = (see.told & 8) != 0;
                    uint last = f.materials[rows].model, i = 0, pick = 0;
                    float total = 0, low = 0, h = 1;
                    #define PICK(i) (storeys <= last + 1 ? (i + 1 == storeys && storeys > 1 ? last : i) : i < 2 ? i : i + last + 1 < storeys + 2 ? 1 : i + last + 1 - storeys)
                    for (i = 0; i < storeys; i++) total += f.materials[rows + min(PICK(i), 3)].params[3];
                    float up = s.uv.y / storeys * total;
                    // The frieze under the cornice.
                    if (up >= total) { r.metal = 0; r.model = 0; return r; }
                    for (i = 0; i < storeys; i++) { pick = min(PICK(i), 3); h = f.materials[rows + pick].params[3]; if (up < low + h || i + 1 == storeys) break; low += h; }
                    #undef PICK
                    GpuMaterial row = f.materials[rows + pick];
                    float k = total / storeys / h;
                    s.uv.y = i + min((up - low) / h, 0.999); s.dx.y *= k; s.dy.y *= k; see.unit.y /= k;
                    m.params[0] = row.params[0]; m.params[1] = row.params[2]; m.params[2] = row.params[1];
                    st.slat = float3(row.tint[0], row.tint[1], row.tint[2]); st.how = uint(row.tint[3]); st.head = uint(row.porosity) & 7; st.h = h; st.high = row.params[2] * h > 1.9; st.rail = row.puddle; st.slot = row.uv_scale;
                    at = floor(s.uv); c = float2(s.uv.x - at.x - 0.5, s.uv.y - at.y - m.params[2]);
                }
            }
            spot = uint(int(floor(at.x / pair))) & 63 | (uint(int(at.x)) & (pair - 1)) << 6 | (uint(int(at.y)) & 15) << 8;
            seed = hash(uint(int(at.x)) * 7919 + uint(int(at.y)) * 104729 + house);
            bool shop = s.uv.y < 0;
            Tap w = { s.uv * 4.4 * m.uv_scale, s.dx * 4.4 * m.uv_scale, s.dy * 4.4 * m.uv_scale };
            if (m.albedo != 0) r.base *= tap(m.albedo, w).rgb;
            float2 wide = max(abs(s.dx) + abs(s.dy), 1e-4);
            if (wall(r, s, c, shop, float2(m.params[0], m.params[1]), seed, house, wide, house, pair, (see.bits & 1) != 0, uint(m.params[3]), st)) {
                r.metal = 0;
                r.model = 0;
                // Its picture is in already: laid on twice, every wall beyond 250 m went dark.
                m.albedo = 0;
                if (fx_of(f).wear != 0) weather(f, PLASTER, r, place, n, 10, float2(wide.x * 4, 0), float2(0, wide.y * 4), 0);
            } else {
                r.base = 0.02;
                if (st.how == 4) see.told |= 0x1000;
                s.uv = shop ? float2(c.x / 0.66 + 0.5, (s.uv.y + 0.8) / 0.6) : float2(c.x / m.params[0] + 0.5, c.y / m.params[1]);
                if (shop) m.model |= 2048;
            }
        }
        if (r.model == 2) {
            // Behind the pane; the pane itself reflects like glass.
            if (far && (see.told & 0x1000) != 0) r.base = 0.03; // a church is dark
            else r.behind = window(f, r.base, r.emission, r.normal, m, it, s.uv, far, spot, n, to_eye, local, place, see);
            r.rough = 0.04;
            r.metal = 0;
            r.coat = 1;
            if (dot(r.normal, to_eye) < 0.02) r.normal = n;
            return r;
        }
    }
    if ((K & K_GROUND) != 0 && (m.model & 8192) != 0) {
        uint kind = m.model >> 16;
        Tap metres = s;
        if (kind >= ASPHALT && n.y > 0.5) {
            ground(f, m, kind, r, place, to_eye, n, s.dx, s.dy, pixel);
            m.albedo = m.arm = m.normal = 0;
        }
        s.uv = frac(place.xz * m.uv_scale); s.dx *= m.uv_scale; s.dy *= m.uv_scale;
        // World x runs along the picture, world z down it.
        t = normalize(float3(1, 0, 0) - n * n.x); b = cross(n, t);
        if ((K & K_RARE) != 0 && over != nullptr) {
            if (m.albedo != 0) { r.base *= tap(m.albedo, s).rgb; m.albedo = 0; }
            float3 ot = normalize(tangent.xyz - n * dot(n, tangent.xyz));
            lay_on(f, *over, over.model >> 16, r, on, place, n, ot, cross(n, ot) * tangent.w, metres.dx, metres.dy);
            m.arm = m.normal = 0;
        }
    }
    float bottom = 0;
    if (m.model >> 16 == STAINED) {
        // The piece under a sill is plaster like the wall around it; its own picture only says how far the sill is.
        bottom = saturate(1.05 - s.uv.y);
        float wide = length(max(abs(s.dx), abs(s.dy)) * float2(4, 1)) * 0.5;
        s.uv = float2(local.x, -local.y) * 0.5; s.dx = float2(wide, 0); s.dy = float2(0, wide);
        m.uv_scale = 0.5;
    }
    if ((K & K_THING) != 0 && (m.model & 2048) != 0 && m.model >> 16 == 41) {
        // A film: one of sixteen pictures for five seconds, a little nearer all the time, trembling in its gate.
        float turn = f.seconds / 5, k = frac(turn), t = floor(f.seconds * 18);
        uint cell = uint(turn) % 16;
        float2 q = (s.uv - 0.5) * lerp(0.90, 0.84, k) + 0.5 + float2(frac(sin(t * 12.9) * 43.7) - 0.5, frac(sin(t * 78.2) * 43.7) - 0.5) * 0.0022;
        s.uv = (float2(cell % 4, cell / 4) + q) / 4;
        s.dx *= 0.22; s.dy *= 0.22;
        // Bright enough to light the hall, dark enough that the picture on it keeps its greys.
        m.params[3] *= 0.3 * saturate(k * 9) * saturate((1 - k) * 9) * (0.93 + 0.07 * frac(sin(t * 37.7) * 43.7));
    }
    if (r.model != 2 && m.albedo != 0) {
        float4 q = tap(m.albedo, s);
        r.base *= q.rgb;
        if ((K & K_THING) != 0 && r.model >= 8 && r.model <= 11) {
            person(r, m, it.seed, q.a);
            // Close by a woollen coat shows its hairs, half a millimetre wide: the picture has one texel to the millimetre.
            float wide = length(max(abs(s.dx), abs(s.dy))) * 2048, close = m.params[3] == 2 && q.a > 0.9 ? saturate(1.4 - wide * 1.6) : 0;
            if (close > 0) r.base *= 1 + 0.42 * close * (blobs(s.uv * float2(2900, 4700)) * 0.6 + blobs(s.uv * float2(5300, 2300) + 71) * 0.4 - 0.5);
        }
    }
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
    uint kind = (m.model & 2048) != 0 ? 0 : m.model >> 16;
    if (kind >= PLASTER && kind <= TILES && r.model != 1) {
        // Metres along the wall and up it, a pixel wide.
        float wide = length(max(abs(s.dx), abs(s.dy))) / max(m.uv_scale, 1e-3);
        bool cut = (kind == STONE || kind == POLISHED) && m.params[3] > 0;
        // Veins of cut stone are fainter than the picture of one polished tile.
        if (cut) r.base = lerp(tint.rgb, r.base, 0.42);
        weather(f, kind, r, place, n, local.y, float2(wide, 0), float2(0, wide), bottom, cut ? float2(m.params[2], m.params[3]) : 0, see.bent ? ign(float2(pixel) + 17, f.frame) : -1);
    }
    if ((K & K_THING) != 0 && r.model == 1) paint(f, r, it, local, hurt, t, b, saturate(dot(n, to_eye)));
    bool gone = false;
    if ((K & K_THING) != 0 && (m.model & 2048) != 0) {
        float3 c = float3(m.params[0], m.params[1], m.params[2]);
        float peak = max(c.r, max(c.g, c.b));
        r.metal = 0;
        // Lamp groups of vehicles follow the instance; everything else burns from dusk on.
        uint group = m.model >> 16;
        float on = group == 40 || group == 41 ? 1 : group > 4 ? 0 : group != 0 ? it.flags >> (7 + group) & 1 : dusk(f);
        if (group == 1 && (it.flags & CAR_HIGH) != 0) on = 1.8;
        // The same lens burns low as a rear lamp and high as a brake lamp.
        if (group == 2) on = (it.flags & CAR_BRAKE) != 0 ? 1 : on * 0.06;
        if (group == 3 && (it.flags & (local.x < 0 ? CAR_LEFT : CAR_RIGHT)) != 0) on = 1;
        // A broken unit stays dark: a black hole with splinters in it.
        uint out_ = it.flags >> 24 & 15;
        if (out_ != 0 && group < 4 && group > 0 && (it.flags & 0x40000) == 0 && uint64_t(it) >= uint64_t(f.instances + f.static_count) && (out_ >> ((local.z < 0 ? 0 : 2) + (local.x < 0 ? 0 : 1)) & 1) != 0) { on = 0; gone = true; }
        // Classes 5 to 7 are the red, green and yellow of a signal.
        if (group > 4 && group < 40 && (it.flags & 16) != 0) on = float(f.signal_count == 0 ? group == 6 : it.seed < f.signal_count && f.signals[it.seed] == group - 5);
        r.emission = m.params[3] * peak * on;
        // A signal must read against sunlit stone, and at night it must not dazzle. The dark ones are smoked glass.
        if (group > 4 && group < 40) {
            r.emission *= lerp(4.5, 0.012, dusk(f));
            r.base *= 0.07;
            r.rough = 0.16;
        }
        // A head lamp throws its light ahead: from the side the bowl shows.
        if (group == 1) r.emission *= 0.002 + 0.998 * pow(saturate(dot(to_eye, -normalize(float3(it.transform[2], it.transform[6], it.transform[10])))), 60);
        // The filament stands in its bowl: the picture of the lamp says where it is bright.
        if (group > 0 && group < 4 && m.albedo != 0) r.emission *= clamp(luma(r.base) / max(luma(float3(m.tint[0], m.tint[1], m.tint[2])) * 0.12, 1e-3), 0.12, 1.4);
        // With a picture anything else is a lit sign and keeps its colours.
        if (r.emission > 0 && (m.albedo == 0 || group > 0 && group < 4)) r.base = c / max(peak, 1e-4);
    }
    if ((K & K_THING) != 0 && gone) {
        float2 q = local.xy * 38;
        float splinter = step(0.62, blobs(q * float2(1, 2.3)) * 0.6 + blobs(q.yx * 1.7) * 0.4);
        r.base = lerp(float3(0.012), float3(0.35), splinter * 0.6);
        r.rough = lerp(0.8, 0.12, splinter);
        r.metal = splinter * 0.6;
        r.normal = normalize(r.normal + (t * (blobs(q) - 0.5) + b * (blobs(q.yx) - 0.5)) * 1.4);
        r.coat = 0;
        r.emission = 0;
    } else if ((K & K_THING) != 0 && (it.flags & 0x40000) == 0 && uint64_t(it) >= uint64_t(f.instances + f.static_count)) {
        if ((m.model & 2048) != 0 && m.model >> 16 < 4) lens(f, r, it, local, t, b, to_eye);
        else if (r.model == 0) parts(f, r, it, local, n, t, b);
    }
    if (m.model >> 16 == 0 || kind >= PLASTER || r.model == 1) dirt(f, r, it, local);
    if ((K & K_THING) != 0 && r.model == 1) r.normal = normalize(r.normal + beads(f, local, n, t, b, ddx_local(f, it, local).x) * r.coat);
    // Dry stone that soaks up water has open grains: it does not shine like a photograph's gloss map says.
    if (n.y > 0.7 && (m.model >> 16 < ASPHALT || kind >= PLASTER && kind != POLISHED)) r.rough = max(r.rough, 0.68 * smoothstep(0.1, 0.4, m.porosity) * (1 - r.metal));
    // The colour of brass is what it mirrors times its own: tints picked by eye glow orange before a sunlit house. Old brass is paler.
    if (r.coat < 0.4) r.base = lerp(r.base, lerp(luma(r.base), r.base, 0.42), r.metal);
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
    s.low = 0;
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
