// The hills and the Alps: a polar grid around the town, lit by the sky and lost in the haze.
#include "../light/light.slang"
//# pipe horizon vert=hill_vert frag=hill_frag color=RGBA16F depth=D32F test=GREATER_EQUAL write=1

static const uint SPOKES = 2048, RINGS = 192, SECTOR = 32;
struct V { float4 pos: SV_Position; float3 at: AT; float3 normal: NORMAL; float height: HEIGHT; };

// One instance is a sector of 32 spokes; a.x is the first.
[shader("vertex")]
V hill_vert(uint i: SV_VulkanVertexID, uint sector: SV_VulkanInstanceID) {
    FrameData* f = pc.f;
    Fx* q = fx_of(f);
    static const uint2 corner[6] = { uint2(0, 0), uint2(1, 0), uint2(0, 1), uint2(0, 1), uint2(1, 0), uint2(1, 1) };
    uint cell = i / 6;
    uint2 c = uint2(cell % SECTOR, cell / SECTOR) + corner[i % 6];
    uint spoke = ((sector + pc.a.x) * SECTOR + c.x) % SPOKES;
    Hill h = q.hills[c.y * SPOKES + spoke];
    float r = q.rings[c.y], a = spoke * 2 * PI / SPOKES;
    // The Earth's curve, eased by refraction.
    float3 p = float3(r * sin(a), h.height - r * r / (2 * 7390000.0), -r * cos(a));
    V o;
    o.at = p - f.eye;
    o.pos = mul(f.clip_from_rel, float4(o.at, 1));
    float2 n = float2(sn16(h.normal), sn16(h.normal >> 16));
    o.normal = float3(n.x, sqrt(saturate(1 - dot(n, n))), n.y);
    o.height = h.height;
    return o;
}

[shader("fragment")]
float4 hill_frag(V v): SV_Target {
    FrameData* f = pc.f;
    Fx* q = fx_of(f);
    float far = length(v.at);
    float3 d = v.at / far, n = normalize(v.normal), key = f.sun_dir.y < -0.12 ? f.moon_dir : f.sun_dir;
    float2 w = v.at.xz + f.eye.xz;
    float rough = far_blobs(w / 420) * 0.5 + far_blobs(w / 130) * 0.3 + far_blobs(w / 1900) * 0.2;
    n = normalize(n + float3(far_blobs(w / 95 + 7) - 0.5, 0, far_blobs(w / 95 + 31) - 0.5) * 0.35 * saturate(1 - far / 60000));
    float steep = 1 - n.y, tall = v.height + 238;
    // Woods, meadows between them, rock above the trees and snow above its line.
    float3 wood = lerp(float3(0.028, 0.042, 0.016), float3(0.095, 0.068, 0.021), q.season * smoothstep(0.3, 0.7, rough));
    float3 base = lerp(wood, float3(0.085, 0.105, 0.040), smoothstep(0.58, 0.72, rough) * (1 - steep * 2));
    base = lerp(base, float3(0.16, 0.15, 0.14) * (0.7 + 0.6 * rough), smoothstep(1500, 2300, tall + (rough - 0.5) * 900) * 0.9);
    float snow = smoothstep(-150, 250, tall - q.snow_line + (rough - 0.5) * 700 - (n.z > 0 ? 250 : -100)) * smoothstep(0.62, 0.35, steep);
    base = lerp(base, float3(0.80, 0.83, 0.88), snow);
    // Houses on the near slopes glitter pale in the green.
    float built = step(0.965, far_blobs(w / 24)) * smoothstep(420, 150, tall) * saturate(1 - far / 14000);
    base = lerp(base, float3(0.42, 0.36, 0.29), built * 0.6);
    // The town goes on over the plain: roofs, yards and trees in blocks along its two old directions, and fields with villages beyond.
    float out_ = length(w), level = smoothstep(0.012, 0.003, steep) * smoothstep(420, 340, tall);
    float town = level * max(smoothstep(9500, 7000, out_ + (far_blobs(w / 900) - 0.5) * 4000), smoothstep(0.68, 0.74, far_blobs(w / 1500 + 5)));
    float2 b = float2(w.x * 0.891 + w.y * 0.454, w.y * 0.891 - w.x * 0.454), cell = abs(frac(b / float2(118, 86)) - 0.5) * float2(118, 86);
    float soft = far * 0.004 + 3, street = saturate(1 - min(59 - cell.x, 43 - cell.y) / soft) * saturate(24 / soft);
    float3 yard = lerp(float3(0.19, 0.165, 0.14), float3(0.20, 0.115, 0.075), smoothstep(0.42, 0.6, far_blobs(w / 34)));
    yard = lerp(yard, float3(0.045, 0.06, 0.026), smoothstep(0.52, 0.64, far_blobs(w / 47 + 11)));
    base = lerp(base, lerp(yard, float3(0.13, 0.125, 0.12), street * 0.7), town);
    built *= 1 - town;
    float3 c = base / PI * f.sky.sun * min(cloud_shade(f, clamp(v.at, -7900, 7900)), 3) * saturate(dot(n, key)) + base * irradiance(f.sky, n);
    c += built * float3(1, 0.6, 0.3) * 0.9 * dusk(f) * step(0.98, far_blobs(w / 24));
    // Its street lamps, and lit windows here and there.
    c += town * dusk(f) * (street * float3(1, 0.62, 0.3) * 0.35 + float3(1, 0.72, 0.42) * 0.8 * step(0.80, far_blobs(w / 13 + 3)));
    // Air on the way: dust to 1.2 km, molecules to 8 km, each by its mean over the climb.
    float h0 = 0.24, h1 = max(h0 + v.at.y / 1000, 0.05), climb = h1 - h0, km = far / 1000;
    float dust = abs(climb) < 0.01 ? exp(-h0 / 1.2) : 1.2 * (exp(-h0 / 1.2) - exp(-h1 / 1.2)) / climb;
    float air = abs(climb) < 0.01 ? 1 : 8 * (exp(-h0 / 8) - exp(-h1 / 8)) / climb;
    float mie = max(3.912 / max(f.haze, 0.5) - 0.0136, 0.002);
    float3 left = exp(-(mie * dust * 0.8 + RAYLEIGH * air) * km);
    float3 glow = sky_clear(normalize(float3(d.x, max(d.y, 0) + 0.015, d.z)), f.sun_dir);
    c = c * left + glow * (1 - left);
    c = through_mist(f, c, v.pos.xy / f.size);
    return float4(min(c * f.exposure.now, 60000), 1);
}
