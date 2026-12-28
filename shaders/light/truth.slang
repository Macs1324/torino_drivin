// The slow, right picture: whole light paths from what the camera sees, added up over frames. Nothing is taken from
// probes, history or filters. It shares geometry, materials, lamps and sky with the live picture, so what differs is the light.
#include "rays.slang"
#include "probe.slang"
//# pipe truth compute=truth

float3 around_normal(float3 n, inout Rand rng) {
    float a = rng.next() * 2 * PI, y = 1 - 2 * rng.next(), r = sqrt(max(1 - y * y, 0));
    return normalize(n + float3(r * cos(a), y, r * sin(a)) * 0.999);
}
[shader("compute")] [numthreads(8, 8, 1)]
void truth(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= f.size)) return;
    float d = tex2d[IMG_DEPTH][id.xy].r;
    if (d == 0) { if (f.light.truth_count == 0) rw2d[IMG_TRUTH][id.xy] = 0; return; }
    float2 uv = (id.xy + 0.5) / f.size;
    float3 rel = rel_at(f, uv, d), v = -normalize(rel), at = f.eye + rel, sum = 0;
    float away = length(rel);
    Surface s = unpack(id.xy);
    float3 n = flat_normal(f, id.xy, d, rel, s.normal), start = at + n * (0.005 + away * 0.0008);
    Rand rng = rand_at(id.xy, f.light.truth_count * 7 + 1);
    float3 f0 = lerp(0.04, s.base, s.metal), diffuse = s.base * (1 - s.metal), key = key_of(f);
    // Sun and lamps on what the camera sees.
    float3 k = normalize(key + (float3(rng.next(), rng.next(), rng.next()) - 0.5) * 0.0093);
    float3 seen = direct(s, v, k, f0, diffuse, 1);
    if (any(seen > 0) && (dot(n, key) > 0 || s.model == 3)) sum += seen * f.sky.sun * clear_way(start, k, 600, MASK_ALL);
    uint* cell = grid_at(f, at);
    if (cell != nullptr) for (uint i = 0; i < cell[0]; i++) {
        LightRec* q = f.lights + cell[i + 1];
        float3 e = q.pos - at;
        float d2 = dot(e, e), len = sqrt(d2);
        float3 c = direct(s, v, e / len, f0, diffuse, 1) * lamp_light(q, e / len, d2);
        if (luma(c) > 0) sum += c * clear_way(start, e / len, lamp_reach(q, len), MASK_ALL);
    }
    // One path that leaves along the gloss or anywhere.
    float a = max(s.rough * s.rough, 0.001);
    float nv = max(dot(s.normal, v), 1e-3), gloss = clamp(luma(fresnel(f0, nv)) + s.coat * 0.3, 0.1, 0.9);
    float3 through, ray;
    bool shiny = rng.next() < gloss;
    if (shiny) {
        bool coat = s.coat > 0 && rng.next() < 0.5;
        float aa = coat ? 0.0025 : a;
        float3 h = facet_of(s.normal, v, aa, float2(rng.next(), rng.next())), fr = coat ? float3(0.04 + 0.96 * pow(1 - dot(v, h), 5)) * s.coat : fresnel(f0, saturate(dot(v, h)));
        ray = reflect(-v, h);
        float nl = dot(s.normal, ray), g = nl > 0 ? 2 * nl / (nl + sqrt(aa * aa + (1 - aa * aa) * nl * nl)) : 0;
        through = fr * g / gloss * (s.coat > 0 ? 2 : 1);
    } else {
        ray = around_normal(s.normal, rng);
        through = diffuse * (1 - fresnel(f0, nv)) * s.occlusion / (1 - gloss);
    }
    if (dot(ray, n) > 0) {
        float3 from = start, toward = ray;
        for (uint i = 0; i < f.light.truth_bounces; i++) {
            Hit h = shoot(f, from, toward, 1500, MASK_ALL, RAY_FLAG_CULL_BACK_FACING_TRIANGLES);
            if (!h.found) { sum += through * sky_from(f, toward); break; }
            Stuff q;
            sum += through * leaving(f, h, shiny && i == 0 ? h.t * max(a, 0.001) : max(h.t * 0.1, 0.05), rng, false, shiny && i == 0, q);
            from = h.at + h.normal * 0.01;
            if (q.glass) { through *= 0.04 + 0.96 * pow(1 - saturate(dot(h.normal, -toward)), 5); toward = reflect(toward, h.normal); continue; }
            through *= q.base;
            if (i > 2) { float live = min(luma(through) * 4, 0.95); if (rng.next() > live) break; through /= live; }
            toward = around_normal(h.normal, rng);
        }
    }
    sum += s.base * s.emission;
    if (any(isnan(sum)) || any(isinf(sum))) sum = 0;
    float4 all = f.light.truth_count == 0 ? 0 : rw2d[IMG_TRUTH][id.xy];
    all += float4(sum, 1);
    rw2d[IMG_TRUTH][id.xy] = all;
    rw2d[IMG_LIT][id.xy] = float4(min(through_air(f, all.rgb / max(all.a, 1), uv, away) * f.exposure.now, 60000), 1);
}
