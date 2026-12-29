// Ambient occlusion after GTAO (Jimenez 2016) at half size: one slice for every four pixels, for another of the four and turned in every
// frame, then a filter of 4 x 4 of them that keeps the edges of the full picture.
#include "light.slang"
//# pipe ao compute=ao
//# pipe ao_blur compute=ao_blur

float arc(float h, float n) { return 0.25 * (-cos(2 * h - n) + cos(n) + 2 * h * sin(n)); }

[shader("compute")] [numthreads(8, 8, 1)]
void ao(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= (f.size + 1) / 2)) return;
    uint2 full = half_pixel(f, id.xy);
    Texture2D<float4> depth = tex2d[IMG_DEPTH];
    float d = depth[full].r;
    if (d == 0) { rw_r[IMG_AO_RAW][id.xy] = 1; return; }
    float2 px = 1.0 / f.size, uv = (full + 0.5) * px;
    uint bent = tex_u[IMG_GB1][full];
    float3 p = rel_at(f, uv, d), v = normalize(-p), n = oct_decode(float2(bent & 4095, bent >> 12 & 4095) / 4095 * 2 - 1);
    float z = dot(p, f.ahead), radius = 1.6;
    float turn = (ign(id.xy, f.frame)) * PI, step0 = frac(ign(id.yx + 17, f.frame));
    float2 dir = float2(cos(turn), sin(turn));
    float reach = min(radius * f.focal_y * 0.5 * f.size.y / z, 160);
    if (reach < 1.5) { rw_r[IMG_AO_RAW][id.xy] = 1; return; }
    // The slice plane holds the view ray and the screen direction.
    float3 along = f.right * dir.x - f.up * dir.y;
    along = normalize(along - v * dot(along, v));
    float3 axis = normalize(cross(along, v)), pn = n - axis * dot(n, axis);
    float len = max(length(pn), 1e-4), gamma = (dot(pn, along) < 0 ? -1 : 1) * acos(clamp(dot(pn, v) / len, -1, 1));
    float2 horizon = -1;
    const uint STEPS = 6;
    for (uint side = 0; side < 2; side++) {
        float s = side == 0 ? -1 : 1;
        float floor_ = cos(gamma + s * PI / 2);
        horizon[side] = floor_;
        for (uint i = 0; i < STEPS; i++) {
            float k = (i + step0) / STEPS;
            float2 q = uv + s * dir * max(k * k * reach, i + 1.0) * px;
            if (any(q < 0) || any(q > 1)) break;
            float e = depth[uint2(q * f.size)].r;
            if (e == 0) continue;
            float3 w = rel_at(f, q, e) - p;
            // Paint and iron stand a finger's breadth over the road at most: no edge to draw a dark line along.
            w -= n * clamp(dot(w, n), 0, 0.03);
            float l = length(w);
            horizon[side] = max(horizon[side], lerp(floor_, dot(w / max(l, 1e-4), v), saturate(2 - 2 * l / radius)));
        }
    }
    float h0 = gamma + max(-acos(clamp(horizon.x, -1, 1)) - gamma, -PI / 2), h1 = gamma + min(acos(clamp(horizon.y, -1, 1)) - gamma, PI / 2);
    rw_r[IMG_AO_RAW][id.xy] = saturate(len * (arc(h0, gamma) + arc(h1, gamma)));
}

// a.x: this frame's IMG_KEEP.
[shader("compute")] [numthreads(8, 8, 1)]
void ao_blur(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= f.size)) return;
    // How far each place of the half-size picture is stands in what `gi_blend` keeps of it, and four of them come in one look.
    Texture2D<float4> depth = tex2d[IMG_DEPTH], raw = tex2d[IMG_AO_RAW], kept = tex2d[pc.a.x];
    float d = depth[id.xy].r, sum = 0, weight = 0;
    if (d == 0) { rw_r[IMG_AO][id.xy] = 1; return; }
    int2 low = (int2(id.xy) - 3) >> 1, last = int2((f.size + 1) / 2) - 1;
    float2 room;
    kept.GetDimensions(room.x, room.y);
    float z = f.near / d;
    for (uint i = 0; i < 4; i++) {
        // The picture may fill only a part of its image.
        float2 q = (clamp(low + int2(i & 1, i >> 1) * 2, 0, last - 1) + 1) / room;
        float4 w = exp(-abs(z / max(kept.GatherRed(samplers[CLAMP], q), 1e-3) - 1) * 40) + 1e-5;
        sum += dot(raw.GatherRed(samplers[CLAMP], q), w);
        weight += dot(w, 1);
    }
    // Within some metres a slice reaches so far that neighbours disagree: ask a wider ring as well.
    float close_ = smoothstep(8.0, 4.0, f.near / d);
    if (close_ > 0) for (uint i = 0; i < 16; i++) {
        int2 q = clamp(low + (int2(i & 3, i >> 2) - 1) * 3 - int2(1, 1), 0, last);
        float w = close_ * exp(-abs(z / max(kept[q].x, 1e-3) - 1) * 40);
        sum += raw[q].r * w;
        weight += w;
    }
    rw_r[IMG_AO][id.xy] = sum / weight;
}
