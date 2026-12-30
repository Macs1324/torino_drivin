// Clouds as a picture of the whole dome, drawn a few rows a frame, and their shadow on the ground.
// Two finished pictures half a second apart are cross-faded while the third grows.
#include "air.slang"
//# pipe cloud_noise compute=cloud_noise
//# pipe specks compute=specks
//# pipe cloud_dome compute=cloud_dome subgroup=16
//# pipe cloud_shadow_map compute=cloud_shadow_map

float3 cell_point(int3 c, int n) {
    c = ((c % n) + n) % n;
    uint h = hash(uint(c.x) + 131u * uint(c.y) + 17161u * uint(c.z) + 7u * uint(n));
    return float3(h & 1023, h >> 10 & 1023, h >> 20 & 1023) / 1023;
}
float worley(float3 p, int n) {
    p *= n;
    int3 b = int3(floor(p));
    float best = 1;
    for (int z = -1; z < 2; z++) for (int y = -1; y < 2; y++) for (int x = -1; x < 2; x++) {
        float3 d = float3(b + int3(x, y, z)) + cell_point(b + int3(x, y, z), n) - p;
        best = min(best, dot(d, d));
    }
    return 1 - sqrt(best);
}
float perlin(float3 p, int n) {
    p *= n;
    int3 b = int3(floor(p));
    float3 t = p - b, u = t * t * t * (t * (t * 6 - 15) + 10);
    float r = 0;
    for (uint k = 0; k < 8; k++) {
        int3 o = int3(k & 1, k >> 1 & 1, k >> 2);
        float3 g = cell_point(b + o, n) * 2 - 1, w = lerp(1 - u, u, float3(o));
        r += dot(g, t - o) * w.x * w.y * w.z;
    }
    return r;
}

// r: billows, g: fine cells, b: broad patches, a: wisps. Tiles in all directions.
[shader("compute")] [numthreads(4, 4, 4)]
void cloud_noise(uint3 id: SV_DispatchThreadID) {
    float3 p = (id + 0.5) / 128;
    float soft = 0, amp = 0.6;
    for (int i = 0, n = 4; i < 5; i++, n *= 2) { soft += perlin(p, n) * amp; amp *= 0.55; }
    float w0 = worley(p, 4), w1 = worley(p, 8), w2 = worley(p, 16), w3 = worley(p, 32);
    float cells = w0 * 0.625 + w1 * 0.25 + w2 * 0.125;
    float base = saturate(soft * 0.75 + 0.5);
    float r = saturate((base - (1 - cells)) / max(cells, 0.05) * 0.5 + cells * 0.5);
    float patches = saturate(0.5 + 1.1 * perlin(p, 2) + 0.55 * perlin(p.yzx, 5) + 0.3 * perlin(p.zxy, 11));
    rw3d[FX_NOISE][id] = float4(r, w1 * 0.5 + w2 * 0.3 + w3 * 0.2, patches, saturate(0.5 + soft));
}

// The dice of `blobs` in material/common.slang.
[shader("compute")] [numthreads(8, 8, 1)]
void specks(uint3 id: SV_DispatchThreadID) { rw_r[FX_SPECKS][id.xy] = (hash(id.x * 7919 ^ hash(id.y)) & 0xffff) / 65535.0; }

static const float CLOUD_LOW = 0.95, CLOUD_HIGH = 3.6;  // km, of all clouds
// Fair weather's clouds have their base at 1.35 km; a front's deck hangs lower and is flatter.
float2 cloud_floor(Fx* q) { float k = deck_of(q); return float2(lerp(1.35, 0.95 + 0.15 * (1 - q.storm), k), lerp(3.6, 2.7, k)); }

float4 noise(float3 p) { return tex3d[FX_NOISE].SampleLevel(samplers[WRAP], p, 0); }

// What the clouds are over one place of the ground. Only `heap` changes with the height: the same slice of noise all the way up would
// draw every texel of it as a stripe.
struct Column { float2 span; float cover, tall, deck, heap; };
Column column_at(Fx* q, float3 at) {
    float2 w = at.xz + q.cloud_at.xz / 1000;
    Column c;
    c.deck = deck_of(q);
    c.span = cloud_floor(q);
    // Under a deck hang rolls and rags, some hundred metres deep.
    if (c.deck > 0) c.span.x += (noise(float3(w.x / 5.3, 0.29, w.y / 3.7)).a * 0.7 + noise(float3(w.x / 1.7, 0.83, w.y / 1.25)).a * 0.3 - 0.35) * 0.5 * c.deck;
    float patches = noise(float3(w.x / 38, 0.37, w.y / 38)).b;
    // Fair weather heaps up single clouds in loose herds, large ones with small ones about them: `heap` is how high they stand, in km.
    c.heap = 0;
    if (c.deck < 1) c.heap = (noise(float3(w.x / 9, 0.41 + at.y / 9, w.y / 9)).r * 0.80 + noise(float3(w.x / 3.7 + 0.3, 0.67 + at.y / 3.7, w.y / 3.7)).r * 0.20 + (patches - 0.5) * 0.5 - 0.475 + 0.55 * q.cover) * 3.2;
    // Away from the herds only the peaks of the noise would reach over the ground, a hundred metres wide: balls of cotton on an empty sky.
    c.heap -= 0.45 * (1 - smoothstep(0.42, 0.6, patches));
    // A front makes a deep even deck.
    c.cover = saturate(q.cover * 1.35 - 0.12 + (patches - 0.5) * lerp(1.3, 0.35, c.deck));
    // The deck is thick and thin by turns, which is what gives a grey sky its folds.
    float folds = c.deck > 0 ? noise(float3(w.x / 13, 0.71, w.y / 8.5)).a * 0.65 + noise(float3(w.x / 3.9, 0.13, w.y / 2.9)).a * 0.35 : 0.5;
    c.tall = lerp(0.3 + 0.55 * patches, 0.2 + 1.1 * saturate(folds * 2 - 0.55), c.deck);
    return c;
}
// How far the sun has left the clouds: 0 while it is up, 1 half an hour after sunset. A deck knows no such hour.
float sun_gone(Fx* q) { return smoothstep(-0.03, -0.10, pc.f.sun_dir.y) * (1 - deck_of(q)); }
// Extinction a km at `p` in its column, km from the eye's column with y above the sea.
float density_in(Fx* q, Column c, float3 p, bool fine) {
    float3 w = p + q.cloud_at / 1000;
    float deck = c.deck, h = (p.y - c.span.x) / (c.span.y - c.span.x);
    if (h <= 0 || h >= 1) return 0;
    // Widest at the base, which is flat, for there the damp of the rising air turns to drops.
    float up = p.y - c.span.x, one = 0;
    if (deck < 1 && c.heap > 0) {
        // Balls of rising air on every side, or a heap would be a hill with straight slopes.
        float ball = noise(w / 2.9).r - 0.3, small = noise(w / 1.13 + 0.4).r - 0.3;
        one = saturate((min(c.heap, 0.95) - up * 1.05 + (ball * 0.85 + small * 0.4) * saturate(c.heap * 4) * saturate(0.35 + up * 3)) * 3.2) * smoothstep(0, 0.05, up);
    }
    if (deck <= 0 && one <= 0) return 0;
    float shape = smoothstep(0, 0.09, h) * (1 - smoothstep(c.tall * 0.45, c.tall, h)), least = (1 - c.cover) * 0.82;
    float d = one;
    if (deck > 0) {
        float billow = noise(w / float3(7.5, 6, 7.5)).r * shape;
        d = saturate((billow - least) / max(1 - least, 0.05));
        d = lerp(one, max(d, shape * 0.45 * (0.6 + 0.8 * noise(w / float3(11, 9, 11)).a)), deck);
    }
    if (d <= 0) return 0;
    if (fine) {
        float4 e = noise(w / 1.55 + float3(0, q.cloud_at.y / 3000, 0));
        float4 e2 = noise(w / 0.47 + e.a * 0.2);
        // Round heads above, torn threads below. The noise lies close about its mean: stretched, or every rim would be smooth.
        float2 cell = saturate((float2(e.g, e2.g) - 0.28) * 2.4), bites = lerp(cell, 1 - cell, saturate(up * 8));
        // A small cloud is a rag that the dry air about it is eating.
        float bite = (bites.x * 0.58 + bites.y * 0.42) * lerp(0.52 + 0.2 * (1 - smoothstep(0.15, 0.7, c.heap)), 0.17, deck);
        d = saturate((d - bite) / (1 - bite));
    }
    // Tall water clouds have hard rims.
    float grown = smoothstep(0.1, 0.7, c.heap);
    // Against a dusk sky of nearly their own light hard rims would be cut out of paper.
    float soft = lerp(1, 0.5, sun_gone(q));
    return lerp(smoothstep(0, lerp(0.8, 0.42, grown) / soft, d) * lerp(14, 40, grown) * soft, d * (18 + 26 * q.storm), deck);
}
float cloud_density(Fx* q, float3 p, bool fine) {
    float2 span = cloud_floor(q);
    if (p.y >= span.y || deck_of(q) <= 0 && p.y <= span.x) return 0;
    return density_in(q, column_at(q, p), p, fine);
}

float hg(float g, float c) { return (1 - g * g) / (4 * PI * pow(max(1 + g * g - 2 * g * c, 1e-4), 1.5)); }

// a.x: first row, a.y: 1 when there is no picture before this one, a.z: first column.
[shader("compute")] [numthreads(8, 8, 1)]
void cloud_dome(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    Fx* q = fx_of(f);
    uint2 at = id.xy + uint2(pc.a.z, pc.a.x), size = uint2(2560, 640);
    if (at.y >= size.y) return;
    // Each picture looks through other points; the one before it takes the noise out.
    float jitter = ign(at, q.cloud_turn);
    float2 uv = (at + frac(q.cloud_turn * float2(0.7548777, 0.5698403) + 0.5)) / size;
    float lat = uv.y * uv.y * PI / 2, az = uv.x * 2 * PI;
    float3 d = float3(cos(lat) * cos(az), sin(lat), cos(lat) * sin(az));
    float3 key = f.sun_dir.y < -0.12 ? f.moon_dir : f.sun_dir;
    bool night = f.sun_dir.y < -0.12;
    float eye = 0.24 + max(f.eye.y, 0) / 1000, rr = GROUND + eye;
    float from = to_sphere(rr, d.y, GROUND + CLOUD_LOW), to = to_sphere(rr, d.y, GROUND + CLOUD_HIGH);
    to = min(to, from + 14);
    float3 sum = 0;
    float through = 1, depth = 0, weight = 0, form = 0, gone = sun_gone(q);
    if (from > 0 && from < 90 && q.cover > 0.01) {
        // Long steps through clear air, shorter ones where single heaps stand that such a step could miss: it would draw them as combs; at the first cloud one step back and then short ones.
        // The first picture of a new place is made in a few frames and stands for four seconds: it takes longer steps.
        float dt = clamp((to - from) / (pc.a.y != 0 ? 200 : 110), 0.025, lerp(0.065, 0.11, deck_of(q))) * (level_of(f, 3) == 0 ? 1.7 : level_of(f, 3) == 1 ? 1.3 : 1) * (pc.a.y != 0 ? 1.4 : 1), t = from + dt * 3 * jitter, short_ = dt * lerp(0.4, 1, deck_of(q));
        float c = dot(d, key);
        float3 sun = night ? MOON * saturate(key.y * 4) : f.sun_colour * sun_through(GROUND + 2.2, key.y);
        // What the sky above and the ground below give the cloud.
        float3 top = 0, low = 0;
        for (uint i = 0; i < 4; i++) { float a = i * PI / 2 + 0.4; top += sky_clear(normalize(float3(cos(a), 1.2, sin(a))), f.sun_dir) * 0.25; low += sky_clear(normalize(float3(cos(a), 0.06, sin(a))), f.sun_dir) * 0.25; }
        // Under the deck the light is white, and what counts is how much cloud lies above.
        float deck = deck_of(q);
        top = through_deck(q, top);
        low = through_deck(q, low);
        low = low * 0.35 + (top * PI + sun * max(key.y, 0)) * 0.13 / PI * (1 - 0.75 * smoothstep(0.5, 1, q.cover));
        // The city lights the clouds from below.
        low += float3(1, 0.62, 0.32) * 0.22 * saturate(0.1 - f.sun_dir.y * 4);
        float dark = saturate(-f.sun_dir.y * 6 - 0.25);
        // After sunset the bright sky over the place where it went down takes over: it still shows which side of a heap is which.
        float3 way = gone > 0 ? normalize(float3(key.x, max(key.y, 0.12), key.z)) : key;
        if (gone > 0 && !night) sun += sky_clear(normalize(float3(key.x, 0.10, key.z)), f.sun_dir) * 0.9 * gone;
        int near = 0;
        float leap = 0;
        for (uint i = 0; i < 300 && t < to && through > 0.01; i++) {
            float3 p = d * t;
            float up = sqrt(rr * rr + t * t + 2 * rr * t * d.y) - GROUND;
            p.y = up;
            if (near == 0) {
                Column under = column_at(q, p);
                // Over a heap the tops are thin and full of gaps: there the look goes slower.
                bool above_heap = deck < 1 && under.heap > 0 && up > under.span.x && up < under.span.x + min(under.heap, 0.95) + 0.5;
                if (density_in(q, under, p, false) > 0) { t = max(t - leap, from); near = int(leap / short_) + 3; continue; }
                leap = dt * (above_heap ? 0.8 : lerp(2.5, 3, deck));
                t += leap;
                continue;
            }
            Column over = column_at(q, p);
            float e = density_in(q, over, p, true);
            if (e <= 0) { near--; t += short_; continue; }
            near = max(near, 9);
            float tau = 0, s = 0.04;
            // A whole deck does not ask for the way to the sun: its light comes from above.
            for (uint k = 0; k < 6 && deck < 1; k++) { float3 o = p + way * (s * 1.5); tau += cloud_density(q, o, k < 2) * s; s *= 1.9; }
            float2 span = cloud_floor(q);
            float h = saturate((up - span.x) / (span.y - span.x)), above = 0;
            if (deck > 0) { for (uint k = 0; k < 4; k++) above += density_in(q, over, float3(p.x, up + (k + 0.5) * 0.35, p.z), false) * 0.35; }
            // Many bounces as weaker, wider and deeper copies of one (Wrenninge).
            float lit = 0, a = 1, b = 1, g = 1;
            for (uint k = 0; k < 4; k++) { lit += a * lerp(hg(-0.25 * g, c), hg(0.66 * g, c), 0.5) * exp(-tau * b); a *= 0.55; b *= 0.26; g *= 0.5; }
            float powder = 1 - 0.6 * exp(-e * 0.35) * saturate(0.5 - 0.5 * c);
            float3 l = sun * lit * powder + top * (0.25 + 0.75 * h) * exp(-(1 - h) * e * 0.05) + low * (1 - h) * 0.8;
            if (deck > 0) l = lerp(l, (top + through_deck(q, sun) * max(key.y, 0.02) / PI) * (0.06 + 1.5 / (1 + 0.22 * above)) + low * (1 - h) * 0.4, deck);
            // The town's glow and a moon behind haze: darker than the sum of what falls on them, or they would hang there as lamps.
            l *= 1 - 0.55 * dark;
            float k = exp(-e * short_), w = through * (1 - k);
            sum += l * w;
            form += (0.62 * exp(-tau * 0.22) + 0.38 * h * h) * w;
            depth += t * w;
            weight += w;
            through *= k;
            t += short_;
        }
    }
    // High ice: thin streaks that never block the sun.
    float ice = to_sphere(rr, d.y, GROUND + 8.5);
    if (d.y > 0.01) {
        float3 w = (d * ice + q.cloud_at * 0.0022) / float3(34, 1, 12);
        float a = noise(float3(w.x, 0.6, w.z)).a, b = noise(float3(w.x * 3.1 + a * 0.5, 0.2, w.z * 1.3)).a;
        float thin = saturate((a * 0.65 + b * 0.35 - 0.47) * 2.6) * smoothstep(0.02, 0.25, d.y) * 0.34 * (0.35 + q.cover);
        float c = dot(d, key);
        float3 l = (night ? MOON : f.sun_colour * sun_through(GROUND + 8.5, key.y)) * (hg(0.75, c) * 0.55 + 0.06) + sky_clear(float3(0, 1, 0), f.sun_dir) * 0.5;
        sum += l * thin * through;
        through *= 1 - thin;
    }
    // Rain does not fall from a sky with holes: above the rags of a front lies another layer.
    float lid = 0.85 * deck_of(q) * smoothstep(0.1, 0.5, q.rain);
    if (lid > 0) {
        sum += through_deck(q, sky_clear(normalize(d + float3(0, 0.6, 0)), f.sun_dir)) * 0.8 * lid * through;
        through *= 1 - lid;
    }
    // Air in front of far clouds takes their contrast.
    if (weight > 0) {
        float far = depth / weight, dust = 3.912 / max(f.haze, 0.5);
        float path = (min(far, 1.2 / max(d.y, 0.012)) * dust * 0.45 + far * 0.012) * (1 - 0.6 * deck_of(q));
        float clear = exp(-path);
        sum = lerp(sky_clear(d, f.sun_dir) * (1 - through), sum, clear);
    }
    // Once the sun is gone a rag of cloud has no light that the sky about it has not: it stands before it as grey, never as a lamp.
    // Its lit side comes close to that light and its inside stays below.
    float own = luma(sum) / max(1 - through, 1e-3);
    if (gone > 0 && own > 0) {
        float side = weight > 0 ? saturate(form / weight * 1.25) : 0.6, most = luma(sky_clear(d, f.sun_dir)) * lerp(1.0, 1.12, smoothstep(-0.16, -0.26, f.sun_dir.y));
        sum *= lerp(1, most * lerp(0.6, 1, side) / own, gone);
    }
    // The dome ends in the haze.
    float low_fade = smoothstep(0.0, 0.035, d.y);
    float4 now = float4(min(sum * low_fade / hour_light(), 60000), lerp(1, through, low_fade));
    if (pc.a.y == 0) {
        // Around sunset and sunrise every minute has its own light: there the memory is short.
        float3 was = d + q.cloud_step / 1000 / (weight > 0 ? max(depth / weight, 1) : 9);
        float2 old = float2(frac(atan2(was.z, was.x) / (2 * PI)), sqrt(saturate(asin(saturate(normalize(was).y)) / (PI / 2))));
        now = lerp(tex2d[NonUniformResourceIndex(FX_CLOUD + q.cloud_b)].SampleLevel(samplers[WRAP_U], old, 0), now, 0.3 + 0.45 * smoothstep(0.12, 0.04, abs(f.sun_dir.y + 0.02)));
    }
    rw2d[FX_CLOUD + q.cloud_new][at] = now;
}

// a.x: first row. Share of sunlight that passes, over 16 km around the eye at the height of the ground.
[shader("compute")] [numthreads(8, 8, 1)]
void cloud_shadow_map(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    id.y += pc.a.x;
    Fx* q = fx_of(f);
    float3 key = f.sun_dir.y < -0.12 ? f.moon_dir : f.sun_dir;
    float2 o = ((id.xy + 0.5) / 256 - 0.5) * 16;
    float y = max(key.y, 0.06), tau = 0;
    const uint N = 10;
    for (uint i = 0; i < N; i++) {
        float h = lerp(CLOUD_LOW, CLOUD_HIGH, (i + 0.5) / N);
        float3 p = float3(o.x, 0, o.y) + key * ((h - 0.24) / y);
        p.y = h;
        tau += cloud_density(q, p, false);
    }
    tau *= (CLOUD_HIGH - CLOUD_LOW) / N / max(y, 0.25);
    // Thick cloud still glows, but that light comes from everywhere and is part of the sky.
    rw_r[FX_CLOUD_SHADOW][id.xy] = max(exp(-tau * 0.7), 0.012);
}
