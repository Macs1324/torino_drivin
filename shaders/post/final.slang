// The last passes: tone map through a table, dither, the debug views and the UI.
#include "gt7.slang"
#include "../light/rays.slang"
#include "local_grid.slang"
//# pipe tone_table compute=tone_table
//# pipe final compute=final
//# pipe final_room compute=final_room subgroup=32
//# pipe debug compute=debug
//# pipe ui vert=ui_vert frag=ui_frag color=RGBA8 blend=PREMULTIPLIED

static const float3x3 TO_2020 = { 0.6274039, 0.3292830, 0.0433131, 0.0690973, 0.9195404, 0.0113623, 0.0163914, 0.0880133, 0.8955953 };
static const float3x3 TO_709 = { 1.6604910, -0.5876411, -0.0728499, -0.1245505, 1.1328999, -0.0083494, -0.0181508, -0.1005789, 1.1187297 };
static const float TONE_SIZE = 48, TONE_LOW = -9, TONE_SPAN = 16;

float3 srgb(float3 c) { return select(c <= 0.0031308, c * 12.92, 1.055 * pow(max(c, 0), 1 / 2.4) - 0.055); }

[shader("compute")] [numthreads(4, 4, 4)]
void tone_table(uint3 id: SV_DispatchThreadID) {
    float3 c = exp2(id / (TONE_SIZE - 1) * TONE_SPAN + TONE_LOW) - exp2(TONE_LOW);
    // Film and good cameras see a clear sky blue; the bare numbers of sRGB show it violet.
    c.g += 0.10 * max(c.b - c.g, 0);
    c = saturate(mul(TO_709, gt7(mul(TO_2020, c))));
    // The look: a touch of warmth in the lights and blue in the shadows.
    float l = luma(c);
    c = max(lerp(l, c, 1.12), 0);
    c *= lerp(float3(0.975, 1.0, 1.035), float3(1.02, 1.0, 0.975), smoothstep(0.03, 0.5, l));
    // A colour too bright for the screen keeps its hue: cut off channel by channel, a blue sky turns cyan.
    float top = max(c.r, max(c.g, c.b));
    if (top > 0.88) c *= (0.88 + 0.115 * (1 - exp((0.88 - top) / 0.115))) / top;
    // Film's shoulders and feet: a little more contrast about the middle grey, on display values.
    c = srgb(saturate(c));
    c = lerp(c, c * c * (3 - 2 * c), 0.22);
    rw3d[IMG_TONE][id] = float4(c, 1);
}
// The eye and a camera both take some of the orange out of street lamps: daylight white by day, some 3,300 K once they burn.
// So old lanterns are golden, new ones white and the last of the day is blue.
// It follows the light of the sky: at 60 lux and more the dusk is still the white, under one lux the lamps are.
float lamp_white(FrameData* f) { return saturate((7.2 - log2(max(f.sky.shade, 0.1))) / 6) * saturate((-0.02 - f.sun_dir.y) * 20); }
// In the last hour of sun it is set for the day, so that even the shade is warm. The sky (`solid` 0) keeps most of its blue: under the
// full measure it turned to a yellow green.
// Under a roof the light of the place itself decides, by day as by night: a sheet is white in a room of lamps too.
float3 white(FrameData* f, float solid) {
    float3 street = lerp(1, float3(0.73, 1.01, 1.60), 0.78 * lamp_white(f)) * lerp(1, float3(1.11, 0.995, 0.80), golden(f) * lerp(0.3, 1, solid));
    return lerp(street, f.exposure.white.rgb, saturate(f.exposure.white.w));
}
float3 tone(float3 c) {
    float3 t = saturate((log2(max(c, 0) + exp2(TONE_LOW)) - TONE_LOW) / TONE_SPAN);
    return tex3d[IMG_TONE].SampleLevel(samplers[CLAMP], (t * (TONE_SIZE - 1) + 0.5) / TONE_SIZE, 0).rgb;
}

// The looks of the photo mode, on display values. Order as `render.Look.grade`.
struct Grade { float3 gain; float contrast; float3 lights; float sat; float3 darks; float lift; };
static const Grade GRADES[8] = {
    { 1, 0, 1, 1, 0, 0 },
    { float3(0.97, 1.00, 1.07), -0.10, float3(1.03, 1.00, 0.95), 0.92, float3(-0.004, 0.002, 0.012), 0.025 },
    { float3(1.12, 1.00, 0.80), 0.15, float3(1.03, 1.00, 0.93), 1.08, float3(0.012, 0.002, -0.004), 0 },
    { float3(0.96, 1.00, 1.04), 0.12, float3(1.00, 1.00, 1.01), 0.74, float3(-0.004, 0.000, 0.006), 0 },
    { float3(0.98, 1.00, 1.03), -0.28, float3(1.00, 1.00, 1.00), 0.78, float3(0.000, 0.004, 0.008), 0.07 },
    { float3(0.80, 0.97, 1.26), 0.10, float3(1.07, 1.00, 0.88), 0.96, float3(-0.006, 0.000, 0.016), 0 },
    { float3(0.93, 1.00, 1.10), 0.30, float3(1.03, 1.00, 0.96), 0.90, float3(-0.008, 0.004, 0.012), 0 },
    { float3(1.30, 1.00, 0.62), 0.28, float3(1.00, 1.00, 1.00), 0.00, float3(0.000, 0.000, 0.000), 0.01 },
};
// Shade under a blue sky: the eye takes grey stone there for grey, a camera shows it as slate. `solid` is 0 for sky, water and
// the far hills, which stay blue, and what is blue or green by itself keeps its colour too. In the last hour of sun paving lies under the
// open sky and stays cool, while walls look at the lit fronts across: `level` is 1 for what lies flat. `base` is what the thing is made of:
// red cobbles come back red, not grey.
float3 grey_shade(FrameData* f, float3 c, float solid, float level, float3 base) {
    float blue = (c.b - c.r) / max(c.b, 1e-5), l = luma(c), gold = golden(f);
    float cool = smoothstep(0, 0.2, blue) * smoothstep(0.7, 0.45, blue) * smoothstep(2.6, 1.0, l) * smoothstep(-0.06, 0.06, f.sun_dir.y) * solid;
    // What lies behind glass is not what sends the light: a blue that no light could draw from this red is a reflection.
    float drawn = (c.b * max(base.r, 0.01)) / max(c.r * max(base.b, 0.01), 1e-6);
    float3 own = lerp(1, clamp(base / max(luma(base), 1e-4), 0.3, 2.5), (0.6 - 0.35 * gold) * smoothstep(5, 2.5, drawn));
    c = lerp(c, l * own / luma(own) * lerp(float3(1.0, 1.0, 1.04), lerp(float3(1.20, 1.0, 0.76), float3(0.99, 0.99, 1.06), level), gold), lerp(0.80, lerp(0.8, 0.6, level), gold) * cool);
    c *= lerp(1, float3(1.07, 1.0, 0.88), gold * (1 - level) * solid * smoothstep(0.7, 0.2, l));
    // White paint takes red from the sun and blue from the sky, and green from nothing: beside a grey card it stood there pink.
    float top = max(c.r, max(c.g, c.b)), pale = smoothstep(0.34, 0.16, (top - min(c.r, min(c.g, c.b))) / max(top, 1e-5));
    // Red cobbles under a blue sky turn violet in the same way.
    c.g = lerp(c.g, max(c.g, (c.r + c.b) * 0.485), max(gold, 0.25 * smoothstep(-0.2, -0.05, f.sun_dir.y) + 0.5 * smoothstep(-0.06, 0.06, f.sun_dir.y)) * pale * solid);
    // Between a blue sky and orange lamps grey stone turns pink in the same way. Brick and tiles are red by themselves.
    float dusk = smoothstep(-0.20, -0.12, f.sun_dir.y) * smoothstep(0, -0.05, f.sun_dir.y), dull = smoothstep(0.55, 0.30, 1 - min(base.r, min(base.g, base.b)) / max(max(base.r, max(base.g, base.b)), 1e-4));
    c.g = lerp(c.g, max(c.g, (c.r + c.b) * 0.47), 0.7 * dusk * dull * solid * smoothstep(0.5, 0.8, c.b / max(c.r, 1e-5)));
    return c;
}
// Lamps on yellow plaster multiply to a glowing orange that no eye sees and no wall has: what is orange and bright at once gives some of it
// back. Dark brick, coats and lamps' glass keep theirs.
float3 calm_orange(float3 c) {
    float top = max(c.r, 1e-5), l = luma(c), orange = saturate((c.r - c.b) / top) * smoothstep(0.15, 0.45, (c.g - c.b) / top) * smoothstep(1.02, 1.12, c.r / max(c.g, 1e-5));
    return lerp(c, l, 0.28 * orange * smoothstep(0.06, 0.35, l));
}
// Warm light on skin, the white of a low sun and the look add up to an orange that no face has. In warm light fair skin shows
// about three times as much red as blue, dark skin six times, and a fifth less by day, when nothing around is that warm: what is above that loses colour and keeps its light.
float3 flesh(float3 c, float3 base, float day) {
    float l = luma(c), most = lerp(1, 0.78, day) * lerp(6.0, 3.3, saturate(luma(base) * 5 - 0.4));
    // In full sun a brow keeps its drawing. In a room no sun is on it.
    return max(lerp(l, c, saturate(l * (most - 1) / max(c.r - l - most * (c.b - l), 1e-4))), 0) * lerp(1, 0.7, saturate(day * 2) * (1 - saturate(pc.f.exposure.white.w)) * smoothstep(0.12, 0.6, l));
}
// White things in warm light: the eye knows them for white and sees the light warm, a camera shows a salmon car and an orange wall. `much`: 1 for
// white paint. What a thing is made of stays: a cream car is cream.
float3 white_paint(float3 c, float3 base, float much) {
    // Under a grey sky, and in a room by day, nothing lends it a hint of gold.
    float3 own = base / max(luma(base), 1e-3) * lerp(float3(1.06, 1.0, 0.92), 1, max(smoothstep(0.6, 0.9, fx_of(pc.f).cover), 0.6 * saturate(pc.f.exposure.white.w)));
    // Only what is warmer than the paint itself: behind fog a cream car is paler than its paint, and would come out ochre.
    return lerp(c, luma(c) * own / luma(own), 0.9 * much * smoothstep(1.0, 1.18, c.r * own.b / max(c.b * own.r, 1e-5)));
}
// From exposed light to the display.
float3 shown(FrameData* f, float3 c, float solid = 1) {
    c *= white(f, solid);
    // A low sun through dust is peach and pale gold; sun, haze and the white of the hour together came out as mustard.
    c += golden(f) * max(min(c.r, c.g) - c.b, 0) * lerp(float3(0, -0.055, 0.21), float3(0, -0.035, 0.12), solid);
    // In the dark the eye loses colour, reds first.
    if (f.sun_dir.y < 0.02) c = lerp(c, calm_orange(c), saturate(0.4 - f.sun_dir.y * 8));
    float l = luma(c), dim = saturate((-0.02 - f.sun_dir.y) * 9) * smoothstep(0.4, 0.01, l) * 0.5;
    c = lerp(c, l * float3(0.90, 1.0, 1.18), dim);
    Fx* q = fx_of(f);
    if (q.grade == 0) return tone(c);
    Grade g = GRADES[min(q.grade, 7)];
    float3 o = tone(c * lerp(1, g.gain, q.grade_share));
    float3 p = lerp(o, o * o * (3 - 2 * o), g.contrast);
    l = luma(p);
    p = lerp(l, p, g.sat);
    p = p * lerp(1, g.lights, l) + g.darks * (1 - l) * 2;
    p = g.lift + p * (1 - g.lift);
    return lerp(o, p, q.grade_share);
}

// Contrast-limited sharpening after AMD's RCAS (MIT): four neighbours, never past their range.
// `moves` 0 to 1: a picture in motion has few samples at its edges, and they run in steps and dots. There the edge is first smoothed along
// its own direction, which leaves it as sharp across as it was, and what is young is not sharpened at all. `line` 0 to 1: so is a wire before the sky.
// `about`: the least and the most luminance of the four.
float3 sharpen(Texture2D<float4> t, uint2 p, uint2 size, float scale, float amount, float moves, float line, out float2 about) {
    int2 e = int2(size) - 1, o = int2(p);
    float4 own = t[p];
    float3 m = own.rgb * scale, a = t[int2(o.x, max(o.y - 1, 0))].rgb * scale, b = t[int2(max(o.x - 1, 0), o.y)].rgb * scale;
    float3 c = t[int2(min(o.x + 1, e.x), o.y)].rgb * scale, d = t[int2(o.x, min(o.y + 1, e.y))].rgb * scale;
    // In a display-like range, so that a lamp does not ring.
    m /= 1 + m; a /= 1 + a; b /= 1 + b; c /= 1 + c; d /= 1 + d;
    float3 lo = min(min(a, b), min(c, d)), hi = max(max(a, b), max(c, d));
    about = float2(luma(lo / max(1 - lo, 1e-3)), luma(hi / max(1 - hi, 1e-3)));
    amount *= lerp(1, smoothstep(4, 16, age_of(own.a)), moves);
    moves = max(moves, line);
    if (moves > 0) {
        if (luma(max(hi, m) - min(lo, m)) > 0.03) {
            float3 k0 = t[clamp(o + int2(-1, -1), 0, e)].rgb * scale, k1 = t[clamp(o + int2(1, -1), 0, e)].rgb * scale;
            float3 k2 = t[clamp(o + int2(-1, 1), 0, e)].rgb * scale, k3 = t[clamp(o + int2(1, 1), 0, e)].rgb * scale;
            k0 /= 1 + k0; k1 /= 1 + k1; k2 /= 1 + k2; k3 /= 1 + k3;
            float n = luma(a), w = luma(b), i = luma(m), f = luma(c), s = luma(d), nw = luma(k0), ne = luma(k1), sw = luma(k2), se = luma(k3);
            // How much changes along each of four directions, a pixel's step in each.
            float4 change = float4(abs(w - i) + abs(i - f) + (abs(nw - n) + abs(n - ne) + abs(sw - s) + abs(s - se)) * 0.5, abs(n - i) + abs(i - s) + (abs(nw - w) + abs(w - sw) + abs(ne - f) + abs(f - se)) * 0.5,
                                   (abs(nw - i) + abs(i - se) + abs(w - s) + abs(n - f)) * 0.7071, (abs(ne - i) + abs(i - sw) + abs(n - w) + abs(f - s)) * 0.7071);
            bool4 pick = change <= min(min(change.x, change.y), min(change.z, change.w));
            float3 mean = pick.x ? b + c : pick.y ? a + d : pick.z ? k0 + k3 : k1 + k2;
            float cross = pick.x ? change.y : pick.y ? change.x : pick.z ? change.w : change.z, own_way = pick.x ? change.x : pick.y ? change.y : pick.z ? change.z : change.w;
            m = lerp(m, mean * 0.5, 0.65 * moves * smoothstep(0.9, 0.5, own_way / max(cross, 1e-4)));
        }
    }
    float3 k = max(-lo / max(4 * hi, 1e-4), (1 - hi) / min(4 * lo - 4, -1e-4));
    float lobe = clamp(max(k.r, max(k.g, k.b)), -0.1875, 0) * amount;
    float3 r = saturate((m + lobe * (a + b + c + d)) / (1 + 4 * lobe));
    return r / max(1 - r, 1e-3);
}

// Drops on the glass before the eye, a hand's breadth away and so far out of focus: soft discs that hold a blurred, turned picture.
// Gives the shift of the picture in heights; `clear` is how much of the pixel a drop covers.
float2 lens_drops(float2 uv, float aspect, float t, float rain, out float clear) {
    float2 shift = 0;
    clear = 0;
    for (uint layer = 0; layer < 2; layer++) {
        float cells = layer == 0 ? 19 : 34;
        float2 p = float2(uv.x * aspect, uv.y) * cells;
        bool runs = layer == 0;
        // Some run down in stops.
        if (runs) { p.y *= 0.6; uint col = hash(uint(int(floor(p.x))) + 91); float k = t * (0.05 + 0.10 * (col & 255) / 255.0) + (col >> 8 & 255); p.y -= floor(k) * 0.6 + smoothstep(0.55, 1, frac(k)) * 0.6; }
        float2 b = floor(p), o = frac(p) - 0.5;
        uint h = hash(uint(int(b.x)) * 7919 ^ hash(uint(int(b.y)) + layer * 131));
        if ((h & 255) / 255.0 > rain * (runs ? 0.16 : 0.24)) continue;
        // Each lives for a while, then another falls elsewhere.
        float age = frac(t * 0.13 + (h >> 8 & 255) / 255.0), size = (0.14 + 0.20 * (h >> 16 & 255) / 255.0) * smoothstep(0, 0.05, age);
        o -= (float2(h >> 24 & 15, h >> 28) / 15 - 0.5) * 0.3;
        if (runs) o.y *= 1.3;
        float r = length(o) / max(size, 1e-3), k = smoothstep(1, 0.25, r) * smoothstep(1, 0.6, age);
        if (k > clear) { shift = -o / cells * 2.6; clear = k; }
    }
    return shift;
}

// Stops to add for a place whose neighbourhood has the exposed luminance 2^`base`.
float local_stops(FrameData* f, float base, float open) {
    // At night the dark beside a lit square is lifted further, or the eye that is set for the lamps sees nothing in it.
    float night = saturate((-0.02 - f.sun_dir.y) * 8);
    float up = min(max(-1.4 - base, 0) * lerp(0.42, lerp(0.44, 0.36, open), night), lerp(1.2, lerp(1.6, 1.4, open), night));
    // From a room the street behind the window keeps its drawing. A street by night lives by its pools of light: there little is held back.
    float roof = saturate(f.exposure.white.w) * (f.light.room == 0 ? 1 - night : 1), down = min(max(base - lerp(0.1, -0.3, roof), 0) * lerp(lerp(0.8, 0.5, night), 0.9, roof), 5);
    return up - down;
}
// Read at the pixel's own brightness, so that a wall beside the sky takes the mean of the wall and the sky that of the sky.
float local_base(FrameData* f, float2 uv, float l) {
    float2 a = tex3d[FX_LOCAL].SampleLevel(samplers[CLAMP], float3(uv * f.out_size / (LOCAL_TILE * float2(local_size(f))), local_at(l)), 0).rg;
    return a.y > 1e-4 ? clamp(a.x / a.y, l - 2.5, l + 1.5) : l;
}

// How much of what lies about a place is sky, smoothly from what `taa_near` counted. One point alone jumps with the jitter: rims of
// roofs and wires took now the white of the sky and now that of the wall, and stood in steps and dots.
float sky_about(FrameData* f, float2 uv) {
    // The picture may fill only a part of its texture.
    float2 room;
    tex2d[IMG_NEAR].GetDimensions(room.x, room.y);
    return tex2d[IMG_NEAR].SampleLevel(samplers[CLAMP], clamp(uv * f.size + f.jitter, 0.5, f.size - 0.5) / room, 0).r;
}

// a.x: the filtered picture, a.y: the falling rain, or 0.
// `ROOM`: seen from a room. Built twice, for out of doors the look along the edges costs a quarter of a millisecond even where it is not taken.
void picture<let ROOM : bool>(uint3 id) {
    FrameData* f = pc.f;
    if (any(id.xy >= f.out_size)) return;
    float2 uv = (id.xy + 0.5) / f.out_size;
    // Metering of this frame applies at once: the picture was lit with the last exposure.
    Fx* fx = fx_of(f);
    // A moving picture was taken from between the points of the last one, again and again, and is the softer for it.
    float speed = length(tex2d[IMG_MOTION][uint2(uv * f.size)].rg * f.out_size);
    float open = sky_about(f, uv);
    float2 ends;
    float3 c = sharpen(tex2d[pc.a.x], id.xy, f.out_size, f.exposure.ratio, fx.sharp * lerp(1.1, 1.4, saturate(speed)), saturate(speed * 2), saturate(open * 3 - 1.5), ends);
    if (fx.wet_lens > 0.02) {
        float drop;
        float2 shift = lens_drops(uv, float(f.out_size.x) / f.out_size.y, f.seconds, fx.wet_lens, drop);
        if (drop > 0) c = lerp(c, tex2d[IMG_BLOOM].SampleLevel(samplers[CLAMP], uv + shift * float2(float(f.out_size.y) / f.out_size.x, 1), 1).rgb * f.exposure.ratio, drop * 0.8);
    }
    if (pc.a.y != 0) {
        float2 room;
        tex2d[pc.a.y].GetDimensions(room.x, room.y);
        float4 r = tex2d[pc.a.y].SampleLevel(samplers[CLAMP], min(uv * f.size, f.size - 0.5) / room, 0);
        c = c * (1 - r.a) + r.rgb * f.exposure.ratio;
    }
    uint2 at = min(uint2(uv * f.size + f.jitter), f.size - 1);
    // A pixel on an edge is a mix of its two sides and belongs to neither: looked up by its own brightness it came out lighter or darker
    // than both, a line along every shadow. So the darkest and the brightest about it are looked up, and it lies between them as before.
    float d = tex2d[IMG_DEPTH][at].r, y = max(luma(c), 1e-4);
    ends = float2(min(max(ends.x, 1e-4), y), max(ends.y, y));
    // Only from a room: out of doors the stops differ too little for a line to show.
    bool edge = ROOM && ends.y > 1.25 * ends.x;
    if (edge) for (uint i = 0; i < 4; i++) {
        static const int2 ABOUT[4] = { int2(2, 1), int2(-1, 2), int2(-2, -1), int2(1, -2) };
        float n = max(luma(tex2d[pc.a.x][uint2(clamp(int2(id.xy) + ABOUT[i], 0, int2(f.out_size) - 1))].rgb) * f.exposure.ratio, 1e-4);
        ends = float2(min(ends.x, n), max(ends.y, n));
    }
    else ends = y;
    float2 l = log2(ends), bases = local_base(f, uv, l.x);
    if (edge) bases.y = local_base(f, uv, l.y);
    // Along a roof before the sky a pixel mixes both, and more so where the lens blurs them: the neighbourhood of either would draw a dark and
    // a pale line along it. There it is held near its own brightness, which leaves it between the two.
    float rim = smoothstep(0, 0.12, open) * smoothstep(1, 0.88, open);
    bases = clamp(bases, l - lerp(2.5, 0.5, rim * smoothstep(-0.3, 0.4, l)), l + lerp(1.5, 0.3, rim));
    // A cloud has no edge that its neighbourhood could end at: half of what holds it back is its own brightness, or its rim would shine.
    bases = lerp(bases, min(bases, l), 0.6 * saturate(open * 2 - 1));
    float share = edge ? (y - ends.x) / (ends.y - ends.x) : 0, base = lerp(bases.x, bases.y, share), gain = exp2(local_stops(f, bases.x, open));
    c *= edge ? lerp(ends.x * gain, ends.y * exp2(local_stops(f, bases.y, open)), share) / y : gain;
    // What is far brighter than the room is out in the street, and lies in the light of the street.
    if (f.exposure.white.w > 0) c *= lerp(1, 1 / max(f.exposure.white.rgb, 0.3), 0.75 * f.exposure.white.w * smoothstep(0.8, 2.5, base) * saturate(f.sun_dir.y * 8));
    // The glow lies over the picture in the lens: it follows no neighbourhood.
    c = lerp(c, tex2d[IMG_BLOOM].SampleLevel(samplers[CLAMP], uv, 0).rgb * f.exposure.ratio, (0.035 + 0.025 * saturate(-0.4 - f.sun_dir.y * 8)) * fx.lens);
    float2 q = (uv - 0.5) * float2(f.out_size) / f.out_size.y;
    c *= 1 - 0.075 * saturate(dot(q, q) * 1.05);
    // What a pane mirrors has nothing of the colour of what stands behind it.
    float pane = saturate(tex2d[IMG_LIT][at].a - 1), solid = saturate(1 - 2 * open), level = 0;
    bool skin = false, hair = false;
    float paint = 0;
    float3 made = 1;
    if (d != 0) {
        Surface s = unpack(at);
        solid *= s.model == 5 ? 0.5 * golden(f) : saturate(1.5 - f.near / d / 300);
        made = s.base;
        skin = s.model == 7;
        hair = s.model == 8;
// Paint of cars wholly, by day the plaster, marble and cloth of a room in part.
        float dull = 1 - min(made.r, min(made.g, made.b)) / max(max(made.r, max(made.g, made.b)), 1e-4);
        // By night the street around it is as warm: a car with no colour of the lamps shone olive in it.
        if (s.model == 1) paint = lerp(0.35, 1, saturate(f.sun_dir.y * 8 + 0.5)) * (1 - 0.3 * golden(f)) * smoothstep(0.3, 0.55, luma(made)) * smoothstep(0.5, 0.3, dull);
        else if (!skin && s.model != 5 && s.metal < 0.5) paint = 0.9 * saturate(f.exposure.white.w) * saturate(f.sun_dir.y * 8) * smoothstep(0.25, 0.5, luma(made)) * smoothstep(0.32, 0.16, dull);
        level = smoothstep(0.5, 0.9, s.normal.y);
        // Nor has silvered glass a colour of its own: all of it is what stands before it.
        if (s.metal > 0.5 && s.rough < 0.06) pane = 1;
    }
    // By night nothing of it applies.
    if (f.sun_dir.y > -0.2) c = lerp(grey_shade(f, c, solid, level, made), c, pane);
    if (skin && pane < 0.5) { float3 w = max(white(f, solid), 1e-3); c = flesh(c * w, made, saturate(f.sun_dir.y * 5 - 0.5)) / w; }
    // Beside a lawn or a yellow wall brown and grey hair took a cast of olive.
    if (hair && pane < 0.5) { c.b = lerp(c.b, max(c.b, c.g * 0.62), saturate(f.sun_dir.y * 8)); c.g = lerp(c.g, min(c.g, 0.51 * (c.r + c.b)), saturate(f.sun_dir.y * 8)); }
    paint *= 1 - pane;
    if (paint > 0) { float3 w = max(white(f, solid), 1e-3); c = white_paint(c * w, made, paint) / w; }
    float3 o = shown(f, c, solid);
    // Between the gold about a low sun and the blue farther off no sky turns green.
    o.g = lerp(o.g, min(o.g, max(o.r, o.b)), open);
    // Triangular noise of one step hides the bands of 8 bits: the sum of two halves of one number.
    uint h = hash(id.x + hash(id.y + f.frame * 7919)), h2 = hash(h);
    float g = (h2 & 0xffff) / 65535.0 - 0.5, n = ((h & 0xffff) + (h >> 16)) / 65535.0 - 1;
    o += (g * f.grain * 0.028 * (1 - luma(o)) * smoothstep(0, 0.08, luma(o)) + n / 255);
    rw2d[IMG_FINAL][id.xy] = float4(saturate(o), 1);
}

[shader("compute")] [numthreads(8, 8, 1)]
void final(uint3 id: SV_DispatchThreadID) { picture<false>(id); }
[shader("compute")] [numthreads(8, 8, 1)]
void final_room(uint3 id: SV_DispatchThreadID) { picture<true>(id); }

float3 heat(float x) { return saturate(float3(1.5 - abs(4 * x - 3), 1.5 - abs(4 * x - 2), 1.5 - abs(4 * x - 1))); }

[shader("compute")] [numthreads(8, 8, 1)]
void debug(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= f.out_size)) return;
    float2 uv = (id.xy + 0.5) / f.out_size;
    uint2 p = uint2(uv * f.size);
    uint what = f.debug_view, vis = tex_u[IMG_VIS][p];
    float d = tex2d[IMG_DEPTH][p].r;
    Surface s = unpack(p);
    float3 at = rel_at(f, uv, max(d, 1e-7)), c = 0;
    bool hit = vis != 0xffffffff;
    if (what == DBG_DEPTH) c = hit ? exp(-dot(at, f.ahead) / 60) : 0;
    if (what == DBG_NORMAL && hit) c = s.normal * 0.5 + 0.5;
    if (what == DBG_ALBEDO && hit) c = srgb(s.base);
    if (what == DBG_ROUGH && hit) c = s.rough;
    if (what == DBG_METAL && hit) c = float3(s.metal, s.coat, s.model / 4.0);
    if (what == DBG_AO) c = hit ? tex2d[IMG_AO][p].r : 1;
    if (what == DBG_MOTION) c = float3(saturate(abs(tex2d[IMG_MOTION][p].rg) * f.out_size / 32), 0);
    if (hit && what >= DBG_MESHLET && what <= DBG_LATE) {
        Visible v = f.visible[vis >> 6];
        uint region = 0;
        while (region < 3 && (vis >> 6) >= region_base(region + 1)) region++;
        GpuMesh* m = f.meshes + f.instances[v.instance].mesh;
        uint level = 0;
        for (uint l = 1; l < 4; l++) if ((m.meshlet_count[l / 2] >> (l % 2 * 16) & 0xffff) != 0 && (v.meshlet & MESHLET_MASK) >= m.first_meshlet[l]) level = l;
        float light = 0.4 + 0.6 * saturate(dot(s.normal, normalize(-at)));
        if (what == DBG_MESHLET) c = hash_colour(v.meshlet & MESHLET_MASK) * (0.8 + 0.2 * hash_colour(vis & 63).r);
        // What moves has one colour: its number changes as people come and go.
        if (what == DBG_INSTANCE) c = (v.instance < f.static_count ? hash_colour(v.instance + 7) : float3(0.5, 0.5, 0.5)) * light;
        if (what == DBG_LOD) c = heat(level / 3.0) * light;
        // Red: drawn only by phase 2.
        if (what == DBG_LATE) c = ((vis >> 6) - region_base(region) >= f.cull.first[region] ? float3(1, 0.15, 0.1) : float3(0.4, 0.5, 0.45)) * light;
    }
    if (hit && (what == DBG_CASCADE || what == DBG_SHADOW)) {
        uint k;
        float passing, lit = sun_shadow(f, at, s.normal, p, k, passing);
        c = what == DBG_SHADOW ? float3(lit) : heat(k / 5.0) * (0.3 + 0.7 * lit);
    }
    if (what == DBG_SKY) c = tone(sky_light(skyview_dir(uv, f.sun_dir), f.sun_dir) * f.exposure.now);
    if (what == DBG_CLOUDS) c = hit ? 0 : 1 - clouds(ray_at(f, uv), true).a;
    if (what == DBG_LIT) c = tone(tex2d[IMG_LIT][p].rgb);
    if (what == DBG_PYRAMID) { uint k = 4; c = hit ? pow(rw_r[IMG_PYRAMID + k][p >> (k + 1)] / f.near, 0.3) : 0; }
    if (what == DBG_AERIAL) { float4 a = tex3d[IMG_AERIAL].SampleLevel(samplers[CLAMP], float3(uv, 0.7), 0); c = uv.x < 0.5 ? tone(a.rgb * f.exposure.now) : float3(a.a); }
    if (what == DBG_EXPOSURE) {
        // The meter's range in colours: 1 stop a band.
        float ev = log2(max(luma(tex2d[IMG_LIT][p].rgb) / f.exposure.now, 1e-6) / 0.125);
        c = heat(saturate(floor(ev) / 18)) * (0.7 + 0.3 * frac(ev));
    }
    if (what == DBG_BLOOM) c = tone(tex2d[IMG_BLOOM].SampleLevel(samplers[CLAMP], uv, 0).rgb);
    if (what == DBG_EMISSION && hit) c = log2(1 + s.emission) / 20;
    if (what == DBG_GI && hit) c = srgb(saturate(around_at(f, p, at, s.normal).light * PI / max(f.sky.shade, 1))); // 1 = open ground under the sky
    if (what == DBG_MIRROR && hit) { float3 m = around_at(f, p, at, s.normal).mirror; c = m.r < 0 ? float3(0.2, 0, 0.1) : srgb(saturate(m * f.exposure.now)); }
    if (what == DBG_TRUTH) {
        // What rays see from the eye; red where they meet the back of a face.
        float3 ray = ray_at(f, uv);
        Hit h = shoot(f, f.eye, ray, 1500, MASK_ALL, RAY_FLAG_NONE);
        Stuff q = stuff_at(f, h, 0.1);
        c = h.found ? srgb(q.base) * (0.4 + 0.6 * dot(h.normal, -ray)) * (h.back ? float3(3, 0.2, 0.2) : 1) : float3(0.4, 0.6, 0.9);
    }
    if (what == DBG_LAMPS && hit) c = around_at(f, p, at, s.normal).lamps;
    rw2d[IMG_FINAL][id.xy] = float4(saturate(c), 1);
}

// ---- UI ----
struct UiVertex { float x, y, u, v; uint rgba; uint image; };
struct UiOut { float4 pos: SV_Position; float2 uv: UV; float4 colour: COLOR; nointerpolation uint image: IMAGE; };

// pass: the vertices. a.x mode, a.y the blurred picture.
[shader("vertex")]
UiOut ui_vert(uint i: SV_VulkanVertexID) {
    UiVertex v = ((UiVertex*)pc.pass)[i];
    UiOut o;
    o.pos = float4(float2(v.x, v.y) / pc.f.out_size * 2 - 1, 0, 1);
    o.uv = float2(v.u, v.v);
    o.colour = float4(rgb8(v.rgba), (v.rgba >> 24) / 255.0);
    o.image = v.image;
    return o;
}
[shader("fragment")]
float4 ui_frag(UiOut i): SV_Target {
    float4 c = i.colour;
    if (pc.a.x == 2) {
        // Glass panels: the picture behind, blurred, then tinted.
        float2 uv = i.pos.xy / pc.f.out_size;
        // 24 pixels at 1440 lines: a spiral of taps in the quarter picture.
        float3 b = 0;
        float sum = 0, wide = pc.f.out_size.y / 1440.0;
        for (uint k = 0; k < 20; k++) {
            float r = sqrt((k + 0.5) / 20), a = k * 2.399963, w = exp(-1.6 * r * r);
            b += shown(pc.f, tex2d[IMG_BLOOM].SampleLevel(samplers[CLAMP], uv + float2(cos(a), sin(a)) * r * 38 * wide / pc.f.out_size, 1.6).rgb * pc.f.exposure.ratio) * w;
            sum += w;
        }
        b /= sum;
        return float4(lerp(b, c.rgb, c.a), 1) * saturate(i.uv.x);
    }
    if (i.image != 0) {
        Texture2D<float4> t = tex2d[NonUniformResourceIndex(i.image)];
        if (pc.a.x == 1) {
            // Distance fields as docs/formats-front.md has them: 8 texels of range.
            float2 size;
            t.GetDimensions(size.x, size.y);
            float range = max(8 / max(length(fwidth(i.uv) * size) * 0.7071, 1e-4), 1);
            c.a *= saturate((t.SampleLevel(samplers[CLAMP], i.uv, 0).r - 0.502) * range + 0.5);
        } else c *= t.Sample(samplers[CLAMP], i.uv);
    }
    return float4(c.rgb * c.a, c.a);
}
