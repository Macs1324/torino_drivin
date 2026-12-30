// The sky's tables, its irradiance and its blurred reflections. All on the async queue.
#include "air.slang"
//# pipe sky_transmit compute=sky_transmit
//# pipe sky_multi compute=sky_multi
//# pipe sky_view compute=sky_view
//# pipe sky_aerial compute=sky_aerial
//# pipe sky_state compute=sky_state
//# pipe sky_spec compute=sky_spec

[shader("compute")] [numthreads(8, 8, 1)]
void sky_transmit(uint3 id: SV_DispatchThreadID) {
    float2 uv = (id.xy + 0.5) / float2(256, 64);
    float h = sqrt(TOP * TOP - GROUND * GROUND), rho = h * uv.y, rr = sqrt(rho * rho + GROUND * GROUND);
    float lo = TOP - rr, d = lo + uv.x * (rho + h - lo);
    float mu = d == 0 ? 1 : clamp((h * h - rho * rho - d * d) / (2 * rr * d), -1, 1);
    float3 sum = 0;
    for (uint i = 0; i < 40; i++) {
        float t = (i + 0.5) / 40 * d;
        sum += medium(sqrt(rr * rr + t * t + 2 * rr * t * mu) - GROUND, pc.f.haze).extinction;
    }
    rw2d[IMG_TRANSMIT][id.xy] = float4(exp(-sum * d / 40), 1);
}

// Light after two bounces and more, for unit sun.
[shader("compute")] [numthreads(8, 8, 1)]
void sky_multi(uint3 id: SV_DispatchThreadID) {
    float2 uv = (id.xy + 0.5) / 32;
    float smu = uv.x * 2 - 1, rr = GROUND + 0.01 + uv.y * (TOP - GROUND - 0.02);
    float3 sun = float3(sqrt(1 - smu * smu), smu, 0), lum = 0, fms = 0;
    for (uint k = 0; k < 64; k++) {
        float y = 1 - 2 * (k + 0.5) / 64, a = k * 2.399963, s = sqrt(1 - y * y);
        float3 d = float3(s * cos(a), y, s * sin(a));
        bool ground;
        float end = edge(rr, d.y, ground), dt = end / 20;
        float3 through = 1;
        for (uint i = 0; i < 20; i++) {
            float t = (i + 0.5) * dt, r = sqrt(rr * rr + t * t + 2 * rr * t * d.y);
            Medium m = medium(r - GROUND, pc.f.haze);
            float mu = (rr * smu + t * dot(d, sun)) / r;
            float3 scatter = m.rayleigh + m.mie, e = exp(-m.extinction * dt), w = through * (1 - e) / m.extinction;
            lum += w * scatter * sun_through(r, mu) / (4 * PI);
            fms += w * scatter / (4 * PI);
            through *= e;
        }
        if (ground) lum += through * sun_through(GROUND, smu) * saturate(smu) * 0.3 / PI;
    }
    lum *= 1.0 / 64;
    fms *= 4 * PI / 64;
    rw2d[IMG_MULTI][id.xy] = float4(lum / (1 - fms), 1);
}

static const float HEIGHT = 0.24;

[shader("compute")] [numthreads(8, 8, 1)]
void sky_view(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    float2 uv = (id.xy + 0.5) / float2(256, 160);
    float3 d = skyview_dir(uv, f.sun_dir), through;
    // Below the horizon the ground is drawn by the city; keep the horizon's own colour there.
    if (d.y < 0) d = normalize(float3(d.x, 0, d.z));
    float3 l = march(f, d, HEIGHT, 0, true, 32, through);
    // Air under a deck of cloud scatters less sun.
    l = through_deck(fx_of(f), l) * (1 - 0.72 * smoothstep(0.7, 1, fx_of(f).cover));
    // Night: airglow and the lights of the city.
    l += float3(0.76, 0.54, 0.36) * 0.22 * saturate(0.3 - f.sun_dir.y * 5) * (0.12 + 1.2 * exp(-7 * max(d.y, 0))) + float3(0.28, 0.42, 0.80) * lerp(0.002, 0.085, saturate(-f.sun_dir.y * 5 - 0.3));
    rw2d[IMG_SKYVIEW][id.xy] = float4(l, 1);
}

// Air between the eye and the scene. Slice z ends at 8 km * ((z + 1) / 32)^2.
[shader("compute")] [numthreads(8, 8, 1)]
void sky_aerial(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    float2 uv = (id.xy + 0.5) / 32;
    float3 d = normalize(f.ahead + f.right * (uv.x * 2 - 1) / f.focal_x + f.up * (1 - uv.y * 2) / f.focal_y), through;
    float k = (id.z + 1) / 32.0;
    float3 l = march(f, d, HEIGHT + f.eye.y / 1000, 8 * k * k, false, 6, through);
    rw3d[IMG_AERIAL][id] = float4(through_deck(fx_of(f), l) * (1 - 0.72 * smoothstep(0.7, 1, fx_of(f).cover)), dot(through, 1.0 / 3));
}

// Radiance from any direction, with the lit ground below.
float3 around(float3 d, float3 ground, float skyline) { return lerp(ground, sky_light(float3(d.x, max(d.y, 0), d.z), pc.f.sun_dir), smoothstep(-0.03, skyline, d.y)); }

// Many looks into the sky, shared out over a group: one thread alone would keep all that waits for the sky waiting for a millisecond.
static const uint LOOKS = 384, HANDS = 64;
groupshared float3 found[HANDS], bands[HANDS][9], floor_light;
groupshared float open_sun[HANDS];

[shader("compute")] [numthreads(HANDS, 1, 1)]
void sky_state(uint me: SV_GroupIndex) {
    FrameData* f = pc.f;
    SkyState* s = f.sky;
    bool furnace = (f.flags & FLAG_FURNACE) != 0;
    // Cloud shadow at the eye's neighbourhood, 600 m wide. Each place then takes its own share of it.
    open_sun[me] = 0;
    if (me < 16) { float a = me * 2.399963, r = 300 * sqrt((me + 0.5) / 16); open_sun[me] = cloud_sun(f, float3(r * cos(a), 0, r * sin(a))) / 16; }
    float3 part = 0;
    for (uint i = me; i < LOOKS; i += HANDS) {
        float y = (i + 0.5) / LOOKS, a = i * 2.399963, r = sqrt(1 - y * y);
        part += sky_light(float3(r * cos(a), y, r * sin(a)), f.sun_dir) * y;
    }
    found[me] = part;
    GroupMemoryBarrierWithGroupSync();
    if (me == 0) {
        float clear = 0;
        float3 down = 0;
        for (uint i = 0; i < 16; i++) clear += open_sun[i];
        for (uint i = 0; i < HANDS; i++) down += found[i];
        down *= 2 * PI / LOOKS;
        float3 sun = f.sun_dir.y < -0.12 ? MOON * saturate(f.moon_dir.y * 4) : f.sun_colour * sun_through(GROUND + HEIGHT, f.sun_dir.y), key = f.sun_dir.y < -0.12 ? f.moon_dir : f.sun_dir;
        // What comes through a deck comes from everywhere: it throws no shadow and draws no sun on the river.
        sun *= clear * (1 - 0.95 * deck_of(fx_of(f)));
        // Walls stand in the lower half too and catch a low sun face on.
        float3 ground = (0.2 * (down + sun * max(key.y, 0) * 0.5) + 0.1 * sun * sqrt(1 - key.y * key.y)) / PI * float3(1.06, 1, 0.9);
        if (furnace) { sun = 0; ground = 1000; }
        s.sun = sun;
        s.shade = luma(down);
        floor_light = ground;
        open_sun[0] = clear;
    }
    GroupMemoryBarrierWithGroupSync();
    float3 ground = floor_light, c[9] = {};
    for (uint i = me; i < LOOKS; i += HANDS) {
        float y = 1 - 2 * (i + 0.5) / LOOKS, a = i * 2.399963, r = sqrt(1 - y * y);
        float3 d = float3(r * cos(a), y, r * sin(a)), l = furnace ? 1000 : around(d, ground, 0.03) * night_lift(f);
        float b[9] = { 0.282095, 0.488603 * d.y, 0.488603 * d.z, 0.488603 * d.x, 1.092548 * d.x * d.y, 1.092548 * d.y * d.z, 0.315392 * (3 * d.z * d.z - 1), 1.092548 * d.x * d.z, 0.546274 * (d.x * d.x - d.y * d.y) };
        for (uint k = 0; k < 9; k++) c[k] += l * b[k];
    }
    for (uint k = 0; k < 9; k++) bands[me][k] = c[k];
    GroupMemoryBarrierWithGroupSync();
    if (me >= 9) return;
    float3 sum = 0;
    for (uint i = 0; i < HANDS; i++) sum += bands[i][me];
    // Cosine lobe over pi: 1, 2/3, 1/4. The ground's radiance and the share of open sun ride along.
    float rides = me == 0 ? ground.r : me == 1 ? ground.g : me == 2 ? ground.b : me == 3 ? open_sun[0] : 0;
    s.sh[me] = float4(sum * (4 * PI / LOOKS) * (me == 0 ? 1.0 : me < 4 ? 2.0 / 3 : 0.25), rides);
}

// a.x: level, a.y: first side. Roughness is level / 4. Mirrors stand among houses, so the skyline is soft and high.
[shader("compute")] [numthreads(8, 8, 1)]
void sky_spec(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    uint side = 256 >> pc.a.x;
    if (any(id.xy >= side)) return;
    float2 p = (id.xy + 0.5) / side * 2 - 1;
    float3 faces[6] = { float3(1, -p.y, -p.x), float3(-1, -p.y, p.x), float3(p.x, 1, p.y), float3(p.x, -1, -p.y), float3(p.x, -p.y, 1), float3(-p.x, -p.y, -1) };
    float3 n = normalize(faces[id.z + pc.a.y]), ground = float3(f.sky.sh[0].w, f.sky.sh[1].w, f.sky.sh[2].w), sum = 0;
    float rough = pc.a.x / 4.0, a = rough * rough, weight = 0;
    float3 t = normalize(cross(abs(n.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0), n)), b = cross(n, t);
    uint count = pc.a.x == 0 ? 1 : 48;
    for (uint i = 0; i < count; i++) {
        float u = (i + 0.5) / count, w = i * 2.399963;
        float c = pc.a.x == 0 ? 1 : sqrt((1 - u) / (1 + (a * a - 1) * u)), s = sqrt(1 - c * c);
        float3 h = t * s * cos(w) + b * s * sin(w) + n * c, l = 2 * dot(n, h) * h - n;
        float k = dot(n, l);
        if (k > 0) { sum += around(l, ground, 0.3) * k; weight += k; }
    }
    rw_layers[IMG_SKYSPEC + pc.a.x][uint3(id.xy, id.z + pc.a.y)] = float4((f.flags & FLAG_FURNACE) != 0 ? 1000 : sum / weight, 1);
}
