// Metering: a histogram of the lit frame, without its darkest 35 % and brightest 4 %.
#include "../light/probe.slang"
//# pipe meter compute=meter
//# pipe expose compute=expose

static const float ROOM_STOPS = 2.0;
// Where no lamp is near the eye opens until moon and sky light the way. A lit street never gets here.
static const float DARKEST = 0.3;
static const float LOW = -8, SPAN = 28; // log2 cd/m2

// A group counts for itself first: thousands of threads that add to the same few numbers of the frame's stand in a queue.
groupshared uint part[128];

[shader("compute")] [numthreads(16, 16, 1)]
void meter(uint3 id: SV_DispatchThreadID, uint i: SV_GroupIndex) {
    FrameData* f = pc.f;
    if (i < 128) part[i] = 0;
    GroupMemoryBarrierWithGroupSync();
    uint2 p = id.xy * 2;
    if (all(p < f.size)) {
        float l = luma(tex2d[IMG_LIT][p].rgb) / f.exposure.now;
        uint bin = l < 1e-4 ? 0 : uint(clamp((log2(l) - LOW) / SPAN * 127, 0, 127));
        // The middle of the picture counts more.
        float2 c = float2(p) / f.size * 2 - 1;
        InterlockedAdd(part[bin], uint(1 + 3 * saturate(1 - dot(c, c))));
    }
    GroupMemoryBarrierWithGroupSync();
    if (i < 128 && part[i] != 0) InterlockedAdd(f.exposure.bins[i], part[i]);
}

[shader("compute")] [numthreads(1, 1, 1)]
void expose() {
    FrameData* f = pc.f;
    Exposure* e = f.exposure;
    uint total = 0;
    for (uint i = 0; i < 128; i++) total += e.bins[i];
    float from = total * 0.35, to = total * 0.96, sum = 0, count = 0, at = 0, bright = LOW;
    for (uint i = 0; i < 128; i++) {
        float n = e.bins[i], w = max(min(at + n, to) - max(at, from), 0);
        sum += w * (LOW + (i + 0.5) / 127 * SPAN);
        count += w;
        at += n;
        if (at < total * 0.93) bright = LOW + (i + 1.5) / 127 * SPAN;
        e.bins[i] = 0;
    }
    float grey = exp2(count > 0 ? sum / count : 0), want = clamp(log2(grey / 0.125), DARKEST, 15.5);
    // Sunlit stone must keep its drawing: what is bright pulls the picture down, though not all the way.
    want = max(want, lerp(want, bright + log2(4.0 / 1.5), 0.36));
    // Under a roof the eye is set for the light around it too: a bright door or window may not turn who sits before it into a shadow.
    float roof = 1 - open_sky(f, f.eye, true);
    if (roof > 0) {
        float3 here = 0;
        for (uint i = 0; i < 4; i++) { float3 n = normalize(float3(i == 0 ? 1 : i == 1 ? -1 : 0, 0.3, i == 2 ? 1 : i == 3 ? -1 : 0)); here += probe_light(f, f.eye, n, n) * 0.25; }
        // What a grey thing sends back in that light, and no more than ROOM_STOPS above it.
        want = lerp(want, min(want, log2(max(luma(here) * 0.3, 1e-3) / 0.125) + ROOM_STOPS), roof);
    }
    if (f.exposure_fixed != 0) want = f.exposure_fixed;
    // The eye had its time while the clock jumped.
    float ev = (f.flags & FLAG_HISTORY) == 0 || fx_of(f).since < 12 && fx_of(f).since > 0 || f.exposure_fixed != 0 ? want : lerp(e.ev, want, 1 - exp(-f.dt / (want > e.ev ? 0.5 : 1.3)));
    // Night stays darker than day, and the last hour of sun is meant to be deep, not bright.
    float gold = smoothstep(0.30, 0.10, f.sun_dir.y) * smoothstep(-0.12, 0.02, f.sun_dir.y);
    float key = 6.6 * exp2(-0.17 * max(9 - ev, 0) - 0.25 * gold) * (1 - 0.32 * smoothstep(0.75, 1, fx_of(f).cover)) * f.exposure_scale, next = key / exp2(ev);
    e.ratio = next / e.now;
    e.now = next;
    e.ev = ev;
    e.grey = grey;
}
