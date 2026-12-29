// Rays through the scene, and the light that leaves what they meet. Positions here are in world space.
#pragma once
#include "light.slang"

static const uint MASK_SHELL = 1, MASK_THING = 2, MASK_TREE = 4, MASK_MOVING = 8, MASK_ALL = 15, MASK_FIXED = 7, MASK_PANE = 16, MASK_BODY = 32;

struct Rand { uint s; [mutating] float next() { s = s * 747796405u + 2891336453u; uint w = ((s >> ((s >> 28) + 4)) ^ s) * 277803737u; return ((w >> 22 ^ w) & 0xffffff) / 16777216.0; } };
Rand rand_at(uint2 p, uint salt) { Rand r; r.s = hash(p.x + hash(p.y + hash(salt))); return r; }

struct Hit {
    float t;          // the ray's reach when nothing was met
    bool found, back;
    float3 at, normal; // normal towards where the ray came from
    float2 uv;
    uint material, tint, seed, flags;
    float2 grad;       // uv a metre along the surface
    uint bits;         // what a wall that draws its windows says of them
};

// Leaves cover about half of what their cards span.
bool leaf_hit(uint a, uint b) { return (hash(a * 7919 + b) & 255) < 140; }

// A ray without a sound start and direction leaves the hardware's walk through the scene undefined. NaN fails every test.
bool sound_ray(float3 from, float3 dir, float reach) { float k = dot(dir, dir); return k > 0.5 && k < 2 && dot(from, from) < 1e10 && reach > 0 && reach < 1e5; }

// Is the way clear? Only faces that look at the ray's start stop it, because windows stand behind their wall.
float clear_way(float3 from, float3 dir, float reach, uint mask) {
    if (!sound_ray(from, dir, reach)) return 0;
    RayQuery<RAY_FLAG_NONE> q;
    RayDesc r = { from, 0.0, dir, reach };
    q.TraceRayInline(tlas[0], RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH | RAY_FLAG_CULL_BACK_FACING_TRIANGLES, mask, r);
    while (q.Proceed()) if (q.CandidateType() == CANDIDATE_NON_OPAQUE_TRIANGLE && leaf_hit(q.CandidatePrimitiveIndex(), q.CandidateInstanceID() + asuint(from.x))) q.CommitNonOpaqueTriangleHit();
    return q.CommittedStatus() == COMMITTED_NOTHING ? 1 : 0;
}

Hit shoot(FrameData* f, float3 from, float3 dir, float reach, uint mask, uint flags) {
    if (!sound_ray(from, dir, reach)) { Hit none = {}; none.t = reach; return none; }
    RayQuery<RAY_FLAG_NONE> q;
    RayDesc r = { from, 0.0, dir, reach };
    q.TraceRayInline(tlas[0], flags, mask, r);
    while (q.Proceed()) if (q.CandidateType() == CANDIDATE_NON_OPAQUE_TRIANGLE && leaf_hit(q.CandidatePrimitiveIndex(), q.CandidateInstanceID() + asuint(from.x))) q.CommitNonOpaqueTriangleHit();
    Hit h = {};
    h.t = reach;
    if (q.CommittedStatus() != COMMITTED_TRIANGLE_HIT) return h;
    h.found = true;
    h.t = q.CommittedRayT();
    h.at = from + dir * h.t;
    h.back = !q.CommittedTriangleFrontFace();
    LightData* l = f.light;
    RayRec rec = l.records[q.CommittedInstanceID()];
    uint t = rec.first + q.CommittedPrimitiveIndex();
    float3x4 m = q.CommittedObjectToWorld3x4();
    GpuVertex a, b, c;
    float unit = 1.0 / 32767;
    if (rec.kind == 0) {
        uint info = l.shell_info[t];
        h.material = info & 255;
        h.seed = info >> 8;
        h.tint = 0xffffff;
        a = l.shell_vertices[l.shell_indices[t * 3]]; b = l.shell_vertices[l.shell_indices[t * 3 + 1]]; c = l.shell_vertices[l.shell_indices[t * 3 + 2]];
    } else {
        h.material = l.prop_info[t];
        if (rec.material != 0 && (f.materials[h.material].model & 255) == 1) h.material = rec.material;
        h.seed = rec.seed;
        h.tint = rec.tint;
        h.flags = rec.flags;
        a = f.vertices[l.prop_indices[t * 3]]; b = f.vertices[l.prop_indices[t * 3 + 1]]; c = f.vertices[l.prop_indices[t * 3 + 2]];
    }
    float3 pa = float3(i16(a.pos_xy), i16(a.pos_xy >> 16), i16(a.pos_z_tangent)) * unit, pb = float3(i16(b.pos_xy), i16(b.pos_xy >> 16), i16(b.pos_z_tangent)) * unit, pc_ = float3(i16(c.pos_xy), i16(c.pos_xy >> 16), i16(c.pos_z_tangent)) * unit;
    float3 e1 = mul((float3x3)m, pb - pa), e2 = mul((float3x3)m, pc_ - pa), n = cross(e1, e2);
    float area = length(n);
    n = area > 0 ? n / area : -dir;
    h.normal = dot(n, dir) > 0 ? -n : n;
    float2 w = q.CommittedTriangleBarycentrics(), ua = vertex_uv(a), ub = vertex_uv(b), uc = vertex_uv(c);
    h.uv = ua * (1 - w.x - w.y) + ub * w.x + uc * w.y;
    h.bits = a.pos_z_tangent >> 16;
    h.grad = sqrt(abs(determinant(float2x2(ub - ua, uc - ua))) / max(area, 1e-9));
    return h;
}

// Does the way lead through the inside of a house? For places in a window's or shop's recess, which begin behind the wall:
// only what leaves through that wall close by is outside. Houses in a row have no walls between them, so a ray that goes
// astray may meet nothing at all.
bool inside(FrameData* f, float3 from, float3 dir, float reach) {
    Hit h = shoot(f, from, dir, min(reach, 60), MASK_SHELL, RAY_FLAG_NONE);
    if (!h.found) return reach > 2.6;
    return !h.back || h.t > 2.6 || dot(h.at - from, h.normal) < -1.15;
}

// What a hit is made of. `spread` is the ray's width there in metres.
struct Stuff { float3 base; float3 emission; float rough, metal; bool lamp, glass; };
Stuff stuff_at(FrameData* f, Hit h, float spread) {
    GpuMaterial m = f.materials[h.material];
    uint model = m.model & 255;
    Stuff r;
    r.base = float3(m.tint[0], m.tint[1], m.tint[2]);
    r.rough = m.tint[3];
    r.metal = m.params[0];
    r.emission = 0;
    r.lamp = false;
    r.glass = false;
    if ((m.model & 256) != 0) r.base *= rgb8(h.tint);
    float2 uv = h.uv;
    float grain = h.grad.x;
    if ((m.model & 8192) != 0) { uv = h.at.xz * m.uv_scale; grain = m.uv_scale; }
    else if ((m.model & 4096) != 0) { uv *= m.uv_scale; grain *= m.uv_scale; }
    if (m.model >> 16 == 8) { r.base = float3(0.035, 0.05, 0.04); r.rough = 0.1; r.metal = 0; return r; }
    float lod = clamp(log2(max(spread * grain, 1e-6) * 1024), 0, 9);
    if (model == 2 && (m.model & 16384) != 0) {
        r.metal = 0;
        float2 at = floor(uv), c = float2(uv.x - at.x - 0.5, uv.y - at.y - m.params[2]);
        uint seed = hash(uint(int(at.x)) * 7919 + uint(int(at.y)) * 104729 + (h.bits >> 4));
        bool shop = uv.y < 0;
        bool hole = shop ? abs(c.x) < 0.33 && uv.y > -0.8 && uv.y < -0.1 : c.y > 0 && c.y < m.params[1] && abs(c.x) < m.params[0] * ((uint(m.params[3]) & 7) == 1 ? 0.5 : 1);
        r.glass = hole && (shop || abs(c.x) < m.params[0] * 0.5);
        if (m.albedo != 0) r.base *= tex2d[NonUniformResourceIndex(m.albedo)].SampleLevel(samplers[WRAP], uv * 4.4 * m.uv_scale, min(lod + 2, 9)).rgb;
        r.rough = 0.9;
        if (r.glass) {
            r.base = 0.05;
            r.rough = 0.05;
            r.emission = window_glow(f, h.bits, uv, shop);
        } else if (hole) r.base = (seed & 3) == 0 ? float3(0.06, 0.09, 0.06) : float3(0.25, 0.23, 0.18);
        return r;
    }
    if (model == 2 || model == 4) { r.base = 0.04; r.rough = 0.05; r.metal = 0; r.glass = true; return r; }
    if (m.albedo != 0) {
        float4 c = tex2d[NonUniformResourceIndex(m.albedo)].SampleLevel(samplers[WRAP], uv, lod);
        r.base *= c.rgb;
        // Somebody in a mirror wears there what he wears before it.
        if (model >= 8 && model <= 11) { Surface p = (Surface)0; p.base = r.base; p.rough = r.rough; p.model = model; person(p, m, h.seed, c.a); r.base = p.base; }
    }
    if (m.arm != 0) {
        float3 a = tex2d[NonUniformResourceIndex(m.arm)].SampleLevel(samplers[WRAP], uv, max(lod, 4)).rgb;
        r.rough *= a.g;
        r.metal *= a.b;
    }
    if ((m.model & 2048) != 0) {
        float3 c = float3(m.params[0], m.params[1], m.params[2]);
        float peak = max(c.r, max(c.g, c.b));
        r.metal = 0;
        uint group = m.model >> 16;
        float on = group == 40 || group == 41 ? 1 : group > 4 ? 0 : group != 0 ? h.flags >> (7 + group) & 1 : dusk(f);
        if (group > 4 && group < 40 && (h.flags & 16) != 0) on = float(f.signal_count == 0 ? group == 6 : h.seed < f.signal_count && f.signals[h.seed] == group - 5);
        r.emission = c * m.params[3] * on * (group == 41 ? 0.25 : 1);
        r.lamp = m.params[3] > 400;
    }
    // Rain darkens what it reaches.
    if (h.normal.y > 0.3 && f.wet > 0) r.base *= lerp(1, 0.55, f.wet * m.porosity * open_to_rain(f, h.at + float3(0, 0.15, 0)));
    r.base = min(r.base, 0.9);
    return r;
}

// ---- Lamps ----

// Where a ray to a lamp must stop, so that the lantern's own glass and frame do not hide its light.
float lamp_reach(LightRec* q, float d) { return max(d - (q.kind == 2 ? 0.35 : 0.55), 0.01); }

static const uint LAMP_TRIES = 6;
// Light of all lamps on a matt surface, over pi, with one shadow ray for one lamp picked by its share.
float3 lamps_matt(FrameData* f, float3 at, float3 n, inout Rand rng) {
    Lamps lamps = lamps_at(f, at);
    float3 sum = 0, far = glow_on(f, at, n, length(at - f.eye)) / PI;
    float total = 0, pick = rng.next();
    uint chosen = 0xffffffff, n_all = lamps.count, n_some = min(n_all, LAMP_TRIES);
    if (n_all == 0) return far;
    float lift = rng.next(), gap = n_all / float(n_some);
    for (uint k = 0; k < n_some; k++) {
        uint which = min(uint((k + lift) * gap), n_all - 1);
        LightRec* q = lamp_of(f, lamps, which);
        float3 d = q.pos - at;
        float d2 = dot(d, d), nl = dot(n, d) / sqrt(d2);
        if (nl <= 0) continue;
        float3 e = lamp_light(q, d / sqrt(d2), d2) * nl / PI;
        float w = luma(e);
        if (w <= 0) continue;
        total += w;
        sum += e;
        float share = w / total;
        if (pick < share) { chosen = which; pick /= share; } else pick = (pick - share) / (1 - share);
    }
    if (chosen == 0xffffffff) return far;
    LightRec* q = lamp_of(f, lamps, chosen);
    float3 d = q.pos - at;
    float len = length(d);
    return far + sum * gap * clear_way(at + n * 0.03, d / len, lamp_reach(q, len), MASK_ALL);
}

float3 key_of(FrameData* f) { return f.sun_dir.y < -0.12 ? f.moon_dir : f.sun_dir; }
// A ray that leaves downwards found no ground: it began under it, as where a tyre sinks in, or beyond the city. Little light comes from there.
float3 sky_from(FrameData* f, float3 d) { return (f.flags & FLAG_FURNACE) != 0 ? 1000 : sky_light(float3(d.x, max(d.y, 0), d.z), f.sun_dir) * lerp(0.1, 1, smoothstep(-0.12, 0, d.y)); }
