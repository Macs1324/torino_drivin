// Fills the probes, 1,024 in a frame. Each group of threads owns 24 probes and takes the one that waited longest.
#include "probe.slang"
//# pipe probes compute=probes
//# pipe lamp_grid compute=lamp_grid
//# pipe cover compute=cover

groupshared float4 ray_light[64]; // and how far it went, negative for the back of a face
groupshared float3 ray_dir[64];
groupshared uint chosen, chosen_moves, chosen_count, chosen_key, chosen_level;
groupshared float3 chosen_at, chosen_shift;
groupshared float chosen_open;
groupshared int3 chosen_cell;

float3 fibonacci(uint i, float n, float turn, float lift) {
    float y = clamp(1 - 2 * (i + lift) / n, -1, 1), a = i * 2.399963 + turn, r = sqrt(max(1 - y * y, 0));
    return float3(r * cos(a), y, r * sin(a));
}
// Direction of a texel's middle; the rim repeats what lies across the edge.
float3 texel_dir(uint2 t, uint edge) {
    float2 e = (float2(t) - 0.5) / (edge - 2) * 2 - 1;
    if (abs(e.x) > 1) e = float2(sign(e.x) * (2 - abs(e.x)), -e.y);
    if (abs(e.y) > 1) e = float2(-e.x, sign(e.y) * (2 - abs(e.y)));
    return oct_decode(e);
}

[shader("compute")] [numthreads(64, 1, 1)]
void probes(uint3 g: SV_GroupID, uint t: SV_GroupIndex) {
    FrameData* f = pc.f;
    LightData* l = f.light;
    if (t == 0) {
        float best = -1;
        for (uint k = 0; k < PROBES / PROBE_SLOTS; k++) {
            uint i = g.x + k * PROBE_SLOTS, level = i / 4096, c = i & 4095;
            int3 low = probe_low(f, level), w = int3(c & 15, c >> 4 & 15, c >> 8), cell = low + ((w - low) & 15);
            Probe p = l.probes[i];
            uint key = probe_key(cell);
            bool stale = p.key != key;
            // Those just born are finished first, near ones before far ones.
            // What a probe remembers from before a jump in time or weather is wrong.
            bool outdated = float(l.probe_shift - p.seen) >= fx_of(f).since;
            float age = stale ? 1e6 - level * 1e4 : float(l.probe_shift - p.seen) * (p.count < 8 || outdated ? 40.0 : 1.0) * (p.open < 0.5 ? 0.15 : 1) / (1 + 0.5 * level);
            if (age > best) {
                best = age;
                chosen = i;
                chosen_key = key;
                chosen_level = level;
                chosen_cell = cell;
                chosen_count = stale || outdated ? 0 : p.count;
                chosen_moves = stale ? 0 : p.moves;
                chosen_shift = stale ? 0 : p.shift;
                chosen_open = stale ? 1 : p.open;
            }
        }
        chosen_at = (float3(chosen_cell) + 0.5) * probe_step(chosen_level) + chosen_shift;
    }
    GroupMemoryBarrierWithGroupSync();
    float step = probe_step(chosen_level);
    Rand rng = rand_at(uint2(g.x, l.probe_shift), 77);
    float turn = rng.next() * 2 * PI, lift = rng.next();
    float3 tilt = normalize(float3(rng.next(), rng.next(), rng.next()) - 0.5 + 1e-3);
    float3 d = fibonacci(t, 64, turn, lift);
    // Turned about a random axis.
    float swing = rng.next() * 2 * PI;
    d = normalize(d * cos(swing) + cross(tilt, d) * sin(swing) + tilt * dot(tilt, d) * (1 - cos(swing)));
    rng = rand_at(uint2(g.x * 64 + t, l.probe_shift), 5);
    Hit h = shoot(f, chosen_at, d, 400, MASK_FIXED, RAY_FLAG_NONE);
    float3 c;
    if (!h.found) c = sky_from(f, d) * night_lift(f);
    else if (h.back) c = 0;
    else { Stuff s; c = leaving(f, h, max(h.t * 0.2, 0.3), rng, true, false, s); }
    ray_light[t] = float4(c, h.found && h.back ? -h.t : h.t);
    ray_dir[t] = d;
    GroupMemoryBarrierWithGroupSync();

    // Irradiance: a texel a thread.
    uint2 tile = probe_tile(chosen), o = uint2(t & 7, t >> 3);
    float3 n = texel_dir(o, LIGHT_EDGE), sum = 0;
    float weight = 0, backs = 0, nearest = 1e9, behind = 1e9;
    uint near_i = 0, behind_i = 0;
    for (uint i = 0; i < 64; i++) {
        float4 r = ray_light[i];
        if (r.w < 0) { backs++; if (-r.w < behind) { behind = -r.w; behind_i = i; } continue; }
        if (r.w < nearest) { nearest = r.w; near_i = i; }
        float w = max(dot(n, ray_dir[i]), 0);
        sum += r.rgb * w;
        weight += w;
    }
    float blend = chosen_count == 0 ? 1 : max(1.0 / (chosen_count + 1), 0.05);
    uint2 px = tile * LIGHT_EDGE + o;
    // A new probe finds whatever the memory held.
    float3 old = chosen_count == 0 ? 0 : rw2d[IMG_PROBE_LIGHT][px].rgb, fresh = weight > 1e-3 ? sum / weight : old;
    if (any(isnan(fresh)) || any(isinf(fresh))) fresh = old;
    if (chosen_count > 8) fresh = min(fresh, old * 4 + 0.05);
    rw2d[IMG_PROBE_LIGHT][px] = float4(lerp(old, fresh, blend), 1);
    // Distances: four texels a thread.
    for (uint k = 0; k < 4; k++) {
        uint j = t * 4 + k;
        uint2 q = uint2(j & 15, j >> 4);
        float3 v = texel_dir(q, DEPTH_EDGE);
        float2 s = 0;
        float ws = 0;
        for (uint i = 0; i < 64; i++) {
            float w = pow(max(dot(v, ray_dir[i]), 0), 40), far = min(abs(ray_light[i].w), step * 1.8);
            if (ray_light[i].w < 0) far *= 0.2;
            s += float2(far, far * far) * w;
            ws += w;
        }
        uint2 at = tile * DEPTH_EDGE + q;
        if (ws > 1e-3 || chosen_count == 0) {
            float2 was = chosen_count == 0 ? 0 : rw_rg[IMG_PROBE_DEPTH][at];
            rw_rg[IMG_PROBE_DEPTH][at] = lerp(was, s / max(ws, 1e-3), chosen_count == 0 ? 1 : max(1.0 / (chosen_count + 1), 0.05));
        }
    }
    if (t == 0) {
        Probe p;
        p.shift = chosen_shift;
        p.count = min(chosen_count + 1, 255);
        p.key = chosen_key;
        p.open = backs > 16 ? 0 : 1;
        p.seen = l.probe_shift;
        p.moves = chosen_moves;
        // The first rounds find a better stand: out of walls, off surfaces.
        if (chosen_moves < 6) {
            float3 move = 0;
            if (backs > 16) move = ray_dir[behind_i] * (behind + 0.15 * step);
            else if (nearest < 0.15 * step) move = -ray_dir[near_i] * (0.2 * step - nearest);
            float3 s = clamp(chosen_shift + move, -0.45 * step, 0.45 * step);
            if (any(abs(s - chosen_shift) > 0.01)) { p.shift = s; p.count = 1; p.moves++; } else p.moves = 6;
        }
        l.probes[chosen] = p;
    }
}

// Which lamps reach a cell of 8 x 8 m. When there are too many the strongest stay.
[shader("compute")] [numthreads(8, 8, 1)]
void lamp_grid(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    uint* cell = f.light.grid + (id.y * GRID_SIDE + id.x) * GRID_ROOM;
    float2 lo = f.eye.xz + (float2(id.xy) - GRID_SIDE * 0.5) * GRID_CELL, hi = lo + GRID_CELL;
    uint n = 0;
    float power[31] = {};
    for (uint i = 0; i < f.light_count; i++) {
        LightRec* q = f.lights + i;
        float2 away = max(max(lo - q.pos.xz, q.pos.xz - hi), 0);
        float d2 = dot(away, away);
        if (d2 >= q.range * q.range) continue;
        // A headlamp sends nothing to the sides nor back: 66 degrees off its axis, and as much more as the cell is wide from there.
        if (q.kind == 2) {
            float2 to = (lo + hi) * 0.5 - q.pos.xz;
            float far = length(to), along = dot(to, normalize(q.dir.xz));
            const float HALF = GRID_CELL * 0.7072;
            if (far > HALF && along < far * cos(min(1.16 + asin(HALF / far), PI))) continue;
        }
        float w = q.lumens / (d2 + 9);
        if (n < 31) { power[n] = w; cell[++n] = i; continue; }
        uint least = 0;
        for (uint k = 1; k < 31; k++) if (power[k] < power[least]) least = k;
        if (w > power[least]) { power[least] = w; cell[least + 1] = i; }
    }
    cell[0] = n;
}

// a.x: level, a.y: first row, a.z: rows. What a drop from the sky meets first, on two maps that roll with the eye.
[shader("compute")] [numthreads(8, 8, 1)]
void cover(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    float step = pc.a.x == 0 ? 0.25 : 2.0;
    int2 w = int2(id.xy) + int2(0, pc.a.y), low = int2(floor(f.eye.xz / step)) - int(COVER_SIDE / 2), cell = low + ((w - low) & int(COVER_SIDE - 1));
    float3 from = float3((cell.x + 0.5) * step, f.eye.y + 120, (cell.y + 0.5) * step);
    RayQuery<RAY_FLAG_NONE> q;
    RayDesc r = { from, 0.0, float3(0, -1, 0), 400 };
    q.TraceRayInline(tlas[0], RAY_FLAG_FORCE_OPAQUE, MASK_SHELL | MASK_THING, r);
    while (q.Proceed()) {}
    float top = from.y - q.CommittedRayT();
    // Glass keeps the rain out and lets the light in: `UNDER_GLASS` higher than it is.
    RayQuery<RAY_FLAG_NONE> g;
    r.TMax = q.CommittedRayT();
    g.TraceRayInline(tlas[0], RAY_FLAG_FORCE_OPAQUE, MASK_PANE, r);
    while (g.Proceed()) {}
    if (g.CommittedStatus() == COMMITTED_TRIANGLE_HIT) top = from.y - g.CommittedRayT() + UNDER_GLASS;
    f.light.cover[pc.a.x * COVER_SIDE * COVER_SIDE + uint(w.y) * COVER_SIDE + uint(w.x)] = top;
}
