// The atmosphere after Hillaire 2020, "A Scalable and Production Ready Sky and Atmosphere Rendering Technique".
// Lengths in km, luminance in cd/m2.
#pragma once
#include "../fx/fx.slang"

static const float GROUND = 6371.0, TOP = 6471.0;
static const float3 RAYLEIGH = float3(5.802, 13.558, 33.1) * 1e-3;
// Red as a camera sees it lies near 610 nm, in the middle of ozone's band, not at 680. It is what keeps dusk blue, not violet.
static const float3 OZONE = float3(2.3, 1.881, 0.14) * 1e-3;

// Of the high moon with its share of the town's glow, lux, and its colour. More than the real quarter of a lux: a film lights its nights too.
static const float3 MOON = float3(0.70, 0.84, 1.10) * 0.9;

// What the night sky gives to the ground, as a share of what one sees of it: the glow of a whole town and the eye that is used to the dark.
float night_lift(FrameData* f) { return 1 + 1.3 * saturate(-f.sun_dir.y * 5 - 0.3); }

// The last hour of sun and the first of dusk, 0 to 1.
float golden(FrameData* f) { return smoothstep(0.36, 0.12, f.sun_dir.y) * smoothstep(-0.10, 0.03, f.sun_dir.y) * (1 - 0.8 * smoothstep(0.6, 0.9, fx_of(f).cover)); }

struct Medium { float3 rayleigh; float mie; float3 extinction; };
// Haze lies low; `haze` is the visual range in km at the ground.
Medium medium(float h, float haze) {
    float air = exp(-h / 8), dust = exp(-h / 1.2), ozone = max(0, 1 - abs(h - 25) / 15);
    float mie = 3.912 / max(haze, 0.5);
    mie = max(mie - 0.0136, 0.002);
    Medium m;
    m.rayleigh = RAYLEIGH * air;
    m.mie = mie * dust * 0.9;
    m.extinction = m.rayleigh + mie * dust + OZONE * ozone;
    return m;
}
float phase_rayleigh(float c) { return 3 / (16 * PI) * (1 + c * c); }
float phase_mie(float c) {
    float g = 0.8, k = 3 / (8 * PI) * (1 - g * g) / (2 + g * g);
    return k * (1 + c * c) / pow(max(1 + g * g - 2 * g * c, 1e-4), 1.5);
}
// Distance to the sphere of radius r from height `h` along cosine mu, or -1.
float to_sphere(float rr, float mu, float r) {
    float d = rr * rr * (mu * mu - 1) + r * r;
    if (d < 0) return -1;
    d = sqrt(d);
    float a = -rr * mu - d, b = -rr * mu + d;
    return a > 0 ? a : b;
}
float edge(float rr, float mu, out bool ground) {
    float g = to_sphere(rr, mu, GROUND);
    ground = g > 0 && mu < 0;
    return ground ? g : to_sphere(rr, mu, TOP);
}

float2 transmit_uv(float rr, float mu) {
    float h = sqrt(TOP * TOP - GROUND * GROUND), rho = sqrt(max(rr * rr - GROUND * GROUND, 0));
    float d = max(-rr * mu + sqrt(max(rr * rr * (mu * mu - 1) + TOP * TOP, 0)), 0), lo = TOP - rr, hi = rho + h;
    return float2((d - lo) / max(hi - lo, 1e-5), rho / h);
}
float3 transmittance(float rr, float mu) { return tex2d[IMG_TRANSMIT].SampleLevel(samplers[CLAMP], transmit_uv(rr, mu), 0).rgb; }
// Of the sun: fades through the horizon.
float3 sun_through(float rr, float mu) {
    float low = -sqrt(max(1 - GROUND * GROUND / (rr * rr), 0));
    return transmittance(rr, max(mu, low + 0.001)) * smoothstep(-0.006, 0.006, mu - low);
}
float3 multiple(float rr, float mu) { return tex2d[IMG_MULTI].SampleLevel(samplers[CLAMP], float2(mu * 0.5 + 0.5, saturate((rr - GROUND) / (TOP - GROUND))), 0).rgb; }

// How closed the sky is: 0 with single clouds, 1 under a front's deck.
float deck_of(Fx* q) { return smoothstep(0.7, 0.95, q.cover); }
// Light that came down through a deck has met so many drops that it is white, whatever the sun's colour.
// As the sun goes down behind it only the blue of the high air still comes through, and less of it than the bare sky would give.
float3 through_deck(Fx* q, float3 c) {
    float late = smoothstep(0.13, 0.01, pc.f.sun_dir.y);
    return lerp(c, luma(c) * lerp(float3(0.93, 1, 1.09), float3(0.27, 0.41, 0.72), late), 0.85 * deck_of(q));
}

// The sky-view map: azimuth from the sun, more rows near the horizon.
float2 skyview_uv(float3 d, float3 sun) {
    float lat = asin(clamp(d.y, -1, 1)), v = 0.5 - 0.5 * sign(lat) * sqrt(abs(lat) / (PI / 2));
    float az = atan2(d.z, d.x) - atan2(sun.z, sun.x);
    return float2(frac(az / (2 * PI)), v);
}
float3 skyview_dir(float2 uv, float3 sun) {
    float k = 1 - 2 * uv.y, lat = sign(k) * k * k * PI / 2, az = uv.x * 2 * PI + atan2(sun.z, sun.x);
    return float3(cos(lat) * cos(az), sin(lat), cos(lat) * sin(az));
}
float3 sky_clear(float3 d, float3 sun) { return tex2d[IMG_SKYVIEW].SampleLevel(samplers[WRAP_U], skyview_uv(d, sun), 0).rgb; }

float2 dome_uv(float3 d) { return float2(frac(atan2(d.z, d.x) / (2 * PI)), sqrt(asin(saturate(d.y)) / (PI / 2))); }
// The dome keeps the clouds relative to the light of the hour: it takes some hundred pictures to draw, and what was lit before
// sunset would hang in the dusk as lamps. Only the course of it counts: what is written is divided by it, what is read multiplied.
// The clear sky overhead is the measure. A curve over the height of the sun ran beside it, and half an hour after sunset clouds shone.
float hour_light() { return max(luma(sky_clear(float3(0, 1, 0), pc.f.sun_dir)), 1e-6); }
// A texel of the dome is several pixels of the screen: a smooth curve through sixteen of them, in four looks, leaves no stairs.
float4 dome(uint i, float3 d, bool soft) {
    Texture2D<float4> t = tex2d[NonUniformResourceIndex(FX_CLOUD + i)];
    if (!soft) return t.SampleLevel(samplers[WRAP_U], dome_uv(d), 0);
    static const float2 SIZE = float2(2560, 640);
    float2 p = dome_uv(d) * SIZE - 0.5, c = floor(p), x = p - c, y = 1 - x;
    float2 w0 = y * y * y / 6, w1 = (4 - 6 * x * x + 3 * x * x * x) / 6, w3 = x * x * x / 6, w2 = 1 - w0 - w1 - w3, a = w0 + w1, b = w2 + w3;
    float2 lo = (c - 0.5 + w1 / a) / SIZE, hi = (c + 1.5 + w3 / b) / SIZE;
    return (t.SampleLevel(samplers[WRAP_U], lo, 0) * a.x + t.SampleLevel(samplers[WRAP_U], float2(hi.x, lo.y), 0) * b.x) * a.y
         + (t.SampleLevel(samplers[WRAP_U], float2(lo.x, hi.y), 0) * a.x + t.SampleLevel(samplers[WRAP_U], hi, 0) * b.x) * b.y;
}
// Finer than a texel of the dome: the rims of water clouds are torn and their flanks have knots, all of which ride with them.
float4 torn(Fx* q, float3 d, float4 c) {
    float o = 1 - c.w, much = smoothstep(0.2, 0.55, o) * smoothstep(0.04, 0.12, d.y) * (1 - 0.8 * deck_of(q)) * lerp(1, 0.3, smoothstep(-0.03, -0.10, pc.f.sun_dir.y));
    if (much <= 0) return c;
    // Not laid flat like a carpet, or it would lie in streaks far away.
    float3 at = d * (2.1 / (d.y + 0.25)) + (q.cloud_at - q.cloud_step * (2 - q.cloud_mix)) / 1000;
    // Threads as wide as some pixels at every height.
    float blur = 2.1 / (d.y + 0.25) * 0.0006 * 128;
    float2 n = float2(tex3d[FX_NOISE].SampleLevel(samplers[WRAP], at / 0.83, 0).g, tex3d[FX_NOISE].SampleLevel(samplers[WRAP], at / 0.31 + 0.3, 0).g);
    n = saturate((n - 0.28) * 2.4) - 0.5;
    n *= saturate(1.5 - blur / float2(8, 5));
    float m = n.x * 0.6 + n.y * 0.4, k = saturate(o + m * 1.5 * o * (1 - o) * 2);
    k = lerp(o, k, much);
    return float4(c.rgb * k / o * (1 + 0.18 * m * much), 1 - k);
}
// Light of the clouds towards the eye and, in w, what they let through. `soft` is for who looks at them.
float4 clouds(float3 d, bool soft = false) {
    if (d.y <= 0) return float4(0, 0, 0, 1);
    Fx* q = fx_of(pc.f);
    float4 light = float4(hour_light().xxx, 1);
    if (q.cloud_mix <= 0) { float4 a = dome(q.cloud_a, d, soft) * light; return soft ? torn(q, d, a) : a; }
    // Both pictures ride along with the wind to where the clouds are now.
    float3 ride = q.cloud_step * max(d.y, 0.05) / 2200;
    float4 a = dome(q.cloud_a, normalize(d + ride * q.cloud_mix), soft);
    a = lerp(a, dome(q.cloud_b, normalize(d - ride * (1 - q.cloud_mix)), soft), q.cloud_mix) * light;
    return soft ? torn(q, d, a) : a;
}
// The sky as it is seen, without the sun's disc.
float3 sky_light(float3 d, float3 sun) {
    float4 c = clouds(d);
    return sky_clear(d, sun) * c.a + c.rgb;
}
// Sunlight left at a place relative to the eye, 0 to 1.
float cloud_sun(FrameData* f, float3 p) {
    float3 key = f.sun_dir.y < -0.12 ? f.moon_dir : f.sun_dir;
    float2 o = (p.xz - key.xz * ((p.y + f.eye.y) / max(key.y, 0.06))) / 16000 + 0.5;
    return tex2d[FX_CLOUD_SHADOW].SampleLevel(samplers[CLAMP], o, 0).r;
}
// `SkyState.sun` holds the mean around the eye; this is the place's share of it.
float cloud_shade(FrameData* f, float3 p) { return min(cloud_sun(f, p) / max(f.sky.sh[3].w, 0.01), 20); }

// Light scattered towards the eye over a stretch of `far` km. `through` returns what remains of the light behind it.
float3 march(FrameData* f, float3 dir, float height, float far, bool to_end, uint steps, out float3 through) {
    float rr = GROUND + max(height, 0.001), mu = dir.y, c = dot(dir, f.sun_dir);
    bool ground;
    float end = edge(rr, mu, ground);
    if (!to_end) end = min(end, far);
    float3 sum = 0;
    through = 1;
    float pr = phase_rayleigh(c), pm = phase_mie(c), at = 0;
    for (uint i = 0; i < steps; i++) {
        float k = (i + 1.0) / steps, next = end * k * k, dt = next - at, t = at + dt * 0.5;
        at = next;
        float r = sqrt(rr * rr + t * t + 2 * rr * t * mu);
        Medium m = medium(r - GROUND, f.haze);
        float smu = (rr * f.sun_dir.y + t * c) / r;
        float3 s = sun_through(r, smu) * (m.rayleigh * pr + m.mie * pm) + multiple(r, smu) * (m.rayleigh + m.mie);
        float3 e = exp(-m.extinction * dt);
        sum += through * (s - s * e) / m.extinction;
        through *= e;
    }
    return sum * f.sun_colour;
}
