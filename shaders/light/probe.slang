// Light probes on six grids around the eye, each twice as coarse as the one before.
// A probe keeps irradiance over pi and how far it can see, both by direction. After Majercik et al. 2019, own code.
#pragma once
#include "rays.slang"

static const uint LIGHT_EDGE = 8, DEPTH_EDGE = 16;
float probe_step(uint level) { return 2.0 * (1u << level); }
// The lowest cell of a level: the eye stands in the middle.
int3 probe_low(FrameData* f, uint level) { return int3(floor(f.eye / probe_step(level) + 0.5)) - int(PROBE_SIDE / 2) + int3(0, 2, 0); }
uint probe_index(int3 cell, uint level) { uint3 w = uint3(cell) & 15; return level * 4096 + w.x + w.y * 16 + w.z * 256; }
uint probe_key(int3 cell) { return (uint(cell.x) & 1023) | (uint(cell.y) & 1023) << 10 | (uint(cell.z) & 1023) << 20 | 0x40000000; }
uint2 probe_tile(uint i) { uint level = i / 4096, c = i & 4095; return uint2((c & 15) + (c >> 8) * 16, (c >> 4 & 15) + level * 16); }

float2 probe_uv(uint i, float3 d, uint edge, float2 size) { return (probe_tile(i) * edge + 1 + (oct_encode(d) * 0.5 + 0.5) * (edge - 2)) / size; }

struct Lookup { float3 light; float weight; };
Lookup probe_level(FrameData* f, uint level, float3 at, float3 n, float3 toward) {
    float step = probe_step(level);
    float3 bias = (n * 0.25 + toward * 0.15) * min(step * 0.5, 1.5), from = at + bias;
    float3 g = from / step - 0.5;
    int3 low = int3(floor(g));
    float3 t = g - low;
    Lookup r = { 0, 0 };
    for (uint k = 0; k < 8; k++) {
        int3 o = int3(k & 1, k >> 1 & 1, k >> 2), cell = low + o;
        uint i = probe_index(cell, level);
        Probe p = f.light.probes[i];
        if (p.key != probe_key(cell) || p.count == 0 || p.open < 0.5) continue;
        float3 w3 = select(o == 1, t, 1 - t), stand = (float3(cell) + 0.5) * step + p.shift;
        float w = max(w3.x * w3.y * w3.z, 1e-5);
        float3 away = from - stand;
        float far = max(length(away), 1e-4);
        // A probe behind the surface counts little.
        float side = (dot(normalize(stand - at), n) + 1) * 0.5;
        w *= side * side + 0.05;
        float2 seen = tex2d[IMG_PROBE_DEPTH].SampleLevel(samplers[CLAMP], probe_uv(i, away / far, DEPTH_EDGE, float2(4096, 1536)), 0).rg;
        if (far > seen.x) {
            float var = max(abs(seen.x * seen.x - seen.y), 1e-4 * step * step), over = far - seen.x, c = var / (var + over * over);
            w *= max(c * c * c, 0.0);
        }
        if (w < 0.02) w *= w * w * (1 / (0.02 * 0.02));
        r.light += tex2d[IMG_PROBE_LIGHT].SampleLevel(samplers[CLAMP], probe_uv(i, n, LIGHT_EDGE, float2(2048, 768)), 0).rgb * w;
        r.weight += w;
    }
    return r;
}

// Irradiance over pi at a place in the world. `toward` leads back to where the light goes.
float3 probe_light(FrameData* f, float3 at, float3 n, float3 toward) {
    float3 sum = 0;
    float left = 1;
    for (uint level = 0; level < PROBE_LEVELS && left > 0.01; level++) {
        float step = probe_step(level);
        float3 low = (float3(probe_low(f, level)) + 1) * step, away = min(at - low, low + (PROBE_SIDE - 2) * step - at) / step;
        float inside = saturate(min(away.x, min(away.y, away.z)) * 0.5);
        if (inside <= 0) continue;
        Lookup l = probe_level(f, level, at, n, toward);
        if (l.weight < 1e-6) continue;
        float w = left * inside * saturate(l.weight * 200);
        sum += l.light / l.weight * w;
        left -= w;
    }
    // Outside of every grid the open sky is the best guess.
    return sum + left * irradiance(f.sky, n) * 0.5;
}

// How much one of the eight probes around a place says about it: by nearness, side and what it is known to see.
float probe_weight(FrameData* f, uint level, int3 cell, float3 w3, float3 at, float3 from, float3 n, out uint i, out float3 stand) {
    float step = probe_step(level);
    i = probe_index(cell, level);
    Probe p = f.light.probes[i];
    stand = (float3(cell) + 0.5) * step + p.shift;
    if (p.key != probe_key(cell) || p.count == 0 || p.open < 0.5) return 0;
    float3 away = from - stand;
    float far = max(length(away), 1e-4), side = (dot(normalize(stand - at), n) + 1) * 0.5, w = max(w3.x * w3.y * w3.z, 1e-4) * (side * side + 0.02);
    float2 seen = tex2d[IMG_PROBE_DEPTH].SampleLevel(samplers[CLAMP], probe_uv(i, away / far, DEPTH_EDGE, float2(4096, 1536)), 0).rg;
    if (far > seen.x) {
        float var = max(abs(seen.x * seen.x - seen.y), 1e-4 * step * step), over = far - seen.x, c = var / (var + over * over);
        w *= c * c * c;
    }
    return w;
}

// The same for what noise hides: one probe picked by its weight and asked by a ray whether it really sees the place.
// Where levels blend one is taken by chance. A place that no probe sees stays dark, so nothing comes through a wall.
float3 probe_guess(FrameData* f, float3 at, float3 n, inout Rand rng) {
    float pick = rng.next();
    uint tries = 0;
    for (uint level = 0; level < PROBE_LEVELS; level++) {
        float step = probe_step(level);
        float3 low = (float3(probe_low(f, level)) + 1) * step, room = min(at - low, low + (PROBE_SIDE - 2) * step - at) / step;
        if (saturate(min(room.x, min(room.y, room.z)) * 0.5) <= pick) continue;
        pick = 0;
        float3 from = at + n * min(step * 0.15, 0.4), g = from / step - 0.5;
        int3 base = int3(floor(g));
        float3 t = g - base, stand = 0, best = 0;
        float total = 0, u = rng.next();
        uint chosen = 0;
        for (uint k = 0; k < 8; k++) {
            int3 o = int3(k & 1, k >> 1 & 1, k >> 2);
            uint i;
            float w = probe_weight(f, level, base + o, select(o == 1, t, 1 - t), at, from, n, i, stand);
            if (w <= 0) continue;
            total += w;
            float share = w / total;
            if (u < share) { chosen = i; best = stand; u /= share; } else u = (u - share) / (1 - share);
        }
        if (total > 1e-5) {
            float3 start = at + n * 0.03, to = best - start;
            float len = length(to);
            if (clear_way(start, to / len, len - 0.01, MASK_SHELL | MASK_THING) > 0) return tex2d[IMG_PROBE_LIGHT].SampleLevel(samplers[CLAMP], probe_uv(chosen, n, LIGHT_EDGE, float2(2048, 768)), 0).rgb;
        }
        if (++tries == 2) return 0;
    }
    return tries > 0 ? 0 : irradiance(f.sky, n) * 0.5;
}

// The same without a die or a second ray, for panes, which no filter smooths.
float3 leaving_still(FrameData* f, Hit h, float spread) {
    Stuff s = stuff_at(f, h, spread);
    float3 diffuse = s.base * (1 - 0.5 * s.metal), light = probe_light(f, h.at, h.normal, -normalize(h.at - f.eye)), key = key_of(f);
    float nl = dot(h.normal, key);
#ifdef HAVE_CASCADES
    if (nl > 0) light += f.sky.sun * nl / PI * max(sun_tap(f, h.at - f.eye, h.normal), 0);
#endif
    Lamps lamps = lamps_at(f, h.at);
    light += glow_on(f, h.at, h.normal, length(h.at - f.eye)) / PI;
    for (uint i = 0; i < min(lamps.count, 16); i++) {
        LightRec* q = lamp_of(f, lamps, i);
        float3 d = q.pos - h.at;
        float d2 = max(dot(d, d), 0.01), l = dot(h.normal, d) / sqrt(d2);
        // Half of the lamps are behind something.
        if (l > 0) light += lamp_light(q, d / sqrt(d2), d2) * l / PI * 0.5;
    }
    return diffuse * light + s.emission;
}

// Radiance that leaves a hit towards `toward`. `ambient` false leaves out what the probes know (the reference finds it itself).
float3 leaving(FrameData* f, Hit h, float spread, inout Rand rng, bool ambient, bool lamps_too, out Stuff s) {
    s = stuff_at(f, h, spread);
    float3 from = h.at + h.normal * 0.02, diffuse = s.base * (1 - s.metal) + s.base * s.metal * 0.5, light = 0;
    float3 key = key_of(f);
    float nl = dot(h.normal, key);
    if (nl > 0 && any(f.sky.sun > 0)) {
#ifdef HAVE_CASCADES
        float lit = sun_tap(f, h.at - f.eye, h.normal);
        if (lit < 0) lit = clear_way(from, key, 600, MASK_ALL);
#else
        float lit = clear_way(from, key, 600, MASK_ALL);
#endif
        // A low sun meets fronts face on, and plaster and stone hand it down the street several times, warmer each time.
        light += f.sky.sun * nl / PI * lit * lerp(1, float3(2.3, 1.75, 1.15), golden(f));
    }
    if (f.lamps_far > 0 || f.light_count != 0) light += lamps_matt(f, h.at, h.normal, rng);
    if (ambient) light += probe_guess(f, h.at, h.normal, rng);
    return diffuse * light + (s.lamp && !lamps_too ? 0 : s.emission);
}
