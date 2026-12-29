// Temporal filter and upscale: jittered input at `size`, history and output at `out_size`.
#include "../fx/fx.slang"
//# pipe taa compute=taa
//# pipe taa_turned compute=taa_turned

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

// Did the light around a place turn? One answer for 3 x 3 pixels of the small picture, from 36 points about them, in the image that held the
// raw AO until the lighting was done. Neighbours ask about the same points, so a group looks at its 13 x 13 once and keeps a bit of each.
// a.x: history to read, a.z: the lit picture.
groupshared uint brighter[13], darker[13];

[shader("compute")] [numthreads(8, 8, 1)]
void taa_turned(uint3 id: SV_DispatchThreadID, uint3 group: SV_GroupID, uint3 l: SV_GroupThreadID, uint n: SV_GroupIndex) {
    FrameData* f = pc.f;
    if (n < 13) brighter[n] = darker[n] = 0;
    GroupMemoryBarrierWithGroupSync();
    // Only a resting eye asks for it, see `still`.
    if ((f.flags & FLAG_HISTORY) != 0 && length(f.eye_step) < 0.004) for (uint k = n; k < 169; k += 64) {
        int2 q = clamp((int2(group.xy) * 8 + int2(k % 13, k / 13) - 2) * 3, 0, int2(f.size) - 1);
        float is = to_ycc(squeeze(tex2d[pc.a.z][q].rgb)).x;
        float was = to_ycc(squeeze(tex2d[pc.a.x].SampleLevel(samplers[CLAMP], (q + 0.5 - f.jitter) / f.size, 0).rgb * f.exposure.ratio)).x;
        if (is > was * 1.03) InterlockedOr(brighter[k / 13], 1u << k % 13);
        if (was > is * 1.03) InterlockedOr(darker[k / 13], 1u << k % 13);
    }
    GroupMemoryBarrierWithGroupSync();
    if (any(id.xy * 3 >= f.size)) return;
    uint up = 0, down = 0;
    for (uint y = 0; y < 6; y++) {
        up += countbits(brighter[l.y + y] >> l.x & 0x3f);
        down += countbits(darker[l.y + y] >> l.x & 0x3f);
    }
    // Only those that changed have a say: beside a dark hill half of the points are hill, and the sky about it would keep its old light.
    rw_r[IMG_AO_RAW][id.xy] = smoothstep(0.7, 0.9, max(up, down) / float(max(up + down, 12)));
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
    float4 hot = 0;
    float weight = 0, soft_weight = 0, best = -1, deep = 1e9, passing = 0;
    int2 front = near;
    for (int y = -1; y < 2; y++) for (int x = -1; x < 2; x++) {
        int2 q = clamp(near + int2(x, y), 0, last);
        float4 lit = tex2d[pc.a.z][q];
        float3 c = to_ycc(squeeze(lit.rgb));
        float2 o = (near + int2(x, y) + 0.5 - at) * scale;
        float w = exp(-2.29 * dot(o, o));
        sum += c * w;
        weight += w;
        // A wider kernel for places without a past, where single pixels of the small picture would show as blocks.
        w = exp(-0.8 * dot(o, o));
        soft += c * w;
        passing += (1 - lit.a) * w;
        soft_weight += w;
        if (c.x > hot.x) hot = float4(c, w);
        m1 += c;
        m2 += c * c;
        lo = min(lo, c);
        hi = max(hi, c);
        float d = tex2d[IMG_DEPTH][q].r;
        deep = min(deep, d);
        if (d > best) { best = d; front = q; }
    }
    float3 now = weight > 1e-4 ? sum / weight : m1 / 9;
    // A place that has just come into view on wet stone would show the glint of one sample as a dot: without a past the brightest is left out.
    float3 calm = (soft - hot.xyz * hot.w) / max(soft_weight - hot.w, 1e-4);
    soft /= soft_weight;
    if (soft.x > calm.x) calm *= min(1, (m1.x - hot.x) / 8 * 1.3 / max(calm.x, 1e-5)); else calm = soft;
    passing /= soft_weight;
    float2 motion = tex2d[IMG_MOTION][front].rg, old = uv + motion;
    float4 result = float4(calm, 1);
    // What something hid a picture ago has no past here: taking it would drag a ghost behind every car.
    bool fresh = false, stands = false;
    float strays = best > 0 ? 1e6 : 0; // pixels that the thing itself moved
    if (best > 0 && (f.flags & FLAG_HISTORY) != 0 && all(old > 0) && all(old < 1)) {
        float2 half = float2(fx_of(f).prev_size + 1) / 2, g = old * half;
        float2 mid = (front + 0.5) / f.size;
        float3 then = rel_at(f, mid, best) + f.eye_step;
        float expect = dot(then, f.prev_ahead), far = 0, close = 1e6;
        // What stands still was as far away before, to a hand's breadth. A car that drives off was nearer.
        float4 k4 = mul(f.prev_clip_from_rel, float4(then, 1));
        if (k4.w > 0) strays = length((k4.xy / k4.w * 0.5 + 0.5 - mid + f.jitter / f.size - motion) * f.out_size);
        stands = strays < 0.3;
        for (uint k = 0; k < 5; k++) {
            float2 o = k == 0 ? 0 : float2(k == 1 ? 0.6 : k == 2 ? -0.6 : 0, k == 3 ? 0.6 : k == 4 ? -0.6 : 0);
            float z = tex2d[IMG_KEEP + 1 - (f.frame & 1)][uint2(clamp(g + o, 0, half - 1))].x;
            far = max(far, z == 0 ? 1e6 : z);
            close = min(close, z == 0 ? 1e6 : z);
        }
        fresh = far < (stands ? expect * 0.98 - 0.05 : expect * 0.93 - 0.3);
        // Under a resting eye only what moves can uncover something. Railings finer than a pixel are now before the wall and now not.
        if (fresh && length(motion * f.out_size) < 0.25) {
            fresh = false;
            for (uint k = 0; k < 5; k++) {
                float2 o = k == 0 ? 0 : float2(k < 3 ? 1.5 : -1.5, (k & 1) != 0 ? 1.5 : -1.5);
                fresh = fresh || moves_of(tex2d[pc.a.x][uint2(clamp(old * f.out_size + o, 0, float2(f.out_size) - 1))].a);
            }
        }
        // From a car a post rushes past a wood that hardly moves. Its rim lies between both and would keep a line of the post in every picture.
        // Only where it stood far before what is seen now, for leaves before leaves need their past, and not at a walk, for so do railings.
        fresh = fresh || close < expect * 0.6 && length(f.eye_step) > 0.06;
    }
    if (!fresh && (f.flags & FLAG_HISTORY) != 0 && all(old > 0) && all(old < 1)) {
        float4 h = sharp(tex2d[pc.a.x], old, f.out_size);
        float kept = tex2d[pc.a.x][uint2(old * f.out_size)].a;
        h.a = age_of(kept);
        float3 c = to_ycc(squeeze(h.rgb * f.exposure.ratio)), mean = m1 / 9, dev = sqrt(max(m2 / 9 - mean * mean, 0));
        float speed = length(motion * f.out_size), shade = shade_of(kept), change = abs(shade - passing);
        // At a resting edge each picture finds another share: a mean of some pictures tells that from a shadow that moves.
        passing = lerp(shade, passing, 0.35);
        // Where nothing moves, louvres and railings finer than a pixel need all their samples: nine of one picture do not bound them,
        // and where all nine fall between two bars they would wipe out the bars.
        // Only where nothing has moved for a while: a walker's past would stay behind him as a ghost. What moves never gets older than 22.
        // The sky has no motion of its own, so a moving eye never counts as rest: every wire would stay in it.
        float still = smoothstep(0.004, 0.001, length(f.eye_step)) * (moves_of(kept) ? 0 : 1) * saturate(1 - speed * 4) * smoothstep(0.08, 0.03, strays) * saturate((h.a - 13) / 8) * smoothstep(0.1, 0.02, change);
        // A smooth sky has nothing finer than a pixel to keep. At dusk it would hold the light of a minute ago, in blocks with bright rims.
        if (best == 0) still *= smoothstep(0.02, 0.08, (hi.x - lo.x) / max(mean.x, 1e-5));
        // When the light changes, nearly all places around get brighter, or all darker. Bars before a wall get both. Then the old light has to go,
        // or whoever passes would wipe a patch of the new light into it.
        float turned = 0;
        if (still > 0) {
            turned = tex2d[IMG_AO_RAW][max(near, 0) / 3].r;
            still *= 1 - turned;
        }
        // Bars and leaves before something farther off come and go between two pictures: what stands still there keeps its past for longer,
        // or railings break into dots under a walking eye.
        float slender = stands ? smoothstep(0.03, 0.12, 1 - deep / best) * smoothstep(12, 6, speed) * saturate(speed * 2) : 0;
        // Beside a shadow that moves the past is wrong before it is found out: there it may stray less.
        float3 span = dev * (1 - 0.5 * smoothstep(0.02, 0.1, change)) * lerp(lerp(2.2, lerp(1.35, 2.2, slender), saturate(speed / 4)), 5, still) + 0.7 * still * max(mean.x, c.x) + 1e-5, slack = (hi - lo) * lerp(lerp(0.25, 0.6, slender), 1.2, still) + 0.7 * still * max(mean.x, c.x), a = max(mean - span, lo - slack), b = min(mean + span, hi + slack);
        // Clip towards the mean.
        float3 e = (b + a) * 0.5, r = max((b - a) * 0.5, 1e-5), v = c - e, k = abs(v / r);
        float m = max(k.x, max(k.y, k.z));
        if (m > 1) c = e + v / m;
        // Trust in the history grows with its age, and a sample far from this output pixel says little about it: it counts, and adds to the
        // age, by how near it lies. The age is kept in whole numbers, so a part of one is added by chance.
        float near_by = lerp(1, clamp(weight, 0.12, 1), saturate(scale * 2 - 2) * (1 - turned));
        float age = min(floor(h.a + near_by + ign(id.xy, f.frame + 7)), speed > 0.25 ? 22 : 32);
        // Where the shadow of a walker comes or goes the past is wrong over a whole patch. What the clip leaves of it would break up into
        // dots, so it goes at once.
        age = lerp(age, 1, smoothstep(0.06, 0.25, change));
        // Something that moves was here and has gone, off the sky too, which has no depth to tell it by.
        if (moves_of(kept) && strays < 0.03) age = 1;
        // The rim of ground beside something that moves took its past along with it: forget it soon, or it stays as a comb.
        int2 own = clamp(near, 0, last);
        if (tex2d[IMG_DEPTH][own].r < best * 0.98 && length(tex2d[IMG_MOTION][own].rg - motion) * f.out_size.x > 0.12) age = 1;
        float blend = max(1 / max(age, 1), lerp(0.045, 0.03, still)) * near_by;
        blend = max(blend, saturate(speed / 60) * 0.12);
        // The younger the past, the more a single picture counts, and the smoother it has to be.
        float3 add = lerp(now, soft, saturate(blend * 6 - 0.4 + speed * 0.25));
        result = float4(lerp(c, lerp(add, calm, saturate((9 - age) / 5)), blend), age);
    }
    rw2d[pc.a.y][id.xy] = float4(max(stretch(from_ycc(result.rgb)), 0), keep_age(result.a, passing, strays > 0.1));
}
