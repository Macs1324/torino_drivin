// Temporal filter and upscale: jittered input at `size`, history and output at `out_size`.
#include "../fx/fx.slang"
//# pipe taa compute=taa

float3 to_ycc(float3 c) { return float3(dot(c, float3(0.25, 0.5, 0.25)), dot(c, float3(0.5, 0, -0.5)), dot(c, float3(-0.25, 0.5, -0.25))); }
float3 from_ycc(float3 c) { return float3(c.x + c.y - c.z, c.x + c.z, c.x - c.y - c.z); }
// Weighs down bright samples, so that one spark does not own a pixel.
// Only far above white, or every edge between two bright things would come out dark.
static const float KNEE = 0.2;
float3 squeeze(float3 c) { return c / (1 + KNEE * max(c.r, max(c.g, c.b))); }
float3 stretch(float3 c) { return c / max(1 - KNEE * max(c.r, max(c.g, c.b)), 1e-4); }

// Catmull-Rom in five bilinear taps.
float4 sharp(Texture2D<float4> t, float2 uv, float2 size) {
    float2 p = uv * size, c = floor(p - 0.5) + 0.5, f = p - c;
    float2 w0 = f * (-0.5 + f * (1 - 0.5 * f)), w1 = 1 + f * f * (-2.5 + 1.5 * f), w2 = f * (0.5 + f * (2 - 1.5 * f)), w3 = f * f * (-0.5 + 0.5 * f);
    float2 w12 = w1 + w2, a = (c - 1) / size, b = (c + w2 / w12) / size, d = (c + 2) / size;
    SamplerState s = samplers[CLAMP];
    float4 r = t.SampleLevel(s, float2(b.x, a.y), 0) * w12.x * w0.y + t.SampleLevel(s, float2(a.x, b.y), 0) * w0.x * w12.y + t.SampleLevel(s, b, 0) * w12.x * w12.y
             + t.SampleLevel(s, float2(d.x, b.y), 0) * w3.x * w12.y + t.SampleLevel(s, float2(b.x, d.y), 0) * w12.x * w3.y;
    return max(r / (w12.x * w0.y + w0.x * w12.y + w12.x * w12.y + w3.x * w12.y + w12.x * w3.y), 0);
}

// a.x: history to read, a.y: history to write, a.z: the lit picture.
[shader("compute")] [numthreads(8, 8, 1)]
void taa(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= f.out_size)) return;
    float2 uv = (id.xy + 0.5) / f.out_size, at = uv * f.size + f.jitter;
    int2 near = int2(floor(at)), last = int2(f.size) - 1;
    float scale = float(f.out_size.x) / f.size.x;
    float3 sum = 0, m1 = 0, m2 = 0, lo = 1e9, hi = -1e9;
    float3 soft = 0;
    float weight = 0, soft_weight = 0, best = -1, closest = 1e9;
    int2 front = near;
    for (int y = -1; y < 2; y++) for (int x = -1; x < 2; x++) {
        int2 q = clamp(near + int2(x, y), 0, last);
        float3 c = to_ycc(squeeze(tex2d[pc.a.z][q].rgb));
        float2 o = (near + int2(x, y) + 0.5 - at) * scale;
        float w = exp(-2.29 * dot(o, o));
        closest = min(closest, dot(o, o));
        sum += c * w;
        weight += w;
        // A wider kernel for places without a past, where single pixels of the small picture would show as blocks.
        w = exp(-0.8 * dot(o, o));
        soft += c * w;
        soft_weight += w;
        m1 += c;
        m2 += c * c;
        lo = min(lo, c);
        hi = max(hi, c);
        float d = tex2d[IMG_DEPTH][q].r;
        if (d > best) { best = d; front = q; }
    }
    float3 now = weight > 1e-4 ? sum / weight : m1 / 9;
    soft /= soft_weight;
    float2 motion = tex2d[IMG_MOTION][front].rg, old = uv + motion;
    float4 result = float4(soft, 1);
    // What something hid a picture ago has no past here: taking it would drag a ghost behind every car.
    bool fresh = false;
    if (best > 0 && (f.flags & FLAG_HISTORY) != 0 && all(old > 0) && all(old < 1)) {
        float2 half = float2(fx_of(f).prev_size + 1) / 2, g = old * half;
        float2 mid = (front + 0.5) / f.size;
        float3 then = rel_at(f, mid, best) + f.eye_step;
        float expect = dot(then, f.prev_ahead), far = 0;
        // What stands still was as far away before, to a hand's breadth. A car that drives off was nearer.
        float4 k4 = mul(f.prev_clip_from_rel, float4(then, 1));
        bool stands = k4.w > 0 && length((k4.xy / k4.w * 0.5 + 0.5 - mid + f.jitter / f.size - motion) * f.out_size) < 0.3;
        for (uint k = 0; k < 5; k++) {
            float2 o = k == 0 ? 0 : float2(k == 1 ? 0.6 : k == 2 ? -0.6 : 0, k == 3 ? 0.6 : k == 4 ? -0.6 : 0);
            float z = tex2d[IMG_KEEP + 1 - (f.frame & 1)][uint2(clamp(g + o, 0, half - 1))].x;
            far = max(far, z == 0 ? 1e6 : z);
        }
        fresh = far < (stands ? expect * 0.98 - 0.05 : expect * 0.93 - 0.3);
    }
    if (!fresh && (f.flags & FLAG_HISTORY) != 0 && all(old > 0) && all(old < 1)) {
        float4 h = sharp(tex2d[pc.a.x], old, f.out_size);
        float3 c = to_ycc(squeeze(h.rgb * f.exposure.ratio)), mean = m1 / 9, dev = sqrt(max(m2 / 9 - mean * mean, 0));
        float speed = length(motion * f.out_size);
        // Where nothing moves, louvres and railings finer than a pixel need all their samples: nine of one picture do not bound them.
        // Only where nothing has moved for a while: a walker's past would stay behind him as a ghost. What moves never gets older than 22.
        float still = saturate(1 - speed * 4) * saturate((h.a * 32 - 22) / 8);
        float3 span = dev * lerp(lerp(2.2, 1.35, saturate(speed / 4)), 5, still) + 1e-5, slack = (hi - lo) * lerp(0.25, 1.2, still), a = max(mean - span, lo - slack), b = min(mean + span, hi + slack);
        // Clip towards the mean.
        float3 e = (b + a) * 0.5, r = max((b - a) * 0.5, 1e-5), v = c - e, k = abs(v / r);
        float m = max(k.x, max(k.y, k.z));
        if (m > 1) c = e + v / m;
        // Trust in the history grows with its age, and a sample far from this output pixel says little about it.
        float age = min(min(h.a * 32, 31) + 1, speed > 0.25 ? 22 : 32);
        // The rim of ground beside something that moves took its past along with it: forget it soon, or it stays as a comb.
        int2 own = clamp(near, 0, last);
        if (tex2d[IMG_DEPTH][own].r < best * 0.98 && length(tex2d[IMG_MOTION][own].rg - motion) * f.out_size.x > 0.7) age = min(age, 3);
        float blend = max(1 / age, 0.045) * lerp(1, saturate(exp(-1.2 * closest) + 0.1), saturate(scale - 1));
        blend = max(blend, saturate(speed / 60) * 0.12);
        // The younger the past, the more a single picture counts, and the smoother it has to be.
        result = float4(lerp(c, lerp(now, soft, saturate(blend * 6 - 0.4 + speed * 0.25)), blend), age);
    }
    rw2d[pc.a.y][id.xy] = float4(max(stretch(from_ycc(result.rgb)), 0), result.a / 32);
}
