// One ray a second pixel for the light that comes from everything around it, and one for the lamps' shadows.
// The light is kept as luminance by direction (two bands) and colour, so that the full-size normal can read it.
#define HAVE_CASCADES
#include "probe.slang"
//# pipe gather compute=gather
//# pipe gi_blend compute=gi_blend subgroup=32
//# pipe gi_clean compute=gi_clean

static const uint STEP = 2;
uint2 half_size(FrameData* f) { return (f.size + 1) / STEP; }
#define full_of half_pixel
float3 to_ycc(float3 c) { return float3(dot(c, float3(0.25, 0.5, 0.25)), dot(c, float3(0.5, 0, -0.5)), dot(c, float3(-0.25, 0.5, -0.25))); }

// What a ray brings that met nothing: the sky. Rays know rooms by their plain ceiling, and coffers and vaults reach above it, where every way up
// leads out through the house. Such a place looks down on the back of that ceiling, and gets the light of the room below.
float3 escaped(FrameData* f, float3 at, float3 from, float3 ray, float3 toward) {
    if (ray.y > 0 && open_sky(f, at, true) < 0.01) {
        Hit h = shoot(f, from, float3(0, -1, 0), 1.5, MASK_SHELL | MASK_THING, RAY_FLAG_NONE);
        if (h.found && h.back) return probe_light(f, h.at - float3(0, 0.4, 0), float3(0, -1, 0), toward);
    }
    return sky_from(f, ray) * night_lift(f);
}

[shader("compute")] [numthreads(8, 8, 1)]
void gather(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    // Every second place of the half-size picture in turn, like the squares of a chessboard.
    uint level = level_of(f, 0);
    if (level < 3) id.x = id.x * 2 + (id.y + f.frame & 1);
    if (any(id.xy >= half_size(f))) return;
    uint2 p = full_of(f, id.xy);
    float d = tex2d[IMG_DEPTH][p].r;
    rw2d[IMG_GI_RAW][id.xy] = 0;
    rw2d[IMG_GI_RAW2][id.xy] = float4(0, 0, 1, 0);
    if (d == 0) return;
    float3 rel = rel_at(f, (p + 0.5) / f.size, d), at = f.eye + rel;
    Surface s = unpack(p);
    float away = length(rel);
    float3 n = flat_normal(f, p, d, rel, s.normal);
    // In a corner depth mixes both walls, and such a normal leads out through one of them.
    if (dot(n, s.normal) < 0.8) n = s.normal;
    float3 from = at + n * (0.02 + away * 0.0015) - rel / away * (0.03 + away * 0.0005);
    // The ray scene knows no dents: start outside of what the lacquer was.
    if (s.model == 1) from += n * 0.12;
    else {
        // It knows trams and vans by a coarse shape: a ray from their ceiling would start behind it.
        uint vis = tex_u[IMG_VIS][p], who = vis == 0xffffffff ? 0 : f.visible[vis >> 6].instance;
        if (who >= f.static_count && (f.instances[who].flags & DYN_SKIN) == 0) from += n * 0.05;
    }
    Rand rng = rand_at(id.xy, f.frame);
    // Cosine lobe about the shading normal.
    float2 u = spread_at(id.xy, f.frame / 2, 13);
    float a = u.x * 2 * PI, y = 1 - 2 * u.y, r = sqrt(max(1 - y * y, 0));
    float3 ray = normalize(s.normal + float3(r * cos(a), y, r * sin(a)) * 0.998);
    if (dot(ray, n) < 0.01) ray = normalize(ray - n * (dot(ray, n) - 0.02));
    float3 c;
    // The lowest level asks the probes in the ray's direction and sends none.
    if (level == 0) c = probe_light(f, at, ray, -rel / away);
    else {
    Hit h = shoot(f, from, ray, level == 1 ? 60 : 300, MASK_ALL, RAY_FLAG_CULL_BACK_FACING_TRIANGLES);
    // What does not leave the recess meets its other side, which is lit about half as well.
    if (s.model == 11 && inside(f, from, ray, h.t)) c = probe_light(f, at, s.normal, -rel / away) * 0.12;
    else if (h.found) { Stuff q; c = leaving(f, h, max(h.t * 0.5, 0.2), rng, true, false, q); } else if (level == 1) c = probe_light(f, at + ray * 20, ray, ray); else c = escaped(f, at, from, ray, -rel / away);
    }
    // One bright spot must not own a pixel for a second.
    float cap = 0.02 + 0.3 * luma(irradiance(f.sky, s.normal)), l = luma(c);
    if (l > cap) { cap += luma(probe_light(f, at, s.normal, -rel / away)) * 12; c *= min(cap / l, 1); }
    float3 k = to_ycc(c);

    // Of all lamps one is asked whether it can see this place; its share of the light is its chance.
    float clear = 1;
    Lamps lamps = lamps_at(f, at);
    if (lamps.count != 0) {
        float total = 0, pick = rng.next();
        uint chosen = 0xffffffff;
        float3 v = -rel / away, f0 = lerp(0.04, s.base, s.metal), diffuse = max(s.base * (1 - s.metal), 0.02);
        uint n_all = lamps.count, n_some = min(n_all, 8);
        float lift = rng.next(), gap = n_all / float(max(n_some, 1));
        for (uint i = 0; i < n_some; i++) {
            uint which = min(uint((i + lift) * gap), n_all - 1);
            LightRec* q = lamp_of(f, lamps, which);
            float3 e = q.pos - at;
            float d2 = dot(e, e);
            float w = luma(lamp_light(q, e / sqrt(d2), d2) * (direct(s, v, e / sqrt(d2), f0, diffuse, 1) + 1e-4));
            if (w <= 0) continue;
            total += w;
            float share = w / total;
            if (pick < share) { chosen = which; pick /= share; } else pick = (pick - share) / (1 - share);
        }
        if (chosen != 0xffffffff) {
            LightRec* q = lamp_of(f, lamps, chosen);
            float3 e = q.pos + (float3(rng.next(), rng.next(), rng.next()) - 0.5) * 0.3 - at;
            float len = length(e);
            clear = clear_way(from, e / len, lamp_reach(q, len), MASK_ALL);
            if (s.model == 11 && clear > 0 && inside(f, from, e / len, len)) clear = 0;
        }
    }
    rw2d[IMG_GI_RAW][id.xy] = float4(k.x, k.x * ray);
    rw2d[IMG_GI_RAW2][id.xy] = float4(k.yz, clear, 0);
}

struct Key { float z; float3 n; };
// Eye distance and normal of a half-size pixel.
Key key_at(FrameData* f, uint2 p) {
    uint2 q = full_of(f, p);
    float d = tex2d[IMG_DEPTH][q].r;
    Key k;
    k.z = d == 0 ? 0 : f.near / d;
    uint b = tex_u[IMG_GB1][q];
    k.n = oct_decode(float2(b & 4095, b >> 12 & 4095) / 4095 * 2 - 1);
    return k;
}

// Joins this frame with the ones before. IMG_KEEP remembers eye distance and age.
[shader("compute")] [numthreads(8, 8, 1)]
void gi_blend(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    uint2 size = half_size(f);
    if (any(id.xy >= size)) return;
    uint2 full = full_of(f, id.xy);
    Key key = key_at(f, id.xy);
    float4 a, b;
    if (level_of(f, 0) >= 3 || (id.x + id.y + f.frame & 1) == 0) { a = tex2d[IMG_GI_RAW][id.xy]; b = tex2d[IMG_GI_RAW2][id.xy]; }
    else {
        // The square between: what its neighbours on the same surface found.
        float4 sa = 0, sb = 0;
        float sum = 1e-6;
        for (uint i = 0; i < 4; i++) {
            int2 q = int2(id.xy) + (i < 2 ? int2(int(i) * 2 - 1, 0) : int2(0, int(i) * 2 - 5));
            if (any(q < 0) || any(q >= int2(size))) continue;
            Key o = key_at(f, uint2(q));
            float w = o.z == 0 ? 0 : exp(-abs(o.z - key.z) / (key.z * 0.03 + 0.02)) * pow(saturate(dot(o.n, key.n)), 8) + 1e-4;
            sa += tex2d[IMG_GI_RAW][q] * w;
            sb += tex2d[IMG_GI_RAW2][q] * w;
            sum += w;
        }
        a = sa / sum; b = sb / sum;
        if (sum < 1e-4) b.z = 1;
    }
    if (key.z == 0) { rw2d[IMG_GI_A][id.xy] = 0; rw2d[IMG_GI_A2][id.xy] = float4(0, 0, 1, 0); rw2d[pc.a.x][id.xy] = 0; return; }
    float age = 0;
    float4 olda = 0, oldb = 0;
    float2 motion = tex2d[IMG_MOTION][full].rg, uv = (full + 0.5) / f.size + motion;
    if ((f.flags & FLAG_HISTORY) != 0 && fx_of(f).since >= 2 && all(uv > 0) && all(uv < 1)) {
        float3 rel = rel_at(f, (full + 0.5) / f.size, tex2d[IMG_DEPTH][full].r), was = rel + f.eye_step;
        float expect = dot(was, f.prev_ahead);
        // What the eye rides in keeps its distance, whatever the eye does.
        uint vis = tex_u[IMG_VIS][full];
        bool rides = vis != 0xffffffff && f.visible[vis >> 6].instance >= f.static_count;
        // The last picture may have had another size.
        int2 before = int2((fx_of(f).prev_size + 1) / STEP);
        float2 g = uv * before - 0.5;
        int2 low = int2(floor(g));
        float2 t = g - low;
        float sum = 0;
        for (uint k = 0; k < 4; k++) {
            int2 o = int2(k & 1, k >> 1), q = low + o;
            if (any(q < 0) || any(q >= before)) continue;
            float4 m = tex2d[pc.a.y][q];
            float w = (o.x == 1 ? t.x : 1 - t.x) * (o.y == 1 ? t.y : 1 - t.y) + 1e-3;
            float3 n = oct_decode(m.zw);
            // Along a grazing surface the distance changes much from pixel to pixel.
            float slope = max(abs(dot(key.n, normalize(rel))), 0.05);
            if (min(abs(m.x - expect), rides ? abs(m.x - key.z) : 1e9) > expect * 0.01 / slope + 0.05 || dot(n, key.n) < 0.7) continue;
            olda += tex2d[IMG_GI_OLD][q] * w;
            oldb += tex2d[IMG_GI_OLD2][q] * w;
            age += m.y * w;
            sum += w;
        }
        if (sum > 0.01) { olda /= sum; oldb /= sum; age /= sum; } else age = 0;
    }
    age = min(age + 1, 40);
    // A place just seen for the first time starts from the probes and its neighbours.
    // Its probe is asked by a ray: corners start anew in every frame, and a guess would leak there for good.
    if (age <= 1) {
        float3 rel = rel_at(f, (full + 0.5) / f.size, tex2d[IMG_DEPTH][full].r);
        Rand rng = rand_at(id.xy, f.frame + 7777);
        float3 c = to_ycc(probe_guess(f, f.eye + rel, key.n, rng));
        olda = float4(c.x, c.x * 0.66 * key.n); oldb = float4(c.yz, b.z, 0);
        a = lerp(olda, a, 0.25); b = float4(lerp(oldb.xy, b.xy, 0.25), b.zw);
    }
    // Lamps' shadows move with cars, so they forget sooner.
    float w = max(1 / age, 0.03), wl = max(1 / age, 0.07);
    rw2d[IMG_GI_A][id.xy] = lerp(olda, a, w);
    rw2d[IMG_GI_A2][id.xy] = float4(lerp(oldb.xy, b.xy, w), lerp(oldb.z, b.z, wl), age / 40);
    rw2d[pc.a.x][id.xy] = float4(key.z, age, oct_encode(key.n));
}

// What `gi_blend` noted of a half-size pixel: the same in one look.
Key noted(uint2 p) {
    float4 m = tex2d[pc.a.w][p];
    Key k = { m.x, oct_decode(m.zw) };
    return k;
}

// a.x: distance between taps, a.y and a.z: images to read and to write (each with its second one behind it), a.w: this frame's IMG_KEEP.
[shader("compute")] [numthreads(8, 8, 1)]
void gi_clean(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    uint2 size = half_size(f);
    if (any(id.xy >= size)) return;
    Key key = noted(id.xy);
    float4 a = tex2d[pc.a.y][id.xy], b = tex2d[pc.a.y + 1][id.xy];
    if (key.z == 0) { rw2d[pc.a.z][id.xy] = a; rw2d[pc.a.z + 1][id.xy] = b; return; }
    // How far a neighbour lies off this pixel's plane: the way to a place is its eye distance times a direction that changes evenly over the
    // picture, so its share along the normal needs no matrix for each of them.
    float2 full = (full_of(f, id.xy) + 0.5) / f.size, step = 2.0 / f.size;
    float here = dot(rel_at(f, full, f.near), key.n);
    float2 turn = float2(dot(rel_at(f, full + float2(step.x, 0), f.near), key.n), dot(rel_at(f, full + float2(0, step.y), f.near), key.n)) - here;
    float weight = 1, wl = 1, young = 1 - b.w, pixel = 2 * key.z / (f.focal_y * f.size.y) * 2;
    // The lining of a cab or a tram is lit through its windows by whatever goes by: few rays find them, so it takes the mean of a wider part.
    if (key.z < 14) {
        uint vis = tex_u[IMG_VIS][full_of(f, id.xy)], who = vis == 0xffffffff ? 0 : f.visible[vis >> 6].instance;
        if (who >= f.static_count && (f.instances[who].flags & DYN_SKIN) == 0) young = max(young, 0.85);
    }
    float4 sa = a;
    float3 sb = b.xyz;
    int gap = int(pc.a.x);
    for (int y = -1; y < 2; y++) for (int x = -1; x < 2; x++) {
        if (x == 0 && y == 0) continue;
        int2 q = int2(id.xy) + int2(x, y) * gap;
        if (any(q < 0) || any(q >= int2(size))) continue;
        Key o = noted(uint2(q));
        if (o.z == 0) continue;
        float off = o.z * (here + dot(turn, float2(x, y)) * gap) - key.z * here;
        // Off this pixel's plane, or turned away, it says nothing here.
        float w = (x == 0 || y == 0 ? 0.6 : 0.36) * exp(-abs(off) / (pixel * gap * 0.7 + 0.01) * 2) * pow(saturate(dot(o.n, key.n)), 24);
        float4 ca = tex2d[pc.a.y][q], cb = tex2d[pc.a.y + 1][q];
        float k = exp(-abs(ca.x - a.x) / (max(ca.x, a.x) * (0.35 + young * 3) + 1e-3));
        sa += ca * w * k;
        sb.xy += cb.xy * w * k;
        weight += w * k;
        // Shadows keep their edges once they have settled.
        float s = w * exp(-abs(cb.z - b.z) * (gap > 2 ? 9 : 4) * saturate(1.2 - young));
        sb.z += cb.z * s;
        wl += s;
    }
    rw2d[pc.a.z][id.xy] = sa / weight;
    rw2d[pc.a.z + 1][id.xy] = float4(sb.xy / weight, sb.z / wl, b.w);
}
