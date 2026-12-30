// Froxel fog: haze, mist and their light from sun, sky and lamps. Scatter with history, then a sum along the ray.
#include "../light/light.slang"
//# pipe fog_scatter compute=fog_scatter
//# pipe fog_sum compute=fog_sum

float3 fog_ray(FrameData* f, float2 uv) { return normalize(f.ahead + f.right * (uv.x * 2 - 1) / f.focal_x + f.up * (1 - uv.y * 2) / f.focal_y); }

// Slow curls of dust in still air, 0 to 1.
float swirled(FrameData* f, float3 p) { return saturate(tex3d[FX_NOISE].SampleLevel(samplers[WRAP], (p + f.eye + float3(0.05, 0.02, 0.03) * f.seconds) / 11, 0).a * 2.2 - 0.6); }

// a.x: picture to write, a.y: the last one.
[shader("compute")] [numthreads(4, 4, 4)]
void fog_scatter(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    Fx* q = fx_of(f);
    if (any(id >= FOG_SIZE)) return;
    uint h = hash(id.x + hash(id.y + hash(id.z)));
    float3 jitter = frac(float3(h & 1023, h >> 10 & 1023, h >> 20) / 1024 + f.frame * float3(0.7548777, 0.5698403, 0.6180340));
    float w = (id.z + jitter.z) / FOG_SIZE.z, m = fog_metres(w);
    float3 d = fog_ray(f, (id.xy + jitter.xy) / FOG_SIZE.xy), p = d * m, key = f.sun_dir.y < -0.12 ? f.moon_dir : f.sun_dir;
    float height = max(p.y + f.eye.y, -30);
    // Haze by the visual range; mist lies in the lowest metres and drifts.
    float dust = 3.912 / max(q.haze_km, 0.4) / 1000;
    float2 wind = q.wind * f.seconds;
    float swirl = q.fog > 0 ? tex3d[FX_NOISE].SampleLevel(samplers[WRAP], float3((p.xz + f.eye.xz - wind) / 90, height / 40).xzy, 0).a : 0.5;
    float mist = q.fog * 0.024 * exp(-max(height, 0) / 28) * (0.35 + 1.3 * swirl) + q.rain * 0.0011;
    // Dust of the day hangs between the houses and glows in the light that the lit fronts throw down.
    float gold = golden(f);
    dust += 0.0009 * gold * exp(-max(height, 0) / 22);
    float roof = m < 60 ? 1 - open_sky(f, f.eye + p, true) : 0;
    mist *= 1 - roof;
    // Under a roof the air is that of a clear day: fog stays in the street.
    dust = lerp(dust, min(dust, 0.0003), roof);
    float e = dust + mist, c = dot(d, key);
    uint k;
    float3 uvz;
    k = cascade_of(f, p, uvz);
    float sun = k == CASCADES ? 1 : tex_layers[IMG_SHADOW].SampleCmpLevelZero(compare[SHADOW_BORDER], float3(uvz.xy, still_layer(f, k)), uvz.z);
    float phase = 0.75 * phase_mie(c) + 0.25 / (4 * PI);
    // What little dust hangs under an arcade shows where a low sun reaches in between the pillars.
    float shafts = 1 + 7 * roof * smoothstep(0.55, 0.15, f.sun_dir.y) * (0.5 + swirled(f, p));
    float3 l = f.sky.sun * sun * cloud_shade(f, p) * phase * shafts;
    // Isotropic light of the sky, half of it hidden by the houses.
    // Drops pass it on to each other, so thick fog is nearly as bright as the sky over it.
    l += irradiance(f.sky, float3(0, 1, 0)) * lerp(0.55, 0.95, q.fog) * (1 - 0.35 * (1 - q.fog) * saturate(1 - height / 25)) * (1 - 0.92 * roof);
    l += f.sky.sun * float3(1.15, 1, 0.72) * 0.012 * gold * (1 - roof);
    // In thick fog light has met so many drops that it comes from everywhere, without the colour of a low sun.
    l = lerp(l, luma(l) * float3(0.95, 1, 1.07), 0.75 * q.fog);
    uint* cell = grid_at(f, f.eye + p);
    if (cell != nullptr) for (uint i = 0; i < cell[0]; i++) {
        LightRec* n = f.lights + cell[i + 1];
        float3 o = n.pos - f.eye - p;
        float d2 = dot(o, o);
        if (d2 >= n.range * n.range) continue;
        float3 to = o / sqrt(max(d2, 1e-4));
        float g1 = 0.6, cc = dot(d, to), lobe = (1 - g1 * g1) / (4 * PI * pow(1 + g1 * g1 - 2 * g1 * cc, 1.5));
        // A beam starts to show ahead of the car, not as a veil over its own nose.
        float show = n.kind == 2 ? 0.5 * smoothstep(2, 30, d2) : 1;
        l += lamp_light(n, to, max(d2, 0.35)) * show * (0.6 * lobe + 0.4 / (4 * PI));
    }
    float4 now = float4(l * e * 0.95 * f.exposure.now, e);
    if ((f.flags & FLAG_HISTORY) != 0) {
        float3 still = fog_ray(f, (id.xy + 0.5) / FOG_SIZE.xy) * fog_metres((id.z + 0.5) / FOG_SIZE.z) + f.eye_step;
        float z = dot(still, f.prev_ahead);
        float2 old = float2(dot(still, f.prev_right) * f.prev_focal_x, -dot(still, f.prev_up) * f.prev_focal_y) / max(z, 1e-3) * 0.5 + 0.5;
        float s = fog_slice(length(still));
        if (z > 0 && all(old > 0) && all(old < 1) && s < 1) {
            float4 before = tex3d[pc.a.y].SampleLevel(samplers[CLAMP], float3(old, s), 0);
            before.rgb *= f.exposure.ratio;
            now = lerp(before, now, 0.07);
        }
    }
    rw3d[pc.a.x][id] = now;
}

// Light and what is left of the light behind, up to the far side of each slice.
[shader("compute")] [numthreads(8, 8, 1)]
void fog_sum(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= FOG_SIZE.xy)) return;
    float3 sum = 0;
    float through = 1, last = 0;
    for (uint z = 0; z < FOG_SIZE.z; z++) {
        float next = fog_metres((z + 1.0) / FOG_SIZE.z), dt = next - last;
        float4 s = tex3d[pc.a.x][uint3(id.xy, z)];
        float k = exp(-s.a * dt);
        // Centre of the slice for the lookup, so half of the step is still to come.
        float half_k = exp(-s.a * dt * 0.5);
        rw3d[FX_FOG_SUM][uint3(id.xy, z)] = float4((sum + s.rgb * through * (1 - half_k) / max(s.a, 1e-7)) / f.exposure.now, through * half_k);
        sum += s.rgb * through * (1 - k) / max(s.a, 1e-7);
        through *= k;
        last = next;
    }
}
