// What smooth surfaces mirror: wet stone, puddles, glass, paint, the river. A look along the depth picture first, then one
// ray. A hit that the last picture shows takes its colour from there, because the picture knows more than the ray scene.
#define HAVE_CASCADES
#include "street.slang"
//# pipe street compute=street
//# pipe mirror compute=mirror
//# pipe mirror_clean compute=mirror_clean

// One place of the street's picture in every group of 16 a frame, and all of them in the first frames of a room.
[shader("compute")] [numthreads(8, 8, 1)]
void street(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    LightData* l = f.light;
    uint2 p = id.xy;
    bool fresh = l.street_age < 6;
    if (!fresh) { uint k = ((l.street_age >> 1) * 5) & 15; p = p * 4 + uint2(k & 3, k >> 2); }
    if (any(p >= STREET_SIZE)) return;
    float n = fresh ? l.street_age : 6 + (l.street_age - 6) / 32;
    Rand rng = rand_at(p, f.frame + 77);
    // Soft like a street beyond a pane that nobody looks at.
    float3 way = street_ray((p + 0.5 + (float2(rng.next() + rng.next(), rng.next() + rng.next()) - 1) * 1.6) / STREET_SIZE);
    float3 from = l.room_floor + room_world(l, street_eye(l)), ray = room_world(l, way);
    Hit h = shoot(f, from, ray, 400, MASK_FIXED, RAY_FLAG_CULL_BACK_FACING_TRIANGLES);
    float3 c;
    if (!h.found) c = sky_from(f, ray);
    else {
        Stuff s;
        c = leaving(f, h, max(h.t * 0.02, 0.02), rng, true, true, s);
        // Shop windows mirror the other side of the street, and an arcade that no probe knows still gets some of the day.
        float3 day = irradiance(f.sky, float3(0, 1, 0));
        c += s.glass ? day * 0.16 : s.base * day * 0.12;
    }
    c = min(c, 60000);
    if (any(isnan(c))) return;
    float3 old = n < 1 ? 0 : rw2d[IMG_STREET][p].rgb;
    rw2d[IMG_STREET][p] = float4(lerp(old, c, 1 / min(n + 1, 40)), 1);
}

// How rough the layer is that gets the ray, or 1 for none.
float shine_of(Surface s, float nv) { return s.coat > 0.4 ? 0.05 : mirror_share(s.rough, nv) > 0 && s.model != 3 ? s.rough : 1; }

// Colour of a place in the last picture, in this frame's exposure; false when it was not seen.
bool remembered(FrameData* f, float3 rel, out float3 c) {
    c = 0;
    if (pc.a.x == 0) return false;
    float4 q = mul(f.prev_clip_from_rel, float4(rel + f.eye_step, 1));
    float2 uv = q.xy / q.w * 0.5 + 0.5;
    if (q.w <= 0 || any(uv < 0.004) || any(uv > 0.996)) return false;
    c = tex2d[pc.a.x].SampleLevel(samplers[CLAMP], uv, 0).rgb * f.exposure.ratio;
    return true;
}

// Follows the ray across the depth picture. Gives the distance to what it meets or -1; `sure` when it left nothing open.
float across(FrameData* f, float3 p, float3 n, float3 ray, float lift) {
    float t = 0.05, before = 0;
    const uint STEPS = 14;
    float grow = 1.45, step = max(length(p) * 0.004, 0.04) * (0.6 + 0.8 * lift);
    t = step;
    for (uint i = 0; i < STEPS; i++) {
        float3 q = p + ray * t;
        float4 c = mul(f.clip_from_rel, float4(q, 1));
        float2 uv = c.xy / c.w * 0.5 + 0.5;
        if (c.w < f.near || any(uv < 0) || any(uv > 1)) return -1;
        float d = tex2d[IMG_DEPTH][uint2(uv * f.size)].r, z = d == 0 ? 1e6 : f.near / d, over = c.w - z;
        if (over > 0.01 * c.w * 0.3) {
            if (over > (t - before) * 1.2 + 0.05) return -1; // behind something: the ray must decide
            float lo = before, hi = t;
            for (uint k = 0; k < 5; k++) {
                float m = (lo + hi) * 0.5;
                c = mul(f.clip_from_rel, float4(p + ray * m, 1));
                d = tex2d[IMG_DEPTH][uint2(saturate(c.xy / c.w * 0.5 + 0.5) * (f.size - 1))].r;
                if (d != 0 && c.w > f.near / d) hi = m; else lo = m;
            }
            c = mul(f.clip_from_rel, float4(p + ray * hi, 1));
            d = tex2d[IMG_DEPTH][uint2(saturate(c.xy / c.w * 0.5 + 0.5) * (f.size - 1))].r;
            if (d == 0 || abs(c.w - f.near / d) > 0.03 + 0.01 * c.w) return -1;
            return hi;
        }
        before = t;
        step *= grow;
        t += step;
    }
    return -1;
}

// How wide the ray is where it ends. In silvered glass one sees as sharply as with the bare eye: as wide as a pixel is at the end of the whole way.
float spread_of(FrameData* f, float away, float t, float a) { return a < 0.0002 ? (away + t) * 2.4 / (f.focal_y * f.size.y) : max(t * (a + 0.002), 0.01); }

// What a look finds behind a pane, in this frame's exposure.
float3 beyond(FrameData* f, float3 from, float3 ray, float wide, inout Rand rng) {
    Hit q = shoot(f, from, ray, 400, MASK_ALL | MASK_BODY, RAY_FLAG_CULL_BACK_FACING_TRIANGLES);
    if (f.light.room == 2 && in_street(f, from + ray * q.t)) return street_at(f, from + ray * q.t);
    if (!q.found) return sky_from(f, ray) * f.exposure.now;
    Stuff w;
    return leaving(f, q, wide, rng, true, true, w) * f.exposure.now;
}

[shader("compute")] [numthreads(8, 8, 1)]
void mirror(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= (f.size + 1) / 2)) return;
    uint2 p = half_pixel(f, id.xy);
    rw2d[IMG_MIRROR_RAW][id.xy] = 0;
    rw2d[IMG_MIRROR_AT][id.xy] = 0;
    float d = tex2d[IMG_DEPTH][p].r;
    if (d == 0) return;
    Surface s = unpack(p);
    float3 rel = rel_at(f, (p + 0.5) / f.size, d), v = -normalize(rel);
    float rough = shine_of(s, saturate(dot(s.normal, v)));
    uint level = level_of(f, 1);
    if (rough >= 1 || level == 0) return;
    // Broad lobes share the rays of their neighbours.
    if (level < 3 && rough > (level == 1 ? 0.0 : 0.12) && (id.x + id.y + f.frame & 1) != 0) return;
    // Silvered glass scatters nothing: the mirrors of the cafes are all below 0.04.
    float away = length(rel), a = rough < 0.04 ? 0.0001 : max(rough * rough, 0.0004);
    float3 n = flat_normal(f, p, d, rel, s.normal);
    Rand rng = rand_at(id.xy, f.frame + 991);
    float3 h = facet_of(s.normal, v, a, spread_at(id.xy, f.frame, 29)), ray = reflect(-v, h);
    // A ray into the ground is turned out of it.
    if (dot(ray, n) < 0.005) ray = normalize(ray - n * (dot(ray, n) - 0.01) * 1.01);
    // The river never mirrors itself: what a look along it finds at its own height is a neighbouring wave.
    bool river = s.model == 5 && n.y > 0.95;
    // One that would go down meets the next wave and is thrown up again.
    if (river) ray = normalize(float3(ray.x, abs(ray.y) + 0.015, ray.z));
    float nh = saturate(dot(s.normal, h)), nv = max(dot(s.normal, v), 1e-3);
    float pdf = ggx_d(nh, a) * 2 * nv / (nv + sqrt(a * a + (1 - a * a) * nv * nv)) / (4 * nv);
    // The ray scene knows no dents: start outside of what the lacquer was.
    float3 from = rel + n * (0.01 + away * 0.0012 + (s.model == 1 ? 0.12 : 0)), c = 0;
    float t = across(f, from, n, ray, rng.next());
    if (river && t * ray.y < 0.25) t = -1;
    if (t < 0 || !remembered(f, from + ray * t, c)) {
        Hit q = shoot(f, f.eye + from, ray, 400, MASK_ALL | MASK_BODY, RAY_FLAG_CULL_BACK_FACING_TRIANGLES);
        t = q.t;
        if (f.light.room == 2 && in_street(f, from + f.eye + ray * t)) c = street_at(f, from + f.eye + ray * t);
        else if (!q.found || river && t * ray.y < 0.03) c = sky_from(f, ray) * f.exposure.now;
        else {
            float3 at = q.at - f.eye;
            float4 k = mul(f.clip_from_rel, float4(at, 1));
            float2 uv = k.xy / k.w * 0.5 + 0.5;
            bool seen = false;
            if (k.w > f.near && all(uv > 0) && all(uv < 1)) {
                float e = tex2d[IMG_DEPTH][uint2(uv * f.size)].r;
                // Windows and mouldings stand off the wall the ray scene knows.
                if (e != 0 && abs(f.near / e - k.w) < 0.35 + 0.004 * k.w) seen = remembered(f, rel_at(f, uv, e), c);
            }
            if (!seen) {
                Stuff w;
                c = leaving(f, q, spread_of(f, away, t, a), rng, true, true, w) * f.exposure.now;
                // In a room one sees through a pane, once: the leaf of a glazed door is not a black board.
                if (w.glass && f.light.room != 0) c += 0.85 * beyond(f, q.at + ray * 0.02, ray, spread_of(f, away, t, a), rng);
            }
        }
    }
    float top = max(c.r, max(c.g, c.b)), cap = rough < 0.1 ? 60 : 20;
    if (top > cap) c *= cap / top;
    if (any(isnan(c))) c = 0;
    rw2d[IMG_MIRROR_RAW][id.xy] = float4(c, t);
    rw2d[IMG_MIRROR_AT][id.xy] = float4(ray, min(pdf, 60000));
}

static const float2 RING[8] = { float2(0.35, 0.1), float2(-0.3, 0.45), float2(-0.55, -0.35), float2(0.3, -0.65), float2(0.85, -0.2), float2(0.55, 0.8), float2(-0.5, 0.95), float2(-0.98, 0.1) };

// Means are taken of colours squeezed under 1: one ray that met a lamp must not outshine eight that did not.
float3 damp(float3 c) { return c / (1 + max(c.r, max(c.g, c.b))); }
float3 undamp(float3 c) { return c / max(1 - max(c.r, max(c.g, c.b)), 0.01); }

// Full size: rays of the neighbours count by how well they fit this pixel's lobe (Stachowiak), then history.
[shader("compute")] [numthreads(8, 8, 1)]
void mirror_clean(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= f.size)) return;
    uint now = pc.a.y, old = pc.a.z;
    float d = tex2d[IMG_DEPTH][id.xy].r;
    if (d == 0) { rw2d[now][id.xy] = 0; return; }
    Surface s = unpack(id.xy);
    float2 uv0 = (id.xy + 0.5) / f.size;
    float3 rel = rel_at(f, uv0, d), v = -normalize(rel);
    float rough = shine_of(s, saturate(dot(s.normal, v)));
    if (rough >= 1) { rw2d[now][id.xy] = 0; return; }
    // Waves are finer than the rays: they share like something rougher, or they show as blocks.
    if (s.model == 5 && s.normal.y > 0.7) rough = max(rough, 0.2);
    float z = f.near / d, away = length(rel), a = max(rough * rough, 0.01), nv = max(dot(s.normal, v), 1e-3);
    float3 sum = 0, m1 = 0, m2 = 0;
    float weight = 0, far = 0, n = 0, own = 0;
    bool silver = rough < 0.04;
    float turn = ign(id.xy, f.frame) * 2 * PI, cs = cos(turn), sn = sin(turn), reach = 1.0 + 9 * smoothstep(0.05, 0.4, rough);
    float2 g = (id.xy + 0.5) * 0.5 - 0.5;
    int2 mid = int2(id.xy) / 2, last = int2((f.size + 1) / 2) - 1;
    for (uint i = 0; i < 17; i++) {
        // At the rim of a puddle the nearest rays may belong to the dry stone: then look farther.
        if (i == 9) { if (weight > 0) break; reach *= 2.5; }
        float2 o = i == 0 ? 0 : RING[(i - 1) % 8];
        int2 q = clamp(mid + int2(round(float2(o.x * cs - o.y * sn, o.x * sn + o.y * cs) * reach)), 0, last);
        float4 e = tex2d[IMG_MIRROR_AT][q];
        if (e.w <= 0) continue;
        float4 c = tex2d[IMG_MIRROR_RAW][q], k = tex2d[IMG_KEEP + (f.frame & 1)][q];
        if (abs(k.x - z) > z * 0.02 / max(nv, 0.05) + 0.03) continue;
        // Another face of the same frame mirrors another part of the street.
        float same = saturate(dot(oct_decode(k.zw), s.normal));
        if (same < 0.8) continue;
        float nl = dot(s.normal, e.xyz);
        if (nl <= 0) continue;
        float3 h = normalize(v + e.xyz);
        float w = ggx_d(saturate(dot(s.normal, h)), a) * ggx_v(nl, nv, a) * nl / max(e.w, 1e-3);
        // Smooth surfaces take what is nearest.
        // Silvered glass keeps to the rays that went through this very pixel: every fourth picture brings one, and the past holds it.
        if (silver) { float2 o = float2(half_pixel(f, uint2(q))) - float2(id.xy); w = exp(-1.8 * dot(o, o)) + 1e-5; own = max(own, w); w *= same * same; }
        else w = clamp(w, 1e-4, 4) * lerp(exp(-1.5 * dot(float2(q) - g, float2(q) - g)) + 1e-4, 1, smoothstep(0.03, 0.15, rough)) * same * same;
        c.rgb = damp(c.rgb);
        sum += c.rgb * w;
        far += min(c.w, 300) * w;
        weight += w;
        m1 += c.rgb;
        m2 += c.rgb * c.rgb;
        n++;
    }
    float3 c = weight > 0 ? sum / weight : 0;
    far = weight > 0 ? far / weight : 0;
    float age = 0;
    float3 was = 0;
    if ((f.flags & FLAG_HISTORY) != 0) {
        // A flat mirror shows its picture as far behind it as the things stand before it.
        float4 q = mul(f.prev_clip_from_rel, float4(-v * (away + far * saturate(1 - rough * 2.5)) + f.eye_step, 1));
        float2 motion = tex2d[IMG_MOTION][id.xy].rg, uv = q.w > 0 ? q.xy / q.w * 0.5 + 0.5 : uv0 + motion, su = uv0 + motion;
        if (s.model == 1) uv = su;
        if (all(uv > 0) && all(uv < 1) && all(su > 0) && all(su < 1)) {
            // The last picture may have had another size, and fills only a part of its image.
            float2 before = fx_of(f).prev_size, room;
            tex2d[old].GetDimensions(room.x, room.y);
            float4 k = tex2d[IMG_KEEP + 1 - (f.frame & 1)][uint2(su * (before + 1) / 2)], g = tex2d[IMG_KEEP + 1 - (f.frame & 1)][uint2(uv * (before + 1) / 2)];
            float4 o = tex2d[old].SampleLevel(samplers[CLAMP], min(uv * before, before - 0.5) / room, 0);
            // Lacquer may ride with the eye and keep its distance.
            float expect = dot(rel + f.eye_step, f.prev_ahead);
            if (o.a > 0 && min(abs(k.x - expect), s.model == 1 ? abs(k.x - z) : 1e9) < 0.05 + expect * 0.02 / max(nv, 0.05) && dot(oct_decode(g.zw), s.normal) > 0.9) { was = damp(o.rgb * f.exposure.ratio); age = o.a; }
        }
    }
    // Without a ray of its own a place goes on with what it had.
    if (weight <= 0) { rw2d[now][id.xy] = age > 0 ? float4(undamp(was), max(age - 1, 1)) : float4(0, 0, 0, -1); return; }
    age = min(age + 1, silver ? 24 : rough < 0.1 ? 14 : 30);
    if (age > 1) {
        float3 mean = m1 / n, dev = sqrt(max(m2 / n - mean * mean, 0)) * 1.6 + mean * 0.15 + 0.002;
        was = clamp(was, min(mean - dev, c), max(mean + dev, c));
        c = lerp(was, c, silver && age > 4 ? min(2.5 * (own + 0.05) / age, 1) : 1 / age);
    }
    // A place without a past has only these few rays: their plain mean is a soft mirror, one of them alone would be a dot.
    if (age < 4) for (uint i = 0; i < 16; i++) {
        float2 o = RING[i % 8] * (i < 8 ? 7 : 13);
        int2 q = clamp(mid + int2(round(float2(o.x * cs - o.y * sn, o.x * sn + o.y * cs))), 0, last);
        float4 k = tex2d[IMG_KEEP + (f.frame & 1)][q];
        if (tex2d[IMG_MIRROR_AT][q].w <= 0 || abs(k.x - z) > z * 0.02 / max(nv, 0.05) + 0.03 || dot(oct_decode(k.zw), s.normal) < 0.8) continue;
        m1 += damp(tex2d[IMG_MIRROR_RAW][q].rgb);
        n++;
    }
    c = lerp(c, m1 / n, saturate((7 - age) / 6));
    rw2d[now][id.xy] = float4(undamp(c), age);
}
