// Smoke, spray, dust, sparks, leaves, exhaust, rain and tyre marks. Moved by a compute pass, drawn as cards over the lit picture.
#include "../light/light.slang"
//# pipe particle_step compute=particle_step
//# pipe particles vert=particle_vert frag=particle_frag color=RGBA16F blend=PREMULTIPLIED
//# pipe rain vert=rain_vert frag=rain_frag color=RGBA16F blend=PREMULTIPLIED
//# pipe splash vert=splash_vert frag=rain_frag color=RGBA16F blend=PREMULTIPLIED
//# pipe trails vert=trail_vert frag=trail_frag color=RGBA16F depth=D32F test=GREATER_EQUAL blend=PREMULTIPLIED

static const uint PARTICLES = 16384;
static const uint SMOKE = 0, SPRAY = 1, DUST = 2, SPARK = 3, LEAF = 4, EXHAUST = 5, STEAM = 6, WATER = 7;
static const float2 CORNER[6] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(-1, 1), float2(1, -1), float2(1, 1) };
float dice(uint seed, uint k) { return (hash(seed * 31 + k * 7919) & 0xffff) / 65535.0; }
float3 dice3(uint seed, uint k) { return float3(dice(seed, k), dice(seed, k + 1), dice(seed, k + 2)) * 2 - 1; }

[shader("compute")] [numthreads(64, 1, 1)]
void particle_step(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    Fx* q = fx_of(f);
    Particle* p = q.particles + id.x;
    if (pc.a.x != 0) { p.life = 0; p.age = 0; return; }
    for (uint i = 0; i < q.spawn_count; i++) {
        Spawn s = q.spawns[i];
        float given = (s.kind >> 16) * 0.001;
        s.kind &= 0xffff;
        uint k = (id.x - s.first) % PARTICLES;
        if (k >= s.count) continue;
        uint seed = hash(id.x + f.frame * PARTICLES);
        float3 r = dice3(seed, 1), v = dice3(seed, 5);
        float life = s.kind == SMOKE ? 2.6 : s.kind == SPRAY ? 0.8 : s.kind == DUST ? 1.8 : s.kind == SPARK ? 0.55 : s.kind == LEAF ? 4 : s.kind == STEAM ? 0.9 : 1.1;
        float spread = s.kind == SPARK ? 3.2 : s.kind == SPRAY ? 0.9 : s.kind == LEAF ? 1.2 : s.kind == STEAM ? 0.012 : 0.35;
        p.pos = s.pos + r * s.size * 0.5;
        p.vel = s.vel * (0.7 + 0.6 * dice(seed, 9)) + v * spread;
        // Born all through the picture's time.
        p.pos += s.vel * f.dt * dice(seed, 11);
        p.age = 0;
        p.life = life * (0.6 + 0.8 * dice(seed, 12));
        p.size = s.size * (0.7 + 0.6 * dice(seed, 13));
        if (s.kind == WATER) {
            // A jet holds together: its drops differ by a few hundredths and spread as they go. They leave at even times, or a thin
            // jet would have gaps, and each gap would wipe its past out of the picture.
            float late = f.dt * (k + 0.35 + 0.3 * dice(seed, 11)) / s.count;
            p.vel = s.vel * (0.985 + 0.03 * dice(seed, 9)) + v * 0.05;
            p.pos = s.pos + r * s.size * 0.6 + p.vel * late;
            p.vel.y -= 9.8 * late;
            p.life = given * (0.98 + 0.04 * dice(seed, 12));
        }
        p.kind = s.kind;
        p.seed = seed;
        p.spin = dice(seed, 14) * 6.28;
        return;
    }
    if (p.age >= p.life) return;
    float dt = f.dt;
    p.age += dt;
    uint kind = p.kind;
    if (kind == WATER) {
        p.pos += p.vel * dt - float3(0, 4.9 * dt * dt, 0);
        p.vel.y -= 9.8 * dt;
        // Where it strikes, some of it jumps up as fine spray.
        if (p.age >= p.life && dice(p.seed, 15) < 0.22) {
            p.kind = SPRAY; p.age = 0; p.life = 0.35 + 0.25 * dice(p.seed, 16); p.size *= 2.2;
            p.vel = dice3(p.seed, 17) * float3(0.5, 0.3, 0.5) + float3(0, 0.9, 0);
        }
        return;
    }
    float3 wind = float3(q.wind.x, 0, q.wind.y) * 0.45;
    float drag = kind == SPARK ? 0.6 : kind == SPRAY ? 2.2 : kind == LEAF ? 2.4 : 1.7, fall = kind == SPARK ? -9.8 : kind == SPRAY ? -3.2 : kind == LEAF ? -1.9 : kind == DUST ? -0.15 : kind == STEAM ? 0.10 : 0.35;
    // A cup steams in a room, where no wind goes: a wisp of a hand's height that wavers.
    float3 air = kind == STEAM ? 0 : wind;
    if (kind == LEAF) { float a = p.spin + p.age * 3.1; air += float3(cos(a), 0.4 * sin(a * 1.7), sin(a)) * 1.1; }
    else if (kind == STEAM) air = float3(sin(f.seconds * 1.7 + p.pos.y * 34), 0, cos(f.seconds * 1.3 + p.pos.y * 29)) * 0.025;
    else if (kind != SPARK) { float3 w = (p.pos + f.seconds * 0.2) * 1.3; air += float3(sin(w.y + w.z), sin(w.x) * 0.4, cos(w.x + w.y)) * 0.35; }
    p.vel = lerp(p.vel, air, 1 - exp(-drag * dt)) + float3(0, fall * dt, 0);
    float3 next = p.pos + p.vel * dt;
    // Sparks, drops and leaves bounce off what the picture shows.
    if (kind == SPARK || kind == LEAF || kind == SPRAY) {
        float4 c = mul(f.clip_from_rel_flat, float4(next - f.eye, 1));
        float2 uv = c.xy / c.w * 0.5 + 0.5;
        if (c.w > 0 && all(uv > 0) && all(uv < 1)) {
            float d = tex2d[IMG_DEPTH][uint2(uv * f.size)].r, there = f.near / max(d, 1e-7);
            if (d > 0 && c.w > there && c.w < there + 0.4) {
                if (kind == SPRAY) p.age = p.life;
                if (kind == LEAF) { p.vel = 0; next = p.pos; }
                if (kind == SPARK) { p.vel.y = abs(p.vel.y) * 0.4; p.vel.xz *= 0.6; next = p.pos; }
            }
        }
    }
    p.pos = next;
}

struct V { float4 pos: SV_Position; float2 uv: UV; float4 colour: COLOR; nointerpolation uint kind: KIND; nointerpolation float2 depth: DEPTH; };
V nothing() { V o; o.pos = float4(0, 0, -1, 1); o.uv = 0; o.colour = 0; o.kind = 0; o.depth = 0; return o; }

// Light that a small ball of mist or a card gets: sun, sky and lamps.
float3 mist_light(FrameData* f, float3 p, float forward) {
    float3 key = f.sun_dir.y < -0.12 ? f.moon_dir : f.sun_dir, uvz;
    uint k = cascade_of(f, p, uvz);
    float sun = k == CASCADES ? 1 : tex_layers[IMG_SHADOW].SampleCmpLevelZero(compare[SHADOW_BORDER], float3(uvz.xy, still_layer(f, k)), uvz.z);
    float c = dot(normalize(p), key);
    float3 l = f.sky.sun * sun * cloud_shade(f, p) * lerp(1 / (4 * PI), 0.5 * phase_mie(c) + 0.5 / (4 * PI), forward) + irradiance(f.sky, float3(0, 1, 0)) * 0.12;
    uint* cell = grid_at(f, f.eye + p);
    if (cell != nullptr) for (uint i = 0; i < cell[0]; i++) {
        LightRec* n = f.lights + cell[i + 1];
        float3 o = n.pos - f.eye - p;
        float d2 = dot(o, o);
        if (d2 < n.range * n.range) l += lamp_light(n, o / sqrt(max(d2, 1e-4)), max(d2, 0.5)) / (4 * PI);
    }
    return l;
}

// a.x: 0 all, 1 without the water of jets, 2 that water alone, for the picture that `final` lays over the filtered one: it does not shake
// from frame to frame.
[shader("vertex")]
V particle_vert(uint i: SV_VulkanVertexID) {
    FrameData* f = pc.f;
    Particle p = fx_of(f).particles[i / 6];
    if (p.age >= p.life || p.life <= 0) return nothing();
    if (pc.a.x != 0 && (p.kind == WATER) != (pc.a.x == 2)) return nothing();
    float2 c = CORNER[i % 6];
    float3 at = p.pos - f.eye;
    float t = p.age / p.life, z = dot(at, f.ahead);
    if (z < 0.15) return nothing();
    V o;
    o.kind = p.kind;
    o.uv = c;
    float3 x = f.right, y = f.up;
    float size = p.size;
    if (p.kind == SPARK) {
        // As long as the shutter is open.
        float3 v = p.vel - f.eye_step / max(f.dt, 1e-3), side = normalize(cross(v, at) + 1e-6);
        x = side; y = normalize(v + 1e-6);
        at += y * c.y * (length(v) * 0.006 + size) + x * c.x * max(size * 0.25, z / (f.focal_y * f.size.y) * 1.2);
        o.colour = float4(float3(1, 0.42 - 0.25 * t, 0.10 * (1 - t)) * 60000 * (1 - t) * (1 - t), 0);
    } else if (p.kind == WATER) {
        // Long enough to run into the next one, or a jet is a row of dashes; never thinner than a pixel, and then the paler.
        // The eye's own way counts for a shutter's time only: a lens that swings round a tap would open its jet to a fan.
        float3 v = p.vel * 0.042 - f.eye_step / max(f.dt, 1e-3) * 0.006, along = normalize(v + 1e-6), side = normalize(cross(along, at) + 1e-6);
        float wide = max(size, z / (f.focal_y * f.size.y) * 1.2);
        float3 l = mist_light(f, at, 1) * 2.4 + sky_light(normalize(float3(at.x, abs(at.y) + 2, at.z)), f.sun_dir) * 0.8;
        o.colour = float4(l, lerp(0.08, 0.34, dice(p.seed, 5) * dice(p.seed, 6)) * size / wide * saturate((1 - t) * 20) * saturate((z - 0.3) / 0.7));
        at += along * c.y * (length(v) + size) + side * c.x * wide;
        size = wide;
    } else if (p.kind == LEAF) {
        float a = p.spin + p.age * 4, b = p.spin * 1.7 + p.age * 5.3;
        x = float3(cos(a), sin(b) * 0.5, sin(a)); y = normalize(cross(x, float3(sin(b), 1, cos(b))));
        at += x * c.x * size + y * c.y * size * 0.8;
        float3 tone = lerp(float3(0.30, 0.17, 0.035), float3(0.16, 0.075, 0.025), dice(p.seed, 3));
        o.colour = float4(tone * mist_light(f, at, 0) * 2.2, saturate((1 - t) * 6));
    } else {
        float grow = p.kind == SMOKE ? 1 + 6 * sqrt(t) : p.kind == SPRAY ? 1.5 + 9 * t : p.kind == DUST ? 1 + 5 * sqrt(t) : p.kind == STEAM ? 1 + 1.6 * t : 1 + 7 * sqrt(t);
        float a = p.spin + p.age * (dice(p.seed, 4) - 0.5);
        float2 r = float2(c.x * cos(a) - c.y * sin(a), c.x * sin(a) + c.y * cos(a));
        size *= grow;
        at += (x * r.x + y * r.y) * size;
        float dense = p.kind == SMOKE ? 0.42 : p.kind == SPRAY ? 0.12 : p.kind == DUST ? 0.22 : p.kind == STEAM ? 0.035 : 0.10;
        float3 tone = p.kind == DUST ? float3(0.52, 0.44, 0.33) : p.kind == SPRAY ? float3(0.85, 0.9, 0.95) : p.kind == STEAM ? float3(0.52, 0.48, 0.44) : 0.86; // a cup steams under a roof
        float alpha = dense * saturate(t * 12) * pow(1 - t, 1.4);
        // A card right in front of the eye would fill the picture.
        alpha *= p.kind == STEAM ? saturate((z - 0.2) / 0.3) : saturate((z - 0.5) / 1.5);
        o.colour = float4(tone * mist_light(f, p.pos - f.eye, 1) * 2.6, alpha);
    }
    o.colour.rgb *= f.exposure.now;
    o.pos = mul(pc.a.x == 2 ? f.clip_from_rel_flat : f.clip_from_rel, float4(at, 1));
    o.depth = float2(dot(at, f.ahead), max(size, 0.02));
    return o;
}

float behind(V v, FrameData* f) {
    float d = tex2d[IMG_DEPTH][uint2(v.pos.xy)].r, there = d > 0 ? f.near / d : 1e6;
    return saturate((there - f.near / max(v.pos.z, 1e-7)) / (v.depth.y * 0.7));
}

[shader("fragment")]
float4 particle_frag(V v): SV_Target {
    FrameData* f = pc.f;
    float r = dot(v.uv, v.uv), a = v.colour.a * behind(v, f);
    if (v.kind == SPARK) return float4(min(v.colour.rgb * saturate(1 - abs(v.uv.x)) * saturate(1 - v.uv.y * v.uv.y) * step(0.01, behind(v, f)), 60000), 0);
    if (v.kind == LEAF) { float w = abs(v.uv.y) + v.uv.x * v.uv.x * 0.9 + 0.12 * sin(v.uv.x * 14); if (w > 0.85) discard; a = v.colour.a * step(0.01, a); return float4(v.colour.rgb * a, a); }
    if (v.kind == WATER) { a = v.colour.a * step(0.01, behind(v, f)) * (1 - v.uv.x * v.uv.x) * (1 - v.uv.y * v.uv.y); return float4(v.colour.rgb * a, a); }
    if (r > 1) discard;
    float n = tex3d[FX_NOISE].SampleLevel(samplers[WRAP], float3(v.uv * 0.16, v.depth.x * 0.03 + v.colour.a), 0).r;
    a *= (1 - r) * (1 - r) * saturate(0.35 + 1.5 * n);
    return float4(v.colour.rgb * a, a);
}

// ---- Rain ----
static const float3 RAIN_BOX = float3(26, 14, 26);

[shader("vertex")]
V rain_vert(uint i: SV_VulkanVertexID) {
    FrameData* f = pc.f;
    Fx* q = fx_of(f);
    uint k = i / 6;
    float2 c = CORNER[i % 6];
    float3 v = float3(q.wind.x * 0.8, -7.2 - 1.8 * dice(k, 4), q.wind.y * 0.8), base = float3(dice(k, 1), dice(k, 2), dice(k, 3));
    // The box travels with the eye, the drops do not.
    float3 at = (frac(base + frac(v * f.seconds / RAIN_BOX) - frac(f.eye / RAIN_BOX)) - 0.5) * RAIN_BOX;
    at += f.ahead * float3(1, 0.3, 1) * 9;
    float z = dot(at, f.ahead);
    // Inside a cabin the lens has a roof over it that moves with it (`Look.cabin`).
    if (z < 0.4 || q.wet_lens < 0 && length(at) < -q.wet_lens || open_sky(f, f.eye + at) < 0.5) return nothing();
    float3 rel = v - f.eye_step / max(f.dt, 1e-3), along = normalize(rel), side = normalize(cross(rel, at));
    float wide = max(0.0009, z / (f.focal_y * f.size.y) * 1.3);
    float shown = 0.0009 / wide;
    float3 key = f.sun_dir.y < -0.12 ? f.moon_dir : f.sun_dir;
    V o;
    o.kind = 0;
    o.uv = c;
    float3 l = mist_light(f, at, 1) * 3.2 + sky_light(normalize(float3(at.x, abs(at.y) + 2, at.z)), f.sun_dir) * 1.0;
    o.colour = float4(l * f.exposure.now, 0.30 * shown * saturate((z - 0.6) / 2.5) * saturate((13 + 9 - z) / 6));
    at += along * c.y * length(rel) * (0.010 + 0.008 * dice(k, 5)) + side * c.x * wide;
    o.pos = mul(f.clip_from_rel, float4(at, 1));
    o.depth = float2(z, 0.05);
    return o;
}
[shader("fragment")]
float4 rain_frag(V v): SV_Target {
    // A splash: the ring that runs out over the wet ground, thicker on one side than on the other.
    if (v.kind == 1) {
        float r = length(v.uv), k = (r - 0.72) / 0.17;
        if (r > 1) discard;
        float a = v.colour.a * exp(-k * k) * (0.65 + 0.35 * sin(atan2(v.uv.y, v.uv.x) + v.depth.y));
        return float4(v.colour.rgb * a, a);
    }
    if (v.kind == 2) { float a = v.colour.a * saturate(1.3 - dot(v.uv, v.uv) * 1.3); return float4(v.colour.rgb * a, a); }
    float a = v.colour.a * (1 - abs(v.uv.x)) * (1 - v.uv.y * v.uv.y) * behind(v, pc.f);
    return float4(v.colour.rgb * a, a);
}

// Drops that burst on level ground within some 12 m: of four cards one is the ring and three are droplets thrown up by it.
// Each stays at its place in the world while it lasts. Farther off only the ripples in the puddles' normals show the rain.
static const float SPLASH_FAR = 12;
[shader("vertex")]
V splash_vert(uint i: SV_VulkanVertexID) {
    FrameData* f = pc.f;
    uint k = i / 24, part = i / 6 % 4;
    float2 c = CORNER[i % 6];
    float life = 0.13 + 0.12 * dice(k, 3), time = f.seconds / life + dice(k, 4), t = frac(time);
    uint seed = hash(k + 7919 * uint(int(floor(time)) & 0xffff));
    // Two drops of three fall close by, where they are seen.
    float box = k % 3 == 0 ? SPLASH_FAR * 2 : 9;
    float2 base = float2(dice(seed, 1), dice(seed, 2)), w = (floor(f.eye.xz / box - base + 0.5) + base) * box;
    // The cover map knows the height of what the drop meets, the picture the exact place.
    uint2 m = uint2(int2(floor(w / 0.25))) & (COVER_SIDE - 1);
    float3 at = float3(w.x, f.light.cover[m.y * COVER_SIDE + m.x], w.y) - f.eye;
    float4 q = mul(f.clip_from_rel, float4(at, 1));
    float2 uv = q.xy / max(q.w, 1e-3) * 0.5 + 0.5;
    if (!(q.w > 0.8 && q.w < SPLASH_FAR) || any(uv <= 0) || any(uv >= 1)) return nothing();
    uint2 p = uint2(uv * f.size);
    float d = tex2d[IMG_DEPTH][p].r;
    if (d <= 0) return nothing();
    float3 there = rel_at(f, (p + 0.5) / f.size, d);
    if (length(there - at) > 0.35 || unpack(p).normal.y < 0.8) return nothing();
    at = there;
    float z = dot(at, f.ahead), shown = saturate((z - 0.8) / 0.8) * saturate((SPLASH_FAR - z) / 5), px = z * 2 / (f.focal_y * f.size.y), big = 0.45 + dice(seed, 5) * dice(seed, 6) * 1.6;
    V o;
    o.uv = c;
    float3 light = (mist_light(f, at, 1) + sky_light(normalize(float3(at.x, abs(at.y) + 3, at.z)), f.sun_dir) * 0.8) * f.exposure.now;
    if (part == 0) {
        o.kind = 1;
        float size = max((0.008 + 0.034 * sqrt(t)) * big, px);
        o.colour = float4(light, 0.17 * (1 - t) * (1 - t) * shown);
        at += float3(c.x, 0, c.y) * size;
        at *= 1 - 0.006 / max(length(at), 1);
        o.depth = float2(z, dice(seed, 7) * 6.28);
    } else {
        o.kind = 2;
        float3 v = dice3(seed, 10 + part * 5);
        v = float3(v.x * 0.35, 0.45 + 0.35 * v.y, v.z * 0.35) * (0.6 + 0.5 * big);
        float s = t * life;
        at += v * s + float3(0, -4.9 * s * s, 0);
        // Under a pixel a droplet keeps a pixel's size and gives off light by its share of it.
        float size = 0.0011 + 0.0009 * dice(seed, 30 + part), wide = max(size, px * 0.55);
        o.colour = float4(light, 0.42 * size * size / (wide * wide) * saturate((1 - t) * 3) * shown);
        at += (f.right * c.x + f.up * c.y * 1.4) * wide;
        o.depth = float2(z, 0.02);
    }
    o.pos = mul(f.clip_from_rel, float4(at, 1));
    return o;
}

// ---- Tyre marks ----
struct T { float4 pos: SV_Position; float2 uv: UV; float strength: STRENGTH; };
[shader("vertex")]
T trail_vert(uint i: SV_VulkanVertexID) {
    FrameData* f = pc.f;
    float2 c = CORNER[i % 6];
    TrailRec r = fx_of(f).trails[i / 6 * 2 + (c.y > 0 ? 1 : 0)];
    float3 at = r.pos + r.side * c.x - f.eye;
    // Lifted towards the eye, so that it lies on uneven stone.
    at *= 1 - 0.02 / max(length(at), 1);
    at.y += 0.004;
    T o;
    o.pos = mul(f.clip_from_rel, float4(at, 1));
    o.uv = float2(c.x, dot(r.pos.xz, float2(1, 1)));
    o.strength = r.strength;
    return o;
}
[shader("fragment")]
float4 trail_frag(T v): SV_Target {
    float tread = 0.75 + 0.25 * cos(v.uv.x * 14), grit = 0.7 + 0.6 * far_blobs(float2(v.uv.x * 5, v.uv.y * 24));
    return float4(0, 0, 0, saturate(v.strength * 0.62 * tread * grit * smoothstep(1, 0.8, abs(v.uv.x)) * (1 - 0.6 * pc.f.wet)));
}
