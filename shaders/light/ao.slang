// Ambient occlusion after GTAO (Jimenez 2016): one slice a pixel, turned every frame, then a 4 x 4 filter that keeps edges.
#include "../material/surface.slang"
//# pipe ao compute=ao
//# pipe ao_blur compute=ao_blur

float arc(float h, float n) { return 0.25 * (-cos(2 * h - n) + cos(n) + 2 * h * sin(n)); }

[shader("compute")] [numthreads(8, 8, 1)]
void ao(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= f.size)) return;
    Texture2D<float4> depth = tex2d[IMG_DEPTH];
    float d = depth[id.xy].r;
    if (d == 0) { rw_r[IMG_AO_RAW][id.xy] = 1; return; }
    float2 px = 1.0 / f.size, uv = (id.xy + 0.5) * px;
    float3 p = rel_at(f, uv, d), v = normalize(-p), n = unpack(id.xy).normal;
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

[shader("compute")] [numthreads(8, 8, 1)]
void ao_blur(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= f.size)) return;
    Texture2D<float4> depth = tex2d[IMG_DEPTH], raw = tex2d[IMG_AO_RAW];
    float d = depth[id.xy].r, sum = 0, weight = 0;
    for (int y = -2; y < 3; y++) for (int x = -2; x < 3; x++) {
        int2 q = clamp(int2(id.xy) + int2(x, y), 0, int2(f.size) - 1);
        float w = exp(-abs(depth[q].r / max(d, 1e-9) - 1) * 40);
        sum += raw[q].r * w;
        weight += w;
    }
    rw_r[IMG_AO][id.xy] = sum / max(weight, 1e-4);
}
