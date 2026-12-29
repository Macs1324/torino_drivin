// The rooms behind the glass: a box with floor, ceiling and walls, furniture, people and lamps as cut-outs standing in it, and
// curtains right behind the pane. Near windows, walls that draw their windows and walls that rays meet name a room by wall, bay
// and storey (cook/mesh/room.blood), so all of them show the same one. Pictures: tools/tex/rooms.py, docs/formats-tex.md.
#pragma once
#include "../fx/fx.slang"

// How a pixel looks at a surface: its width and height there and the distance in metres, the surface's metres a uv, and the 16
// bits of the first corner's tangent.
struct Sight { float3 dx, dy; float away; float2 unit; uint bits, told; bool bent; };

// As in cook/mesh/street.blood.
uint dice(uint seed, uint a, uint b) {
    uint h = seed * 747796405u + a * 2654435761u + b * 3266489917u + 1013904223u;
    h = (h ^ h >> 15) * 2246822519u;
    h = (h ^ h >> 13) * 3266489917u;
    return h ^ h >> 16;
}
float share_of(uint h, uint from) { return (h >> from & 255) / 255.0; }

// ---- Who is in ----

// The part of the homes that have a lamp on, hour by hour.
static const float AWAKE[24] = { 0.20, 0.10, 0.05, 0.04, 0.04, 0.07, 0.20, 0.28, 0.20, 0.10, 0.06, 0.05, 0.06, 0.06, 0.05, 0.05, 0.10, 0.26, 0.38, 0.44, 0.45, 0.43, 0.38, 0.28 };
float awake(FrameData* f) {
    float h = clamp(fx_of(f).hour, 0, 23.999);
    uint i = uint(h);
    return lerp(AWAKE[i], AWAKE[(i + 1) % 24], h - i);
}
// Three rooms make a flat. When nobody is in, all of it is dark.
struct Home { uint flat, room; bool lit, tv; };
Home home_of(FrameData* f, uint key, uint storey, uint room) {
    Home r;
    r.flat = dice(key, room / 3, 100 + storey);
    r.room = dice(key, room, 200 + storey);
    float much = awake(f);
    bool in_ = share_of(r.flat, 0) < min(much * 1.5, 0.95);
    r.lit = in_ && share_of(r.room, 0) < 0.70;
    r.tv = share_of(r.flat, 8) < min(much * 1.5, 0.95) && share_of(r.room, 8) < 0.7 && dusk(f) > 0.3;
    return r;
}
// 0 dark, 1 closed with its display lit, 2 open.
uint shop_state(FrameData* f, uint h, uint trade) {
    float t = fx_of(f).hour;
    bool late = trade == 0 || trade == 7 || trade == 8 || trade == 14;
    if (t > 7.4 + share_of(h, 0) * 1.7 && t < (late ? 22.4 : 19.0) + share_of(h, 8) * (late ? 1.6 : 0.9)) return 2;
    if (late && t < share_of(h, 8) * 0.8) return 2;
    return share_of(h, 16) < (t > 1 && t < 7 ? 0.3 : 0.72) ? 1 : 0;
}
// Bulbs of 3,000 to 5,000 K, like those of the rooms one can enter. By day the eye takes them for paler than they are; at night the camera's white already leans to them.
float3 lamp_colour(FrameData* f, uint h) {
    uint k = h % 16;
    float3 day = k < 8 ? float3(1, 0.76, 0.52) : k < 13 ? float3(1, 0.83, 0.64) : k < 15 ? float3(1, 0.91, 0.80) : float3(0.82, 0.92, 1);
    float3 night = k < 8 ? float3(1, 0.57, 0.26) : k < 13 ? float3(1, 0.65, 0.35) : k < 15 ? float3(1, 0.76, 0.51) : float3(1, 0.91, 0.82);
    return lerp(day, night, dusk(f));
}
// Light of a lamp that fills the scale of a room's picture, cd/m2.
float home_power(FrameData* f, uint h) { return lerp(160, 24, night_of(f)) * (0.35 + 1.1 * share_of(h, 16)); }
float shop_power(FrameData* f, uint h) { return lerp(520, 36, night_of(f)) * (0.75 + 0.5 * share_of(h, 16)); }

// The trade of a far shop as cook/mesh/trade.blood rolls it: 16 rolled down, 17 a barred window or a door.
static const uint NAMES[33] = { 0, 1, 5, 2, 6, 13, 8, 1, 7, 3, 4, 4, 10, 3, 4, 2, 5, 0, 12, 6, 11, 14, 9, 5, 10, 14, 9, 13, 10, 15, 5, 9, 7 };
uint trade_of(uint h, bool homely) {
    uint r = h >> 11 & 15;
    if ((h >> 3) % 100 < (homely ? 9 : 26)) return (h >> 5) % 4;
    if (homely && (h >> 3) % 100 < 82) return 17;
    uint kind = r < 4 ? 0 : r < 6 ? 1 : r < 7 ? 2 : r < 9 ? 3 : r < 11 ? 4 : r < 14 ? 5 : 7;
    return kind == 2 ? 16 : kind == 3 ? 17 : kind == 5 ? (h >> 5) % 12 : NAMES[(kind * 5 + (h >> 9 & 3) * 13) % 33];
}
// No two neighbours keep the same trade: `settled` in trade.blood.
uint far_trade(uint key, uint bay, bool homely) {
    uint first = trade_of(dice(key, bay, 1), homely);
    if ((bay & 1) == 0 || first > 15) return first;
    uint a = trade_of(dice(key, bay - 1, 1), homely), c = trade_of(dice(key, bay + 1, 1), homely);
    for (uint k = 0; k < 6; k++) { uint t = trade_of(dice(key, bay + 64 * k, 1), homely); if (t > 15 || (t != a && t != c)) return t; }
    return first;
}

// ---- The box ----

struct Room {
    float3 size;         // metres; the glass is at z = 0
    float3 at, dir;      // where the ray enters, from the lower left corner, and its way in: x right, y up, z into the house
    float2 gx, gy;       // a pixel's width and height on the glass
    float away;
    float3 lamp;         // place of the hanging lamp
    bool shop, lit;
    float3 tint;
    float tv;            // light of a television, 0 when off
    float spill;         // what the lamps over the goods in the window leave for the rest
};
// What was seen so far: by daylight, by lamplight, how much still passes, and how deep in the room it was on average.
struct Sum { float3 day, lamp; float left, deep; };

float3 lamp_on(Room r, float3 p, float3 n) {
    float3 sum = r.spill * r.tint / (1 + p.z * p.z * 0.12);
    if (r.lit) {
        // A shop has a row of lights, a home one lamp.
        for (uint i = 0; i < (r.shop ? 2 : 1); i++) {
            float3 l = (r.shop ? float3(r.size.x * 0.5, r.size.y - 0.4, r.size.z * (0.22 + 0.5 * i)) : r.lamp) - p;
            float d2 = dot(l, l) + 0.15;
            sum += (0.3 + 0.7 * saturate(dot(n, l) / sqrt(d2))) * (r.shop ? 1.5 : 1.7) / (d2 + 1.6);
        }
        sum = (sum + 0.07) * r.tint;
    }
    if (r.tv > 0) {
        float3 l = float3(r.size.x * 0.5, r.size.y * 0.35, r.size.z - 0.1) - p;
        sum += float3(0.45, 0.65, 1) * r.tv * 0.8 * (0.3 + 0.7 * saturate(dot(n, normalize(l)))) / (dot(l, l) + 1.5);
    }
    return sum;
}
// Share of the daylight on the glass that reaches a place in the room.
float day_on(Room r, float3 p, float3 n) {
    float z = p.z / (r.shop ? 2.4 : 1.9), low = saturate(1.15 - 0.45 * p.y / r.size.y);
    return (r.shop ? 0.34 : 0.22) * (0.35 + 0.65 * saturate(0.5 - 0.7 * n.z + 0.3 * n.y)) * low / (1 + z * z) + 0.008;
}
void add(inout Sum s, Room r, float4 q, float glow, float3 p, float3 n) {
    float3 c = q.rgb * q.a * s.left;
    s.day += c * day_on(r, p, n);
    s.lamp += c * lamp_on(r, p, n) + (r.lit ? glow * s.left * q.a : 0) * lerp(r.tint, 1, 0.25);
    s.deep += s.left * q.a * p.z;
    s.left *= 1 - q.a;
}

// A cell of an atlas of 8 columns; `c` runs from its upper left corner, 0 to 1. Stays inside the cell however wide the pixel is.
float4 cell(uint t, uint rows, uint k, float2 c, float2 gx, float2 gy) {
    float2 pad = min(0.5 * (abs(gx) + abs(gy)) + 0.002, 0.5), many = float2(8, rows);
    return tex2d[NonUniformResourceIndex(t)].SampleGrad(samplers[WRAP_ANISO], (float2(k % 8, k / 8) + clamp(c, pad, 1 - pad)) / many, gx / many, gy / many);
}
// A cut-out that faces the street, `z` into the room. `box`: left, bottom, width and height of its cell in metres. `half`: 1 and 2
// take the left and the right half of the cell. `flip` mirrors it.
void card(FrameData* f, inout Sum s, Room r, uint k, uint half, float4 box, float z, bool flip) {
    if (s.left < 0.03) return;
    float2 q = r.at.xy + r.dir.xy / r.dir.z * z, c = (q - box.xy) / box.zw;
    if (any(c < 0) || any(c > 1) || q.y > r.size.y || q.x < 0 || q.x > r.size.x) return;
    float ez = r.away * r.dir.z, wide = (ez + z) / ez;
    float2 gx = r.gx * wide / box.zw, gy = r.gy * wide / box.zw;
    c.y = 1 - c.y; gx.y = -gx.y; gy.y = -gy.y;
    if (flip) { c.x = 1 - c.x; gx.x = -gx.x; gy.x = -gy.x; }
    if (half != 0) {
        float pad = min(0.25 * (abs(gx.x) + abs(gy.x)), 0.25);
        c.x = clamp(c.x * 0.5, pad, 0.5 - pad) + (half - 1) * 0.5; gx.x *= 0.5; gy.x *= 0.5;
    }
    Fx* fx = fx_of(f);
    float4 t = cell(fx.win_cards, 10, k, c, gx, gy);
    if (t.a > 0.01) add(s, r, t, r.lit ? cell(fx.win_glow, 10, k, c, gx, gy).r : 0, float3(q, z), float3(0, 0, -1));
}

// Floor, ceiling and walls. `side`, `back`, `floor_`, `top` are cells of win_walls; `soft` darkens the floor under the thing at `foot`.
void box(FrameData* f, inout Sum s, Room r, uint back, uint side, uint floor_, uint top, float3 foot) {
    if (s.left < 0.03) return;
    float3 d = r.dir, o = r.at, w = r.size;
    float tx = abs(d.x) < 1e-4 ? 1e5 : ((d.x > 0 ? w.x : 0) - o.x) / d.x, ty = abs(d.y) < 1e-4 ? 1e5 : ((d.y > 0 ? w.y : 0) - o.y) / d.y, tz = w.z / d.z;
    float t = max(min(tx, min(ty, tz)), 0), ez = r.away * d.z;
    float3 p = o + d * t, n;
    float2 c, gx, gy;
    uint k;
    if (t == tz) {
        // The picture keeps its shape, 4 to 3, and is cut at the sides; a wide room stretches it a little.
        float wide = (ez + w.z) / ez, span = max(w.x, w.y * 4 / 3);
        c = float2((p.x - w.x * 0.5) / span + 0.5, 1 - p.y / w.y);
        gx = r.gx * wide * float2(1 / span, -1 / w.y); gy = r.gy * wide * float2(1 / span, -1 / w.y);
        n = float3(0, 0, -1);
        k = back;
    } else {
        bool x = t == tx;
        // How the hit moves when the place on the glass does: the eye stays, the plane stays.
        float a = (x ? d.x : d.y) * r.away, e = (x ? o.x : o.y) - a, hit = x ? p.x : p.y, m = (hit - e) / a;
        float2 u = float2(x ? r.gx.x : r.gx.y, x ? r.gy.x : r.gy.y) * -m / a, v = m * float2(x ? r.gx.y : r.gx.x, x ? r.gy.y : r.gy.x) + (x ? d.y : d.x) * r.away * u;
        u *= ez;
        if (x) {
            // Seen from the street the left wall runs away to the right.
            c = float2(d.x > 0 ? 1 - p.z / w.z : p.z / w.z, 1 - p.y / w.y);
            gx = float2(u.x / w.z * -sign(d.x), -v.x / w.y); gy = float2(u.y / w.z * -sign(d.x), -v.y / w.y);
            n = float3(-sign(d.x), 0, 0);
            k = side;
        } else {
            c = float2(p.x / w.x, d.y > 0 ? p.z / w.z : 1 - p.z / w.z);
            float turn = d.y > 0 ? 1 : -1;
            gx = float2(v.x / w.x, turn * u.x / w.z); gy = float2(v.y / w.x, turn * u.y / w.z);
            n = float3(0, -sign(d.y), 0);
            k = d.y > 0 ? top : floor_;
        }
    }
    float4 q = cell(fx_of(f).win_walls, 8, k, c, gx, gy);
    // Corners are darker, and so is the floor under and behind what stands on it.
    float3 near = min(p, w - p);
    near.z = w.z - p.z;
    float3 ao = 1 - 0.38 * exp(-max(near, 0) / 0.28);
    float dim = (n.x == 0 ? ao.x : 1) * (n.y == 0 ? ao.y : 1) * (n.z == 0 ? ao.z : 1);
    if (n.y > 0.5) dim *= 1 - 0.6 * smoothstep(1.35, 0.7, abs(p.x - foot.x)) * smoothstep(0.75, 0.15, abs(p.z - foot.z - 0.2));
    float glow = q.a * 0.9;
    q.a = 1;
    q.rgb *= dim;
    add(s, r, q, glow, p, n);
    if (r.tv > 0 && k == 7 && t == tz) {
        float2 u = (c - float2(0.345, 0.515)) / float2(0.32, 0.26);
        if (all(u > 0) && all(u < 1)) {
            uint shot = hash(uint(f.seconds * 0.4) + uint(foot.x * 1000));
            s.lamp += s.left * r.tv * lerp(float3(0.35, 0.55, 1), float3(1, 0.8, 0.6), share_of(shot, 0) * saturate(1.4 - length(u - float2(share_of(shot, 8), 0.6)) * 2));
        }
    }
}

// ---- What stands in it ----

// By the back wall of a home: side walls, floor, and the thing before it.
static const uint HOME_SIDE[16] = { 8, 1, 2, 9, 4, 9, 9, 11, 0, 9, 10, 11, 9, 0, 14, 15 };
static const uint HOME_FLOOR[16] = { 1, 0, 0, 1, 0, 2, 6, 1, 1, 3, 1, 6, 4, 0, 3, 1 };
static const uint HOME_THING[16] = { 2, 8, 0, 1, 10, 6, 5, 9, 4, 7, 12, 9, 15, 10, 14, 11 };
static const uint HOME_HANG[12] = { 0, 1, 2, 3, 4, 5, 6, 7, 10, 12, 13, 14 };
// By trade: floor, ceiling, lamp, who serves.
static const uint SHOP_FLOOR[16] = { 5, 1, 5, 4, 1, 1, 4, 3, 2, 1, 3, 7, 7, 1, 3, 4 };
static const uint SHOP_TOP[16] = { 13, 11, 8, 8, 13, 12, 15, 14, 15, 12, 11, 11, 14, 11, 14, 15 };
static const uint SHOP_HANG[16] = { 1, 10, 0, 3, 1, 9, 8, 9, 4, 5, 4, 9, 6, 14, 9, 11 };
// What one of the two windows shows in some shops instead of the goods of the trade: something that is sold with them.
static const uint SHOP_ALSO[16] = { 2, 9, 0, 12, 15, 15, 13, 14, 2, 1, 7, 5, 9, 1, 7, 5 };
static const uint SHOP_WHO[16] = { 8, 9, 11, 10, 14, 14, 9, 8, 11, 13, 11, 13, 9, 13, 15, 9 };

void hang(FrameData* f, inout Sum s, inout Room r, uint k) { card(f, s, r, 56 + k / 2, 1 + (k & 1), float4(r.lamp.x - 0.467, r.lamp.y - 0.35, 0.933, 1.4), r.lamp.z, false); }
void person(FrameData* f, inout Sum s, Room r, uint k, float x, float z, bool flip) { card(f, s, r, 48 + k / 2, 1 + (k & 1), float4(x - 0.7, 0, 1.4, 2.1), z, flip); }

void home_in(FrameData* f, inout Sum s, Room r, uint h, bool someone, uint storey) {
    uint back = h >> 16 & 15, thing = HOME_THING[back];
    float x = r.size.x * (0.34 + 0.32 * share_of(h, 20));
    float3 foot = float3(x, 0, r.size.z * 0.66);
    if (someone) person(f, s, r, h >> 24 & 7, r.size.x * (0.2 + 0.6 * share_of(h, 12)), r.size.z * 0.36, false);
    if (thing != 4) hang(f, s, r, HOME_HANG[(h >> 5) % 12]);
    card(f, s, r, thing, 0, float4(x - 1.4, 0, 2.8, 2.1), foot.z, (h >> 27 & 1) != 0);
    uint top = storey < 2 ? 8 + (h >> 9) % 4 : (h >> 9 & 3) == 0 ? 11 : 12;
    box(f, s, r, back, HOME_SIDE[back], 48 + HOME_FLOOR[back], 48 + top, foot);
}

// A hall of a palace or a church: pictures and mirrors, a painted ceiling, heavy drapes at both sides and a great chandelier.
static const uint HALL_BACK[8] = { 2, 4, 8, 2, 0, 8, 4, 1 };
static const uint HALL_TOP[4] = { 10, 8, 10, 9 };
void hall_in(FrameData* f, inout Sum s, Room r, uint h, float2 pane, float2 size) {
    // Drapes hang from above the window to the floor.
    float2 c = float2(pane.x + r.dir.x / r.dir.z * 0.25 / size.x, saturate(pane.y * 0.96 + r.dir.y / r.dir.z * 0.25 / size.y)), g = float2(1, -1) / size;
    if (c.x > 0 && c.x < 1 && (h & 3) != 0) {
        float4 t = cell(fx_of(f).win_cards, 10, 64 + ((h >> 2 & 3) == 0 ? 3 : 4), float2(c.x, 1 - c.y), r.gx * g, r.gy * g);
        float3 q = t.rgb * t.a * s.left;
        s.day += q * 0.35;
        if (r.lit) s.lamp += q * 0.5 * lamp_on(r, float3(r.at.xy, 0.25), float3(0, 0, 1));
        s.deep += s.left * t.a * 0.25;
        s.left *= 1 - t.a;
    }
    uint k = (h >> 6) % 3, light = k == 2 ? 5 : k;
    card(f, s, r, 56 + light / 2, 1 + (light & 1), float4(r.lamp.x - 1.15, r.lamp.y - 0.9, 2.3, 3.45), r.lamp.z, false);
    uint back = HALL_BACK[h >> 9 & 7];
    box(f, s, r, back, back == 1 ? 1 : back == 4 ? 4 : 8, 48 + ((h >> 12 & 1) != 0 ? 5 : 1), 48 + HALL_TOP[h >> 13 & 3], float3(-9, 0, 0));
}

void shop_in(FrameData* f, inout Sum s, Room r, uint h, uint trade, uint state) {
    float mid = r.size.x * 0.5, ez = r.dir.z;
    // Goods on a plinth on both sides of the door, close to the glass.
    float2 q = r.at.xy + r.dir.xy / ez * 0.35;
    float left = q.x < mid ? -1 : 1, plinth = 0.42 + 0.2 * share_of(h, 20), px = mid + left * 1.12;
    Room spot = r;
    if (state != 0) { spot.lit = true; spot.shop = false; spot.lamp = float3(px, plinth + 1.9, 0.15); }
    // No two windows are dressed alike: other goods, nearer or farther, mirrored, and a glass shelf over them in every other shop.
    uint dress = dice(h, left > 0 ? 1 : 0, 77), goods = 32 + ((dress & 7) < 3 ? SHOP_ALSO[trade] : trade);
    float big = 0.82 + 0.3 * share_of(dress, 4), gx = px + (share_of(dress, 12) - 0.5) * 0.3;
    card(f, s, spot, goods, 0, float4(gx - 0.8 * big, plinth, 1.6 * big, 1.2 * big), 0.34 + 0.2 * share_of(dress, 20), (dress & 8) != 0);
    if ((h >> 25 & 1) != 0) {
        float y = plinth + 1.18;
        if (s.left > 0.03 && abs(q.x - px) < 0.74 && abs(q.y - y + 0.012) < 0.012) add(s, spot, float4(0.5, 0.56, 0.54, 0.7), 0, float3(q, 0.35), float3(0, 0, -1));
        card(f, s, spot, 32 + ((dress & 7) < 3 ? trade : SHOP_ALSO[trade]), 0, float4(px - 0.62, y, 1.24, 0.93), 0.36, (dress & 16) != 0);
    }
    if (s.left > 0.03 && abs(q.x - px) < 0.84 && q.y < plinth) {
        // The drawers of the old pharmacy.
        float2 k = float2(0.34, -0.26 / plinth);
        float4 c = cell(fx_of(f).win_walls, 8, 19, float2(0.5 + (q.x - px) * k.x, 1 + q.y * k.y), r.gx * k, r.gy * k);
        add(s, spot, float4(c.rgb * lerp(0.6, 1, q.y / plinth), 1), 0, float3(q, 0.3), float3(0, 0, -1));
    }
    float x = mid + (share_of(h, 12) - 0.5) * 0.8;
    float3 foot = float3(x, 0, r.size.z * 0.58);
    if (state == 2 && (h & 3) != 0) person(f, s, r, (h & 3) == 1 ? 12 : (h & 3) == 2 ? 13 : 5, mid + (share_of(h, 4) - 0.5) * 2.4, r.size.z * 0.36, (h & 4) != 0);
    hang(f, s, r, SHOP_HANG[trade]);
    card(f, s, r, 16 + trade, 0, float4(x - 1.6, 0, 3.2, 2.4), foot.z, false);
    if (state == 2) person(f, s, r, SHOP_WHO[trade], x + (share_of(h, 9) - 0.5) * 1.4, r.size.z * 0.70, false);
    box(f, s, r, 16 + trade, 32 + trade, 48 + SHOP_FLOOR[trade], 48 + SHOP_TOP[trade], foot);
}

// Cloth, blinds and pots right behind the pane; `pane` runs over the window from its lower left corner, `size` in metres.
void curtain(FrameData* f, inout Sum s, Room r, uint flat, uint window, float2 pane, float2 size) {
    uint a = flat >> 16 & 63, k = a < 14 ? 16 : a < 25 ? 1 : a < 38 ? 2 : a < 41 ? 3 : a < 44 ? 4 : a < 48 ? 5 : a < 51 ? 6 : a < 53 ? 7 : a < 57 ? 8 : a < 60 ? 9 : a < 61 ? 10 : 11;
    // At night some draw them.
    if (r.lit && k < 5 && (window & 7) < 3) k = 0;
    for (uint i = 0; i < 2; i++) {
        if (i == 0) { if ((window >> 8 & 3) != 0) continue; } else if (k == 16) break;
        uint what = i == 0 ? 12 + (window >> 10 & 3) : k;
        float z = i == 0 ? 0.08 : 0.14;
        float2 c = pane + r.dir.xy / r.dir.z * z / size, wide = 1 / size;
        // The cloth is a little wider than the window and hangs from above it.
        if (i == 1) { c = (c - 0.5) * 0.94 + 0.5; wide *= 0.94; }
        else { c.y = (c.y - 0.02) * size.y / size.x * 1.333; wide.y = wide.x * 1.333; }
        if (any(c < 0) || any(c > 1)) continue;
        bool flip = (window >> 12 & 1) != 0;
        float2 gx = r.gx * wide * float2(flip ? -1 : 1, -1), gy = r.gy * wide * float2(flip ? -1 : 1, -1);
        float4 t = cell(fx_of(f).win_cards, 10, 64 + what, float2(flip ? 1 - c.x : c.x, 1 - c.y), gx, gy);
        float3 p = float3(r.at.xy, z), q = t.rgb * t.a * s.left;
        // From the street it catches the day; at night the lamp shines through its folds.
        s.day += q * (i == 0 ? 0.5 : 0.42);
        if (r.lit || r.tv > 0) s.lamp += q * (i == 0 ? 0.35 : 0.75 * lerp(0.8, 1.25, luma(t.rgb))) * lamp_on(r, p, float3(0, 0, 1));
        s.deep += s.left * t.a * z;
        s.left *= 1 - t.a;
    }
}

// A shop closed for the night draws a grille.
void grille(inout Sum s, Room r) {
    float2 q = r.at.xy + r.dir.xy / r.dir.z * 0.1;
    float2 w = max(abs(r.gx) + abs(r.gy), 1e-4), c = abs(frac(float2(q.x / 0.14 + 0.5 * (int(floor(q.y / 0.06)) & 1), q.y / 0.06)) - 0.5) * float2(0.14, 0.06);
    float sharp = saturate(1.5 - max(w.x / 0.10, w.y / 0.045));
    float bar = max(1 - smoothstep(0.004, 0.004 + w.x, c.x), 1 - smoothstep(0.004, 0.004 + w.y, c.y)) * saturate(0.012 / max(w.y, 0.012) + 0.3), a = lerp(0.25, bar, sharp);
    s.day += s.left * a * 0.16;
    s.left *= 1 - a;
}

// The saloon of a tram: seats along the window, people standing behind them, a strip of light, the windows of the other side.
void tram_in(FrameData* f, inout Sum s, Room r, uint seed) {
    float2 q = r.at.xy + r.dir.xy / r.dir.z * 0.3, b = r.at.xy + r.dir.xy / r.dir.z * 2.2;
    float w = max(abs(r.gx.x) + abs(r.gy.x), 1e-3) / 0.85, x = abs(frac(q.x / 0.85) - 0.5);
    float seat = smoothstep(0.29 + w, 0.29 - w, x) * smoothstep(1.24, 1.20, q.y + max(x - 0.16, 0) * max(x - 0.16, 0) * 6);
    float3 c = float3(0.035, 0.06, 0.13) * (0.7 + 0.5 * smoothstep(0.9, 1.2, q.y));
    s.day += c * seat * 0.2; s.lamp += c * seat * 0.5;
    s.left *= 1 - seat;
    r.lit = true; r.shop = false; r.tint = float3(1, 0.95, 0.86);
    float cell_ = floor((r.at.x + r.dir.x / r.dir.z * 1.1) / 1.3);
    uint h = dice(seed, uint(int(cell_)), 7);
    r.lamp = float3((cell_ + 0.5) * 1.3, 2.3, 0.9);
    if (h % 8 < 3) person(f, s, r, (h >> 8) % 7, (cell_ + 0.5) * 1.3, 1.1, (h & 256) != 0);
    float pane = step(1.05, b.y) * step(b.y, 2.15) * smoothstep(0.47, 0.45, abs(frac(b.x / 1.45) - 0.5));
    // The strip of light runs along the middle of the ceiling.
    float z = r.dir.y > 1e-3 ? (2.35 - r.at.y) / r.dir.y * r.dir.z : 9, roof = step(z, 2.2);
    c = lerp(lerp(float3(0.42, 0.41, 0.38) * (0.5 + 0.2 * b.y), 0.025, pane), 0.5, roof);
    s.day += s.left * c * 0.12;
    s.lamp += s.left * (c * 0.4 * r.tint + roof * 0.5 * smoothstep(0.16, 0.10, abs(z - 1.1)));
}

// Fills base and emission of a window and returns how far behind the pane, along the view, lies what it shows. `place`: the point in the world; `it` its instance. The rest is as in `surface`.
float window(FrameData* f, inout float3 base, inout float emission, inout float3 normal, GpuMaterial m, GpuInstance* it, float2 uv, bool far, uint storey_bay, float3 n, float3 to_eye, float3 local, float3 place, Sight see) {
    Fx* fx = fx_of(f);
    base = 0.03;
    if (abs(n.y) > 0.9) return 0;
    float3 up = normalize(float3(0, 1, 0) - n * n.y), right = cross(up, n);
    Room r;
    r.dir = float3(-dot(to_eye, right), -dot(to_eye, up), max(dot(to_eye, n), 0.04));
    r.gx = float2(dot(see.dx, right), dot(see.dx, up));
    r.gy = float2(dot(see.dy, right), dot(see.dy, up));
    r.away = max(see.away, 0.3);
    r.tv = 0;
    r.spill = 0;
    bool shop = (m.model & 2048) != 0, near = !far && (it.flags & 2) != 0;
    uint seed = it.seed, key, bay, storey = 0, state = 0, trade = 0, h;
    float2 pane = far ? uv : float2(uv.x, 1 - uv.y), size = see.unit;
    float3 stretch = float3(length(float3(it.transform[0], it.transform[4], it.transform[8])), length(float3(it.transform[1], it.transform[5], it.transform[9])), 1);
    Sum s = { 0, 0, 1, 0 };
    // Glass in the old sashes is never quite flat, and no two hang alike.
    uint sash = hash(seed + (pane.x > 0.5 ? 1 : 0) + uint(int(floor(place.y * 0.7))) * 7);
    float wave = shop ? 0.35 : 1, hold = saturate(1.5 - length(see.dx) / 0.15);
    normal = normalize(n + wave * (right * ((share_of(sash, 0) - 0.5) * 0.012 + (blobs(place.xz * 2.1 + place.y * 1.7) - 0.5) * 0.02 * hold) + up * ((share_of(sash, 8) - 0.5) * 0.010 + (blobs(place.zx * 1.7 + place.y * 2.6) - 0.5) * 0.016 * hold)));
    if (m.params[3] == 180) {
        // Trams; the same glass on a stop's shelter has nothing behind it.
        if ((uint64_t)it < (uint64_t)(f.instances + f.static_count)) return 0;
        r.at = float3(local.z + local.x + 100, max(local.y - 0.05, 0.05), 0);
        r.size = float3(200, 2.45, 2.3);
        tram_in(f, s, r, seed);
        emission = 55 * dusk(f);
        base = s.day + s.lamp * dusk(f);
        return 0;
    }
    if (fx.win_walls == 0 || fx.win_cards == 0) return 0;
    if (shop) {
        if (near || far) { key = far ? see.bits >> 4 & 0xfff : seed >> 18 & 0xfff; bay = far ? storey_bay & 63 : seed >> 12 & 63; }
        else { key = hash(seed) & 0xfff; bay = 0; }
        h = dice(key, bay, 300);
        trade = far ? min(far_trade(key, bay, (see.bits & 1) != 0), 15) : near ? seed >> 8 & 15 : h >> 24 & 15;
        r.size = float3(5.2, 3.7, 6 + 2 * share_of(h, 4));
        r.at = far ? float3(2.6 + (pane.x - 0.5) * 0.66 * see.unit.x, 0.3 + pane.y * 2.7, 0) : near && it.seed >> 30 == 1 ? float3(2.6 + local.x * stretch.x, max(local.y * stretch.y, 0.01), 0) : float3(2.6 + (pane.x - 0.5) * size.x, 0.01 + pane.y * size.y, 0);
        state = shop_state(f, h, trade);
        r.lit = state == 2;
        r.spill = state == 1 ? 0.05 : 0;
        r.tint = lerp(lamp_colour(f, h >> 5), 1, 0.12);
        emission = state == 0 ? 0 : shop_power(f, h);
    } else if (!far && (it.flags & 32) != 0) {
        // Which hall it is follows from the middle of the window, which is the same all over the pane.
        float3 mid = place - right * (pane.x - 0.5) * size.x - up * (pane.y - 0.5) * size.y;
        float along = dot(mid, right) + 512, wide = 10.4;
        uint floor_ = uint(max(mid.y + 40, 0) / 6.4);
        h = dice(it.seed * 31 + uint(abs(dot(mid, n)) / 6), uint(max(along, 0) / wide), 500 + floor_);
        r.size = float3(wide, size.y > 3.6 ? 8.4 : 5.2, 9);
        r.at = float3(frac(along / wide) * wide + (pane.x - 0.5) * size.x, 0.5 + pane.y * size.y, 0);
        r.at.xy = clamp(r.at.xy, 0.01, r.size.xy - 0.01);
        // Guards and late guests: a third of the halls until eleven, few after.
        float hour = fx_of(f).hour;
        r.lit = dusk(f) > 0 && share_of(h, 16) < (hour > 23 || hour < 7 ? 0.12 : 0.36);
        r.tint = float3(1, 0.52, 0.20) * 3.4;
        r.lamp = float3(wide * 0.5, r.size.y - 2.6, 4.2);
        emission = r.lit ? 13 : 0;
        hall_in(f, s, r, h, pane, max(size, 0.2));
    } else {
        uint room = 0;
        if (far || near && seed >> 31 != 0) {
            uint many;
            float wide;
            if (far) {
                key = see.bits >> 4 & 0xfff; many = (see.bits >> 2 & 3) + 1; bay = storey_bay & 63; storey = storey_bay >> 8 & 15;
                uint pair = (see.bits & 2) != 0 ? 2 : 1;
                wide = see.unit.x * pair;
                size = see.unit * float2(m.params[0], m.params[1]);
                r.at = float3(((storey_bay >> 6 & 3) + 0.5 + (uv.x - 0.5) * m.params[0]) / pair * wide, m.params[2] * see.unit.y + uv.y * size.y, 0);
                r.size.y = 2.5 + 0.45 * floor(clamp((min(see.unit.y - 0.3, 4.3) - 2.5) / 0.45, 0, 7));
            } else {
                key = seed >> 18 & 0xfff; bay = seed >> 8 & 63; storey = seed >> 14 & 15;
                wide = 2.4 + (seed >> 3 & 31) / 8.0;
                many = uint(clamp(floor(5.4 / wide + 0.5), 1, 3));
                r.at = float3(wide * 0.5 + local.x * stretch.x, local.y * stretch.y, 0);
                r.size.y = 2.5 + 0.45 * (seed & 7);
            }
            uint first = bay + (key >> 3) % many;
            room = first / many;
            r.at.x += first % many * wide;
            r.size.x = many * wide;
        } else {
            // Any other window: a room of its own behind it, repeated where the glass is larger than a room.
            if (near && seed == 0) return 0;
            key = hash(seed) & 0xfff;
            float2 q = float2(2.1 + (pane.x - 0.5) * size.x, 0.9 + pane.y * size.y);
            float2 at = floor(q / float2(4.2, 3.4));
            storey = uint(int(at.y)) & 15; room = uint(int(at.x)) & 63; bay = room;
            r.at = float3(q - at * float2(4.2, 3.4), 0);
            r.size.xy = float2(4.2, 3.4);
        }
        Home home = home_of(f, key, storey, room);
        h = home.room;
        r.size.z = 4.2 + 1.4 * share_of(h, 4);
        r.lit = home.lit;
        r.tint = lamp_colour(f, home.flat >> 4);
        if (home.tv && (h >> 16 & 15) == 7) {
            float t = f.seconds * 1.3 + share_of(h, 3) * 50;
            r.tv = 0.55 + 0.45 * blobs(float2(t, h & 255));
        }
        emission = r.lit || r.tv > 0 ? home_power(f, h) : 0;
        r.at.y = clamp(r.at.y, 0.01, r.size.y - 0.01);
        // The lamp hangs at 1.9 m or higher.
        r.lamp = float3(r.size.x * 0.5, max(r.size.y - 1.4, 1.75) + 0.35, r.size.z * 0.48);
        curtain(f, s, r, home.flat, dice(key, bay, 400 + storey), pane, max(size, 0.2));
        home_in(f, s, r, h, r.lit && share_of(h, 8) < 0.35, storey);
    }
    // Red paper and velvet under a warm bulb lean to orange; as bright as this they would turn pink.
    if (r.lit) {
        s.lamp.g = max(s.lamp.g, s.lamp.r * 0.17);
        s.lamp.b = min(s.lamp.b, s.lamp.g * lerp(0.35, 1.2, smoothstep(0.2, 0.55, s.lamp.g / max(s.lamp.r, 1e-4))));
    }
    if (shop) {
        r.at.xy = clamp(r.at.xy, 0.01, r.size.xy - 0.01);
        r.lamp = float3(r.size.x * 0.5, r.size.y - 1.05, r.size.z * 0.46);
        if (state == 0 && (h >> 28 & 1) != 0) grille(s, r);
        shop_in(f, s, r, h, trade, state);
    }
    // The light pass knows what falls on the glass, this only a guess of it: it keeps both parts in balance.
    float high = saturate((f.sun_dir.y + 0.08) / 0.5), sky = 2 + 3000 * high * high;
    base = saturate((s.day * sky + s.lamp * emission) / (sky + emission) + 0.006);
    return s.deep / r.dir.z;
}
// What a ray sees of the same rooms: the mean light of a lit window.
float3 window_glow(FrameData* f, uint bits, float2 uv, bool shop) {
    uint key = bits >> 4 & 0xfff, many = (bits >> 2 & 3) + 1, bay = uint(int(floor(uv.x))) / ((bits & 2) != 0 ? 2 : 1) & 63;
    if (shop) {
        uint h = dice(key, bay, 300), trade = far_trade(key, bay, (bits & 1) != 0), state = trade > 15 ? 0 : shop_state(f, h, trade);
        return state == 0 ? 0 : shop_power(f, h) * lerp(lamp_colour(f, h >> 5), 1, 0.12) * (state == 2 ? 0.16 : 0.07);
    }
    uint storey = uint(int(floor(uv.y))) & 15;
    Home h = home_of(f, key, storey, (bay + (key >> 3) % many) / many);
    return h.lit ? home_power(f, h.room) * lamp_colour(f, h.flat >> 4) * 0.13 : 0;
}
