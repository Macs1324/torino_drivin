#define HAVE_CASCADES
#define HAVE_RAYS
#include "probe.slang"
#include "../material/kinds.slang"
//# pipe shade_sky compute=shade_sky
//# pipe shade_land compute=shade_land
//# pipe shade compute=shade
//# pipe glass mesh=mesh_glass frag=frag_glass color=RGBA16F depth=D32F test=GREATER_EQUAL blend=GLASS

// Stars down to what a town leaves, fixed to the sky's own turn.
float3 stars(FrameData* f, float3 d) {
    float dark = saturate(-f.sun_dir.y * 8 - 0.7);
    if (dark <= 0 || d.y < 0.02) return 0;
    float a = atan2(f.sun_dir.y, f.sun_dir.x), c = cos(a), s = sin(a);
    float3 q = float3(d.x * c + d.y * s, d.y * c - d.x * s, d.z), w = abs(q);
    uint side = w.x > w.y && w.x > w.z ? 0 : w.y > w.z ? 1 : 2;
    float2 p = side == 0 ? q.yz / q.x : side == 1 ? q.xz / q.y : q.xy / q.z;
    p = p * 90;
    uint h = hash(uint(int(floor(p.x))) * 7919 ^ hash(uint(int(floor(p.y))) + side * 77));
    if ((h & 7) != 0) return 0;
    float2 o = frac(p) - (0.2 + 0.6 * float2(h >> 8 & 255, h >> 16 & 255) / 255);
    float m = (h >> 24) / 255.0;
    return lerp(float3(1, 0.8, 0.6), float3(0.7, 0.85, 1), frac(m * 7)) * 2.2 * pow(m, 7) * exp(-dot(o, o) * 900) * dark * smoothstep(0.02, 0.4, d.y);
}

// What a wire thinner than a pixel leaves to see: the sky, or what the last picture showed beside it. In this frame's exposure.
float3 beside(FrameData* f, uint2 p, float2 uv) {
    int2 best = int2(p);
    float far = 1e9;
    for (uint i = 0; i < 8; i++) {
        float a = i * PI / 4;
        int2 q = clamp(int2(p) + int2(round(float2(cos(a), sin(a)) * 3)), 0, int2(f.size) - 1);
        float d = tex2d[IMG_DEPTH][q].r;
        if (d < far && uint(round(tex2d[IMG_GB2][q].a * 255)) != 6) { far = d; best = q; }
    }
    float3 sky = through_mist(f, sky_light(ray_at(f, uv), f.sun_dir), uv) * f.exposure.now;
    if (far == 0 || pc.a.x == 0) return sky;
    float2 old = (best + 0.5) / f.size + tex2d[IMG_MOTION][best].rg;
    return all(old > 0) && all(old < 1) ? tex2d[pc.a.x].SampleLevel(samplers[CLAMP], old, 0).rgb * f.exposure.ratio : sky;
}

// Lamps of the banks and the bridge in the river: long streaks that the waves break. All of them by their highlight, and the ways
// of the two brightest are looked at for the whole sum.
float3 river_lamps(FrameData* f, Surface s, float3 p) {
    float3 v = normalize(-p), sum = 0, to_first = 0, to_second = 0;
    float a = max(s.rough * s.rough, 0.004), nv = max(dot(s.normal, v), 0.02), all = 0, most = 0, next = 0, reach = 0, reach2 = 0;
    for (uint i = 0; i < min(f.light.river_count, 64); i++) {
        LightRec* q = f.lights + f.light_count + i;
        float3 d = q.pos - f.eye - p;
        float d2 = max(dot(d, d), 1), far = sqrt(d2);
        float3 l = d / far, h = v + l;
        float nl = dot(s.normal, l), up = dot(s.normal, h), size = dot(h, h);
        // Most lamps glint elsewhere. The lobe has a long tail and a lamp is bright: only a hundred-thousandth is too little to see.
        if (nl <= 0 || size - up * up > 320 * a * a * size) continue;
        h /= sqrt(size);
        float cone = q.kind == 0 ? 1 : 0.25 + 1.5 * saturate(l.y);
        float k = ggx_d(saturate(dot(s.normal, h)), a) * ggx_v(nl, nv, a) * nl * fresnel(float3(0.02), saturate(dot(v, h))).g * q.lumens / (4 * PI * d2) * cone;
        sum += k * float3(q.tint & 1023, q.tint >> 10 & 1023, q.tint >> 20) * (4.0 / 1023);
        all += k;
        if (k > most) { to_second = to_first; next = most; reach2 = reach; to_first = l; most = k; reach = far; }
        else if (k > next) { to_second = l; next = k; reach2 = far; }
    }
    // What nobody would see needs no ray.
    sum *= smoothstep(0.002, 0.006, all * f.exposure.now);
    if (all * f.exposure.now <= 0.002 || reach < 2) return 0;
    // The two brightest get a ray each and the rest goes with them. One lamp by chance would leave grain at the rim of every streak.
    float3 from = f.eye + p + float3(0, 0.15, 0);
    float one = clear_way(from, to_first, reach - 1.5, MASK_FIXED), two = next > most * 0.05 && reach2 > 2 ? clear_way(from, to_second, reach2 - 1.5, MASK_FIXED) : one;
    return sum * (one * most + two * next) / (most + next);
}

// By night no paving and no wall a body stands before sends back enough to read it by, though the eye does find it: people near a camera get
// what a film would lend them, soft, from beside the lens and above, in the colour of the light around them. It is measured against the picture, so
// a face in a talk never falls under its floor, and `film_light` gives way to every light that is there.
float3 film_light(FrameData* f, float3 p, float3 n, Around around, float ao, bool body) {
    float dark = saturate((-0.02 - f.sun_dir.y) * 9), away = length(p);
    if (dark <= 0) return 0;
    float much = max(CROWD_FILL * lerp(1, 0.4, smoothstep(12, 45, away)), f.fill * smoothstep(6, 3.5, away));
    // In a talk shot some of it falls on what they stand at: a fountain, a counter, a door.
    if (!body) much = 0.26 * saturate(f.fill * 1.8 - 0.8) * smoothstep(4.5, 2.2, away);
    if (much <= 0) return 0;
    float3 from = normalize(f.up * 0.75 - f.ahead * 0.55 - f.right * 0.55), hue = clamp(around.light / max(luma(around.light), 1e-6), 0.4, 1.8);
    float turn = dot(n, from) * 0.5 + 0.5;
    return lerp(hue, kelvin(3400), 0.6) * (much * dark * (0.18 + 0.82 * turn * turn) * (0.4 + 0.6 * ao) * FILL_LIGHT / f.exposure.now);
}
static const float CROWD_FILL = 0.17, FILL_LIGHT = 1.3;

// One pixel of a tile that holds nothing but the kinds `K`: see material/kinds.slang.
void shade_as<let K: uint>(uint2 at) {
    FrameData* f = pc.f;
    uint3 id = uint3(at, 0);
    if (any(id.xy >= f.size)) return;
    float2 uv = (id.xy + 0.5) / f.size;
    float d = tex2d[IMG_DEPTH][id.xy].r;
    float3 c;
    // Alpha tells the temporal filter where the shadow of something that moves lies. Panes add what they cover: `final` finds that above 1.
    float passing = 0;
    if (K == K_SKY || (K & K_SKY) != 0 && d == 0) {
        float3 ray = ray_at(f, uv);
        float4 over = clouds(ray, true);
        c = sky_clear(ray, f.sun_dir) * over.a + over.rgb;
        float3 disc = sun_through(GROUND + 0.24, f.sun_dir.y) * f.sun_colour / (2 * PI * (1 - f.cos_sun));
        // Soft at the rim, and never so bright that the temporal filter keeps it for seconds.
        c += min(disc, 5e7) * smoothstep(f.cos_sun - 2e-6, f.cos_sun + 2e-6, dot(ray, f.sun_dir)) * over.a * over.a;
        c += 2500 * smoothstep(0.99998, 0.999985, dot(ray, f.moon_dir)) * over.a * over.a * (1 - smoothstep(0.55, 0.85, fx_of(f).cover));
        c += stars(f, ray) * over.a;
        c = through_mist(f, c, uv);
        if ((f.flags & FLAG_FURNACE) != 0) c = 1000;
    } else {
        float3 p = rel_at(f, uv, d);
        Surface s = unpack(id.xy);
        float share = 1;
        bool wire = (K & K_RARE) != 0 && s.model == 6;
        // A wire is too thin to show its roundness: one mean light along it, or its strands glitter as dots.
        if (wire) { share = s.occlusion; s.occlusion = 1; s.model = 0; s.metal = 0; s.coat = 0; s.rough = 0.9; s.normal = normalize(float3(-p.x, abs(p.y) * 0.3 + length(p) * 0.4, -p.z)); }
        float ao = (f.flags & FLAG_NO_AO) != 0 ? 1 : tex2d[IMG_AO][id.xy].r;
        Around around = around_at(f, id.xy, p, s.normal);
        // The mirror rays know no people: past his own forehead somebody's brows and the side of his nose would mirror the open sky, in white grain.
        bool body = false;
        if ((K & K_THING) != 0) {
            uint vis = tex_u[IMG_VIS][id.xy], who = vis == 0xffffffff ? 0 : f.visible[vis >> 6].instance;
            body = who >= f.static_count && (f.instances[who].flags & DYN_SKIN) != 0;
        }
        if (body && around.mirror.r >= 0 && s.coat == 0) around.mirror = -1;
        // In a cab or a tram the rays for the light of the sky find every nook already, and a slice as wide as the screen brings streaks.
        if (dot(p, f.ahead) < 14) {
            uint vis = tex_u[IMG_VIS][id.xy], who = vis == 0xffffffff ? 0 : f.visible[vis >> 6].instance;
            if (who >= f.static_count && (f.instances[who].flags & DYN_SKIN) == 0) ao = lerp(1, ao, 0.35);
        }
        float3 lent = body || f.fill > 0.5 ? film_light(f, p, s.normal, around, ao * s.occlusion, body) : 0;
        Lit lit = light_up(f, s, p, flat_normal(f, id.xy, d, p, s.normal), ao, id.xy, around, body);
        c = lit.colour;
        // Dark skin and dark hair send back a tenth of it and would stay a hole in the picture: a film gives them more.
        if (s.model == 7 || s.model == 8) lent *= lerp(2.2, 1, saturate(luma(s.base) * 5));
        if (lent.g > 0) c += lent * (s.base + 0.015) / (1 + luma(c) / max(luma(lent) * max(luma(s.base), 0.03), 1e-6));
        // Whoever stands near keeps a faint edge of sky at night, or a dark coat is lost before dark trees.
        float night = night_lift(f) - 1;
        if ((K & K_THING) != 0 && night > 0 && dot(p, f.ahead) < 12) {
            uint vis = tex_u[IMG_VIS][id.xy];
            uint who = vis == 0xffffffff ? 0 : f.visible[vis >> 6].instance;
            if (who >= f.static_count && (f.instances[who].flags & DYN_SKIN) != 0) {
                float rim = pow(1 - saturate(dot(s.normal, normalize(-p))), 3) * smoothstep(12, 6, dot(p, f.ahead));
                c += irradiance(f.sky, float3(0, 1, 0)) * rim * night * 0.2 * smoothstep(2.5, 0.8, f.exposure.ev) * (0.4 + 0.6 * ao);
            }
        }
        passing = lit.passing;
        if ((K & K_WATER) != 0 && s.model == 5 && s.normal.y > 0.7 && f.light.river_count > 0) c += river_lamps(f, s, p);
        if ((f.flags & FLAG_FURNACE) == 0) c = through_air(f, c, uv, length(p));
        // By night a lamp would light the few metres beside it, and the wire would hang over the street in pieces: it stays dark from end to end.
        if (wire) c *= lerp(1, 0.1, dusk(f));
        if ((K & K_RARE) != 0 && share < 1) c = lerp(beside(f, id.xy, uv) / f.exposure.now, c, share);
    }
    rw2d[IMG_LIT][id.xy] = float4(min(c * f.exposure.now, 60000), 1 - passing);
}

[shader("compute")] [numthreads(8, 8, 1)] void shade_sky(uint3 g: SV_GroupID, uint3 l: SV_GroupThreadID) { uint2 t; if (tile_at(g.xy, t)) shade_as<K_SKY>(t * 8 + l.xy); }
// Neither water nor wires: no rays, and no looking about for what is behind a wire.
[shader("compute")] [numthreads(8, 8, 1)] void shade_land(uint3 g: SV_GroupID, uint3 l: SV_GroupThreadID) { uint2 t; if (tile_at(g.xy, t)) shade_as<K_ALL & ~(K_WATER | K_RARE)>(t * 8 + l.xy); }
[shader("compute")] [numthreads(8, 8, 1)] void shade(uint3 g: SV_GroupID, uint3 l: SV_GroupThreadID) { uint2 t; if (tile_at(g.xy, t)) shade_as<K_ALL>(t * 8 + l.xy); }

struct V { float4 pos: SV_Position; float3 at: AT; float3 normal: NORMAL; float2 uv: UV; float3 local: LOCAL; };
struct P { nointerpolation uint entry: ENTRY; };

[shader("mesh")] [numthreads(64, 1, 1)] [outputtopology("triangle")]
void mesh_glass(uint3 g: SV_GroupID, uint i: SV_GroupIndex, OutputVertices<V, 64> v, OutputIndices<uint3, 64> t, OutputPrimitives<P, 64> p) {
    FrameData* f = pc.f;
    uint n = g.x + g.y * 64, entry = region_base(3) + n;
    bool live = n < min(f.cull.visible[3], region_cap(3));
    Visible e = f.visible[live ? entry : region_base(3)];
    GpuMeshlet* m = f.meshlets + (live ? e.meshlet & MESHLET_MASK : 0);
    uint verts = live ? m.counts & 255 : 0, tris = live ? m.counts >> 8 & 255 : 0;
    SetMeshOutputCounts(verts, tris);
    if (i < verts) {
        GpuVertex k = f.vertices[m.vertex_off + i];
        Xform x = now_xform(f, e.instance);
        float3 l = vertex_pos(f.meshes + f.instances[e.instance].mesh, k), n = vertex_normal(k);
        v[i].local = l;
        deform(f, e.instance, m.vertex_off + i, false, l, n);
        float3 at = x.point(l);
        v[i].at = at;
        v[i].pos = mul(f.clip_from_rel, float4(at, 1));
        v[i].normal = x.normal(n);
        v[i].uv = vertex_uv(k);
    }
    if (i < tris) { uint k = f.triangles[m.tri_off + i]; t[i] = uint3(k, k >> 8, k >> 16) & 255; p[i].entry = entry; }
}

// A clear pane: it mirrors the sky and tints what is behind.
[shader("fragment")]
float4 frag_glass(V v, P p): SV_Target {
    FrameData* f = pc.f;
    Visible e = f.visible[p.entry];
    GpuMaterial m = f.materials[material_of(f, e.instance, f.meshlets + (e.meshlet & MESHLET_MASK))];
    float3 eye = normalize(-v.at), n = normalize(v.normal);
    bool within = dot(n, eye) < 0 && e.instance >= f.static_count;
    if (dot(n, eye) < 0) n = -n;
    float3 t = normalize(cross(n, float3(0.31, 0.02, 0.95))), b = cross(n, t);
    if (e.instance >= f.static_count) n = normalize(n + beads(f, v.local, n, t, b, length(v.at) * 2 / (f.focal_y * f.size.y), wiped(f.instances + e.instance, v.local)));
    float nv = saturate(dot(n, eye)), k = 0.04 + 0.96 * pow(1 - nv, 5);
    Surface s;
    s.base = 0; s.occlusion = 1; s.normal = n; s.rough = 0.05; s.metal = 0; s.coat = 0; s.emission = 0; s.model = 4;
    float3 key = f.sun_dir.y < -0.12 ? f.moon_dir : f.sun_dir;
    uint cascade;
    float passing;
    // One ray for what the pane mirrors. It strays by a few millimetres a metre, another way in every frame, or edges in the mirror stand as steps.
    // The panes of a car are bent and cut coarsely: what they mirror ends in a soft border, not in a torn line across a face behind them.
    // What drives by is a new picture every time, with no past to take the grain out: there a second ray goes the opposite way.
    bool drives = e.instance >= f.static_count;
    uint looks = drives && !within && length(prev_xform(f, e.instance).point(0) - now_xform(f, e.instance).point(0) - f.eye_step) > 0.004 ? 2 : 1;
    float2 stray = (spread_at(uint2(v.pos.xy), f.frame, 57) - 0.5) * (drives ? 0.014 : 0.006);
    float3 at = f.eye + v.at, seen = 0;
    // From the seat what a pane mirrors is dimmed to a sixteenth below, and unless it is seen at a slant only a twentieth of that comes back:
    // nothing that an eye could find, and the panes of a tram fill the picture. So the ray is sent at a slant only.
    float slant = within ? smoothstep(0.08, 0.16, k) : 1;
    if (slant > 0) for (uint i = 0; i < looks; i++) {
        float3 ray = normalize(reflect(-eye, n) + (t * stray.x + b * stray.y) * (i == 0 ? 1 : -1));
        Hit h = shoot(f, at + n * (drives ? 0.1 : 0.02), ray, 300, drives ? MASK_ALL : MASK_SHELL | MASK_MOVING, RAY_FLAG_CULL_BACK_FACING_TRIANGLES);
        seen += (h.found ? leaving_still(f, h, max(h.t * 0.004, 0.01)) : sky_from(f, ray)) / looks;
    }
    // Seen from the seat a pane mirrors the cabin, which lies in its own shade: the probes only know the light of the street.
    // What lies beyond the panes across comes through two of them, and its rims are grain against the street.
    if (within) seen *= 0.06 * slant;
    float3 c = seen * k;
    // Rays know small things only roughly, so a shop window leaves them out. It shows what is on sale: what it mirrors stays a hint, and dims the more the
    // brighter it is.
    if (e.instance < f.static_count) c = lerp(luma(c), c, 0.6) * 0.55 / (1 + 5 * luma(c) * f.exposure.now);
    if (dot(n, key) > 0) c += direct(s, eye, key, 0.04, 0, sun_shadow(f, v.at, n, v.pos.xy, cascade, passing)) * f.sky.sun;
    float3 tint = float3(m.tint[0], m.tint[1], m.tint[2]);
    if (m.albedo != 0) tint *= tex2d[NonUniformResourceIndex(m.albedo)].Sample(samplers[WRAP_ANISO], v.uv).rgb;
    // The slanting way through is longer.
    float pass = pow(saturate(luma(tint)), 1 / max(nv, 0.6)) * (1 - k);
    // The air in front of the pane covers what shines through it once only.
    float2 uv = v.pos.xy / f.size;
    c = through_air(f, c, uv, length(v.at)) - through_air(f, 0, uv, length(v.at)) * pass;
    return float4(min(c * f.exposure.now, 60000), 1 - pass);
}
