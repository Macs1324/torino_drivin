// Visibility buffer to G-buffer and motion vectors.
#include "surface.slang"
//# pipe resolve_sky compute=resolve_sky
//# pipe resolve_wall compute=resolve_wall
//# pipe resolve_ground compute=resolve_ground
//# pipe resolve_window compute=resolve_window
//# pipe resolve_green compute=resolve_green
//# pipe resolve_water compute=resolve_water
//# pipe resolve_thing compute=resolve_thing
//# pipe resolve compute=resolve

// Perspective-correct barycentrics and their screen derivatives from three clip-space corners.
struct Bary { float3 at, dx, dy; };
Bary bary(float4 a, float4 b, float4 c, float2 ndc, float2 px) {
    float3 w = 1 / float3(a.w, b.w, c.w);
    float2 p0 = a.xy * w.x, p1 = b.xy * w.y, p2 = c.xy * w.z;
    float d = 1 / determinant(float2x2(p2 - p1, p0 - p1));
    float3 ddx = float3(p1.y - p2.y, p2.y - p0.y, p0.y - p1.y) * d * w, ddy = float3(p2.x - p1.x, p0.x - p2.x, p1.x - p0.x) * d * w;
    float sx = ddx.x + ddx.y + ddx.z, sy = ddy.x + ddy.y + ddy.z;
    float2 v = ndc - p0;
    float iw = w.x + v.x * sx + v.y * sy, z = 1 / iw;
    Bary r;
    r.at = float3(z * (w.x + v.x * ddx.x + v.y * ddy.x), z * (v.x * ddx.y + v.y * ddy.y), z * (v.x * ddx.z + v.y * ddy.z));
    ddx *= px.x; ddy *= px.y; sx *= px.x; sy *= px.y;
    r.dx = (r.at * iw + ddx) / (iw + sx) - r.at;
    r.dy = (r.at * iw + ddy) / (iw + sy) - r.at;
    return r;
}

// Colour of leaves by tree, twig and season. Planes and limes turn yellow, then brown; evergreen shrubs do not.
void leaves(FrameData* f, inout Surface s, GpuInstance* it, float3 at, float deep, bool crown) {
    float turn = crown ? saturate(fx_of(f).season * 1.35 - 0.35 + 0.55 * ((it.seed & 255) / 255.0 - 0.3)) : 0;
    // Neighbouring twigs share a tone.
    int3 q = int3(floor(at / 0.8));
    uint h = hash(uint(q.x + 57 * q.y + 3571 * q.z) + it.seed);
    float twig = (h & 255) / 255.0, l = luma(s.base);
    s.base *= lerp(float3(0.78, 0.82, 0.9), float3(1.3, 1.22, 0.95), twig);
    float3 gold = lerp(float3(2.9, 2.0, 0.35), float3(2.4, 1.15, 0.32), saturate(turn * 1.4 - 0.6 + (h >> 8 & 255) / 255.0 * 0.4));
    s.base = saturate(lerp(s.base, l * gold, saturate(turn * 1.5 - twig * 0.6)));
    s.occlusion *= crown ? lerp(0.35, 1, smoothstep(0.25, 0.95, deep)) : 1;
    s.rough = max(s.rough, 0.5);
}

// One crown in the woods of the hill: oaks and chestnuts that turn at their own time, a few conifers.
float3 wood_colour(FrameData* f, float2 at, uint h) {
    float when = (h & 255) / 255.0, stand = blobs(at / 170) * 0.6 + blobs(at / 55 + 9) * 0.4;
    if ((h >> 16 & 15) == 0) return float3(0.016, 0.030, 0.014);
    float turn = saturate((fx_of(f).season * 1.5 - 0.2 + (stand - 0.5) * 1.1 + (when - 0.5) * 0.75) * 0.85);
    float3 green = lerp(float3(0.026, 0.044, 0.014), float3(0.050, 0.070, 0.020), (h >> 8 & 255) / 255.0);
    float3 warm = lerp(float3(0.150, 0.105, 0.022), float3(0.115, 0.055, 0.018), (h >> 20 & 255) / 255.0);
    return lerp(lerp(green, float3(0.095, 0.088, 0.022), saturate(turn * 2)), warm, saturate(turn * 2 - 1));
}
// `at` in the mesh, `w` in the world.
void grove(FrameData* f, inout Surface s, GpuInstance* it, float3 at, float2 w, float texel) {
    int2 q = int2(floor(at.xz / 6.7 + 100));
    float deep = smoothstep(1.5, 12, at.y), grain = clamp(luma(s.base) / 0.055, 0.45, 1.7);
    s.base = wood_colour(f, w, hash(uint(q.x + 57 * q.y) + it.seed)) * grain * lerp(0.4, 1, deep);
    // Boughs stand out as heaps of leaves with dark hollows between them, also where the mesh is coarse.
    float3 heap = float3(blobs(at.xz / 1.9), blobs(at.zy / 1.6 + 11), blobs(at.xy / 1.6 + 23));
    float3 leafy = float3(blobs(at.xz / 0.55 + 5), blobs(at.zy / 0.5 + 41), blobs(at.xy / 0.5 + 67));
    float show = saturate(1.6 - texel / 0.9), small = saturate(1.6 - texel / 0.3);
    heap = lerp(heap, heap * 0.55 + leafy * 0.45, small);
    float high = smoothstep(0.36, 0.64, (heap.x + heap.y + heap.z) / 3);
    s.base *= lerp(1, lerp(0.42, 1.4, high), show);
    s.occlusion *= lerp(0.35, 1, deep) * lerp(1, lerp(0.55, 1, high), show);
    s.normal = normalize(s.normal + (heap - 0.5) * 1.5 * show);
    s.rough = 0.8;
}
// Woods too far for single meshes: each cell of 9 m holds the dome of a crown, with shade between them.
void canopy(FrameData* f, inout Surface s, float3 n, float2 w, float texel) {
    float show = saturate(1.7 - texel / 3.2), best = 9;
    float2 p = w / 9, b = floor(p), out_ = 0;
    uint own = 0;
    for (int y = -1; y < 2; y++) for (int x = -1; x < 2; x++) {
        float2 c = b + float2(x, y);
        uint h = hash(uint(int(c.x)) * 7919 ^ hash(uint(int(c.y))));
        float2 o = p - c - 0.5 - (float2(h & 255, h >> 8 & 255) / 255 - 0.5) * 0.7;
        float d = dot(o, o) * (0.8 + 0.6 * (h >> 24) / 255.0);
        if (d < best) { best = d; own = h; out_ = o; }
    }
    float edge = saturate(sqrt(best) / 0.62), gap = lerp(1, 0.3, smoothstep(0.45, 1, edge));
    float2 rough = float2(blobs(w / 2.3), blobs(w / 2.3 + 31)) - 0.5;
    s.base = wood_colour(f, w, own) * lerp(0.74, gap, show) * (1 + show * rough.x * 0.5);
    s.occlusion = lerp(0.8, gap, show);
    // From far a wood is a rough thing: it keeps some of its crowns' relief as larger lumps.
    float2 lump = float2(blobs(w / 38 + 5), blobs(w / 38 + 77)) - 0.5;
    s.normal = normalize(n + float3(out_.x, 0, out_.y) * 1.5 * show + float3(lump.x, 0, lump.y) * 0.7 + float3(rough.x, 0, rough.y) * 0.8 * show);
    s.rough = 0.85;
}

// A lawn: patches of clover, dry places, worn ones. `up` is the height of a blade over the ground, below 0 for the ground itself.
void lawn(FrameData* f, inout Surface s, float2 w, float up, float texel) {
    float wide = blobs(w / 23) * 0.5 + blobs(w / 7 + 13) * 0.5, near = blobs(w / 1.6 + 3), fine = blobs(w / 0.31);
    float3 c = lerp(float3(0.026, 0.050, 0.013), float3(0.062, 0.088, 0.022), saturate(wide * 0.7 + near * 0.5 - 0.1));
    c = lerp(c, float3(0.150, 0.125, 0.052), smoothstep(0.50, 0.80, wide * 0.5 + near * 0.35 + fine * 0.15) * 0.75);
    c = lerp(c, luma(c) * float3(1.15, 1, 0.5), 0.25) * 0.78;
    s.base = c * clamp(luma(s.base) / 0.16, 0.5, 1.8) * lerp(float3(0.80, 0.90, 0.66), 1, saturate(up / 0.09));
    // Blades take the light of the ground they stand on, whichever way they face, and start in its colour: the ground stands for the thick of
    // the grass. Were it earth in shade, each tuft would lie on black like a twig.
    if (up >= 0) { s.occlusion *= lerp(0.6, 1, saturate(up / 0.09)); s.normal = normalize(float3(near - 0.5, 1.6, fine - 0.5)); } else { s.occlusion *= 0.6; s.normal = normalize(lerp(s.normal, float3(near - 0.5, 1.6, fine - 0.5), 0.5)); }
    float season = fx_of(f).season, falls = fall_at(f, w).r;
    Litter leaf = litter(w, saturate(season * 1.2 - 0.15) * (0.03 + falls * lerp(0.6, 1.8, smoothstep(0.3, 0.7, blobs(w / 3.1 + 57)))), texel);
    s.base = lerp(s.base * (1 - 0.4 * leaf.shade), leaf.base, leaf.cover);
    s.rough = 1;
    // Grass lets the sun through, so it is not black against the light.
    s.model = 3;
}

// The river: small waves from drifting noise at four sizes, each fading where a pixel cannot hold it, in calm lanes and ruffled ones.
float water_height(float2 p, float t) { return tex3d[FX_NOISE].SampleLevel(samplers[WRAP], float3(p, t), 0).a; }
// The same through a cubic spline (Sigg and Hadwiger): close by, the plain mean between two texels has a kink at each, and a lamp glints in steps.
float water_soft(float2 p, float t) {
    float2 q = p * 128 - 0.5, b = floor(q), a = q - b, a2 = a * a, a3 = a2 * a;
    float2 w0 = (1 - a) * (1 - a) * (1 - a) / 6, w1 = (4 - 6 * a2 + 3 * a3) / 6, w3 = a3 / 6, w2 = 1 - w0 - w1 - w3;
    float2 g0 = w0 + w1, g1 = w2 + w3, h0 = (b - 0.5 + w1 / g0) / 128, h1 = (b + 1.5 + w3 / g1) / 128;
    return g0.y * (g0.x * water_height(h0, t) + g1.x * water_height(float2(h1.x, h0.y), t)) + g1.y * (g0.x * water_height(float2(h0.x, h1.y), t) + g1.x * water_height(h1, t));
}
// White water at the Michelotti weir: distance below its crest, and streaks that the stream draws out.
float froth(FrameData* f, float2 w, bool steep) {
    static const float2 A = float2(1026, 721), ALONG = float2(0.703, 0.711), DOWN = float2(0.711, -0.703);
    float2 o = w - A;
    float x = dot(o, ALONG), z = dot(o, DOWN);
    if (z < -3 || z > 60 || x < -12 || x > 142) return 0;
    float t = f.seconds;
    float2 q = float2(x, z - t * 1.6);
    float streak = blobs(float2(q.x * 1.3, q.y * 0.35)) * 0.5 + blobs(q * float2(3.1, 1.4) + 7) * 0.3 + blobs(q * 7 + 31) * 0.2;
    if (steep) return smoothstep(0.22, 0.6, streak + 0.25 * saturate(z / 3));
    float much = z < 0 ? 0 : exp(-z / 11.0) * (0.75 + 0.5 * blobs(float2(x * 0.12, t * 0.1)));
    return smoothstep(0.98 - much, 1.18 - much * 0.8, streak + 0.35);
}
void ripple(FrameData* f, inout Surface s, float3 n, float2 at, float away, float3 to_eye) {
    float2 slope = 0, stream = float2(0.55, -0.55) * 0.5;
    float lost = 0, wind = length(fx_of(f).wind), rough_up = 0.55 + saturate(wind / 8) * 1.1;
    float lane = lerp(0.35, 1.6, smoothstep(0.35, 0.75, water_height(at / 260 - stream * f.seconds / 520, 0.4)));
    for (uint i = 0; i < 4; i++) {
        float size = 15 * pow(0.36, float(i)), texel = size / 128, show = saturate(1.6 - away * 0.0011 * clamp(0.35 / max(to_eye.y, 0.01), 1, 5) / texel);
        float power = (0.009 + 0.012 * i) * rough_up * lane;
        lost += power * power * (1 - show);
        if (show <= 0) continue;
        float2 p = (at - stream * f.seconds * (1 + 0.25 * i)) / size;
        p = float2(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8) + i * 0.37;
        float t = f.seconds * 0.05 * (i + 1), e = 1.5 / 128;
        float2 g;
        if (away * 0.002 < texel) { float h = water_soft(p, t); g = float2(water_soft(p + float2(e, 0), t) - h, water_soft(p + float2(0, e), t) - h) / e / 6; }
        else { float h = water_height(p, t); g = float2(water_height(p + float2(e, 0), t) - h, water_height(p + float2(0, e), t) - h) / e / 6; }
        slope += float2(g.x * 0.8 + g.y * 0.6, -g.x * 0.6 + g.y * 0.8) * power * 2.2 * show;
    }
    bool steep = n.y < 0.985;
    s.normal = normalize(float3(-slope.x, 1, -slope.y) + rings(f, at, away * 0.0011));
    if (steep) s.normal = normalize(n + float3(slope.x, 0, slope.y) * 3);
    // What a pixel cannot show as waves it shows as roughness.
    s.rough = clamp(0.055 + sqrt(lost) * 1.3, 0.055, 0.3);
    // Silt and algae: a murky green that light enters for half a metre.
    s.base = lerp(float3(0.030, 0.044, 0.022), float3(0.042, 0.052, 0.026), lane * 0.6);
    // Lamps stand low and far: nearly all their light is thrown back by the surface, and the silt below stays dark.
    s.base *= lerp(1, float3(0.30, 0.34, 0.50), saturate((-0.02 - f.sun_dir.y) * 8));
    s.metal = 0;
    s.coat = 0;
    s.model = 5;
    float white = froth(f, at, steep);
    if (white > 0) {
        s.base = lerp(s.base, float3(0.72, 0.74, 0.72), white);
        s.rough = lerp(s.rough, 0.7, white);
        if (white > 0.4) s.model = 0;
    }
    float d = dot(s.normal, to_eye);
    if (d < 0.02) s.normal = normalize(s.normal + to_eye * (0.02 - d));
}

// The material of the ground under paint or iron at a place in the world, all ones when there is none. `deep` is how far below.
uint under(FrameData* f, float3 at, out float deep) {
    deep = 0;
    float3 from = at + float3(0, 0.05, 0);
    if (!all(abs(from) < 1e5)) return 0xffffffff;
    // What lies on the ground lies close above it; the ground is the first thing below that is not flat.
    for (uint i = 0; i < 3; i++) {
        RayQuery<RAY_FLAG_NONE> q;
        RayDesc r = { from, 0.0, float3(0, -1, 0), 0.4 };
        q.TraceRayInline(tlas[0], RAY_FLAG_FORCE_OPAQUE, 1, r);
        q.Proceed();
        if (q.CommittedStatus() != COMMITTED_TRIANGLE_HIT) return 0xffffffff;
        RayRec rec = f.light.records[q.CommittedInstanceID()];
        if (rec.kind != 0) return 0xffffffff;
        uint k = f.light.shell_info[rec.first + q.CommittedPrimitiveIndex()] & 255;
        deep = at.y - from.y + q.CommittedRayT();
        if ((f.materials[k].model & 32768) == 0) return (f.materials[k].model & 8192) != 0 ? k : 0xffffffff;
        from.y -= q.CommittedRayT() + 0.002;
    }
    return 0xffffffff;
}

// One pixel of a tile that holds nothing but the kinds `K`.
void resolve_as<let K: uint>(uint2 at) {
    FrameData* f = pc.f;
    uint3 id = uint3(at, 0);
    if (any(id.xy >= f.size)) return;
    uint vis = tex_u[IMG_VIS][id.xy];
    float2 px = 2.0 / f.size, ndc = (id.xy + 0.5) * px - 1;
    if (K == K_SKY || vis == 0xffffffff) {
        // The sky moves with the camera's rotation only.
        float4 q = mul(f.prev_clip_from_rel, float4(ray_at(f, (id.xy + 0.5) / f.size), 0));
        float2 now = ndc - f.jitter * px;
        rw_rg[IMG_MOTION][id.xy] = q.w > 0 ? (q.xy / q.w - now) * 0.5 : 0;
        rw2d[IMG_GB0][id.xy] = 0;
        rw_u[IMG_GB1][id.xy] = 0;
        rw2d[IMG_GB2][id.xy] = float4(0, 0, 0, 1);
        return;
    }
    Visible v = f.visible[vis >> 6];
    GpuMeshlet* m = f.meshlets + (v.meshlet & MESHLET_MASK);
    GpuInstance* it = f.instances + v.instance;
    GpuMesh* mesh = f.meshes + it.mesh;
    uint t = f.triangles[m.tri_off + (vis & 63)];
    GpuVertex a = f.vertices[m.vertex_off + (t & 255)], b = f.vertices[m.vertex_off + (t >> 8 & 255)], c = f.vertices[m.vertex_off + (t >> 16 & 255)];
    Xform x = now_xform(f, v.instance), old = prev_xform(f, v.instance);
    float3 la = vertex_pos(mesh, a), lb = vertex_pos(mesh, b), lc = vertex_pos(mesh, c);
    float3 oa = la, ob = lb, oc = lc;
    float3 na = vertex_normal(a), nb = vertex_normal(b), nc = vertex_normal(c), ignore = 0;
    float3 ra = la, rb = lb, rc = lc, rna = na, rnb = nb, rnc = nc;
    bool moves = (K & K_THING) != 0 && v.instance >= f.static_count, wire = (K & K_RARE) != 0 && is_wire(f, v.instance);
    if (moves) {
        uint ia = m.vertex_off + (t & 255), ib = m.vertex_off + (t >> 8 & 255), ic = m.vertex_off + (t >> 16 & 255);
        if ((it.flags & DYN_SKIN) != 0) { deform(f, v.instance, ia, true, oa, ignore); deform(f, v.instance, ib, true, ob, ignore); deform(f, v.instance, ic, true, oc, ignore); }
        deform(f, v.instance, ia, false, la, na); deform(f, v.instance, ib, false, lb, nb); deform(f, v.instance, ic, false, lc, nc);
        if ((it.flags & DYN_SKIN) == 0) { oa = la; ob = lb; oc = lc; }
    }
    if (wire) { thicken(f, x, la); thicken(f, x, lb); thicken(f, x, lc); oa = la; ob = lb; oc = lc; }
    float3 pa = x.point(la), pb = x.point(lb), pc_ = x.point(lc);
    Bary k = bary(mul(f.clip_from_rel, float4(pa, 1)), mul(f.clip_from_rel, float4(pb, 1)), mul(f.clip_from_rel, float4(pc_, 1)), ndc, px);
    float3 p = pa * k.at.x + pb * k.at.y + pc_ * k.at.z;

    float4 q = mul(f.prev_clip_from_rel, float4(old.point(oa * k.at.x + ob * k.at.y + oc * k.at.z), 1));
    rw_rg[IMG_MOTION][id.xy] = q.w > 0 ? (q.xy / q.w - (ndc - f.jitter * px)) * 0.5 : 0;

    float2 ua = vertex_uv(a), ub = vertex_uv(b), uc = vertex_uv(c);
    Tap s = { ua * k.at.x + ub * k.at.y + uc * k.at.z, ua * k.dx.x + ub * k.dx.y + uc * k.dx.z, ua * k.dy.x + ub * k.dy.y + uc * k.dy.z };
    GpuMaterial mat = f.materials[material_of(f, v.instance, m)];
    // Paint and iron are drawn on the ground they lie on.
    Tap on = s;
    GpuMaterial* over = nullptr;
    if ((K & K_RARE) != 0 && (mat.model & 32768) != 0 && (mat.model & 8192) == 0) {
        float deep = 0;
        uint below = under(f, f.eye + p, deep);
        if (below != 0xffffffff) { over = f.materials + material_of(f, v.instance, m); mat = f.materials[below]; p -= normalize(-p) * deep / max(normalize(-p).y, 0.05); }
    }
    if ((K & K_GROUND) != 0 && (mat.model & 8192) != 0) {
        // Ground: world x and z in metres.
        float3 dx = pa * k.dx.x + pb * k.dx.y + pc_ * k.dx.z, dy = pa * k.dy.x + pb * k.dy.y + pc_ * k.dy.z;
        s.uv = f.eye.xz + p.xz;
        s.dx = dx.xz;
        s.dy = dy.xz;
    }
    // Sharper by the upscale, since the temporal filter resolves output pixels.
    float sharpen = float(f.size.x) / f.out_size.x;
    s.dx *= sharpen;
    s.dy *= sharpen;
    on.dx *= sharpen;
    on.dy *= sharpen;
    float3 rest = ra * k.at.x + rb * k.at.y + rc * k.at.z, ln = na * k.at.x + nb * k.at.y + nc * k.at.z;
    float hurt = 0;
    if (moves && f.extras[v.instance - f.static_count].dents >> 16 != 0) {
        ln = normalize(rna * k.at.x + rnb * k.at.y + rnc * k.at.z);
        hurt = dented(f, v.instance, rest, ln);
    }
    bool crown = (K & K_GREEN) != 0 && v.instance < f.static_count && (it.flags & INST_SWAY) != 0;
    float deep = 0;
    if (crown) {
        // Light sees a crown, not single cards: normals lean to those of a ball, and the inside is dim.
        float3 out_ = (rest - float3(mesh.origin[0], mesh.origin[1] * 0.96, mesh.origin[2])) / (mesh.scale * 32767);
        deep = saturate(length(out_ * float3(1.25, 1.1, 1.25)));
        if ((f.materials[material_of(f, v.instance, m)].model & 255) == 3) ln = normalize(ln * (dot(ln, out_) < 0 ? -0.55 : 0.55) + normalize(out_ + float3(0, 0.12, 0)));
    }
    float3 n = x.normal(ln);
    float4 tan = vertex_tangent(a, na);
    float3 tangent = normalize(x.vector(tan.xyz * k.at.x + vertex_tangent(b, nb).xyz * k.at.y + vertex_tangent(c, nc).xyz * k.at.z));
    float3 to_eye = normalize(-p);
    bool both = (mat.model & 512) != 0 || (mat.model & 255) == 3;
    // A crown's leaves have no back: both sides take the ball's normal.
    bool back = both && !(crown && (mat.model & 255) == 3) && dot(cross(pb - pa, pc_ - pa), to_eye) < 0;
    Sight see = {};
    see.bent = min(dot(na, nb), dot(nb, nc)) < 0.9992 * dot(na, na);
    if ((K & K_WINDOW) != 0 && (mat.model & 255) == 2) {
        see.dx = (pa * k.dx.x + pb * k.dx.y + pc_ * k.dx.z) * sharpen;
        see.dy = (pa * k.dy.x + pb * k.dy.y + pc_ * k.dy.z) * sharpen;
        see.away = length(p);
        float2 d1 = ub - ua, d2 = uc - ua;
        float det = d1.x * d2.y - d2.x * d1.y;
        if (abs(det) > 1e-9) see.unit = float2(length((pb - pa) * d2.y - (pc_ - pa) * d1.y), length((pc_ - pa) * d1.x - (pb - pa) * d2.x)) / abs(det);
        see.bits = a.pos_z_tangent >> 16;
        see.told = a.normal & 15 | (a.normal >> 16 & 15) << 4;
        // A drawn wall keeps other things there.
        if ((mat.model & 16384) != 0) tangent = cross(float3(0, 1, 0), n);
    }
    Surface face = surface<K>(f, mat, it, s, n, float4(tangent, tan.w), to_eye, back, f.eye + p, rest, hurt, see, over, on, id.xy);
    // A lit room moves behind its window as it stands, not as the glass does; by day the glass mostly mirrors.
    if ((K & K_WINDOW) != 0 && face.behind > 0.3 && face.emission > 0 && dusk(f) > 0.5 && v.instance < f.static_count) {
        q = mul(f.prev_clip_from_rel, float4(p - to_eye * face.behind + f.eye_step, 1));
        if (q.w > 0) rw_rg[IMG_MOTION][id.xy] = (q.xy / q.w - (ndc - f.jitter * px)) * 0.5;
    }
    uint class_ = mat.model >> 16;
    float2 world = f.eye.xz + p.xz;
    float texel = length(p) * 2 / (f.focal_y * f.size.y);
    // The side of a hole in a house wall lies behind the wall that rays know: see `inside` in light/rays.slang.
    // A shallow panel looks out like the wall itself: rays that start on it are already outside.
    // Not so the piers and vaults of an arcade: they stand in the open.
    if (face.model == 0 && v.instance < f.static_count && (it.flags & (2 | 64)) == 2 && rest.z < (ln.z > 0.7 ? -0.12 : -0.05) && rest.z > -1.05) {
        face.model = 11;
        // A varnished ledge would mirror the sky as water does.
        if (ln.y > 0.7) { face.rough = max(face.rough, 0.8); face.coat = 0; }
    }
    // How much of the pixel the wire fills; the light pass mixes in what is behind.
    if (wire) { face.model = 6; face.occlusion = wire_share(f, length(p)); }
    if ((K & K_WATER) != 0 && class_ == 8) ripple(f, face, n, world, length(p), to_eye);
    else if ((K & K_GREEN) != 0 && class_ == 9) grove(f, face, it, rest, world, texel);
    else if ((K & K_GREEN) != 0 && class_ == 10) canopy(f, face, n, world, texel);
    else if ((K & K_GREEN) != 0 && class_ == 11) lawn(f, face, world, (mat.model & 8192) != 0 ? -1 : max(rest.y, 0), texel);
    else if ((K & K_GREEN) != 0 && face.model == 3) leaves(f, face, it, rest, deep, crown);
    // Where the shape turns within a pixel its highlight is spread over that pixel, or hair and mouldings glitter in white dots
    // (Kaplanyan 2016).
    if (face.model != 1 && face.model != 5 && (mat.model & 8192) == 0) {
        float3 nx = na * k.dx.x + nb * k.dx.y + nc * k.dx.z, ny = na * k.dy.x + nb * k.dy.y + nc * k.dy.z;
        face.rough = saturate(sqrt(sqrt(pow(face.rough, 4) + min(0.5 * (dot(nx, nx) + dot(ny, ny)), 0.18))));
    }
    Packed g = pack(face);
    rw2d[IMG_GB0][id.xy] = g.gb0;
    rw_u[IMG_GB1][id.xy] = g.gb1;
    rw2d[IMG_GB2][id.xy] = g.gb2;
}

// A list's tiles, one a group.
[shader("compute")] [numthreads(8, 8, 1)] void resolve_sky(uint3 g: SV_GroupID, uint3 l: SV_GroupThreadID) { uint2 t; if (tile_at(g.xy, t)) resolve_as<HOLDS[0]>(t * 8 + l.xy); }
[shader("compute")] [numthreads(8, 8, 1)] void resolve_wall(uint3 g: SV_GroupID, uint3 l: SV_GroupThreadID) { uint2 t; if (tile_at(g.xy, t)) resolve_as<HOLDS[1]>(t * 8 + l.xy); }
[shader("compute")] [numthreads(8, 8, 1)] void resolve_ground(uint3 g: SV_GroupID, uint3 l: SV_GroupThreadID) { uint2 t; if (tile_at(g.xy, t)) resolve_as<HOLDS[2]>(t * 8 + l.xy); }
[shader("compute")] [numthreads(8, 8, 1)] void resolve_window(uint3 g: SV_GroupID, uint3 l: SV_GroupThreadID) { uint2 t; if (tile_at(g.xy, t)) resolve_as<HOLDS[3]>(t * 8 + l.xy); }
[shader("compute")] [numthreads(8, 8, 1)] void resolve_green(uint3 g: SV_GroupID, uint3 l: SV_GroupThreadID) { uint2 t; if (tile_at(g.xy, t)) resolve_as<HOLDS[4]>(t * 8 + l.xy); }
[shader("compute")] [numthreads(8, 8, 1)] void resolve_water(uint3 g: SV_GroupID, uint3 l: SV_GroupThreadID) { uint2 t; if (tile_at(g.xy, t)) resolve_as<HOLDS[5]>(t * 8 + l.xy); }
[shader("compute")] [numthreads(8, 8, 1)] void resolve_thing(uint3 g: SV_GroupID, uint3 l: SV_GroupThreadID) { uint2 t; if (tile_at(g.xy, t)) resolve_as<HOLDS[6]>(t * 8 + l.xy); }
[shader("compute")] [numthreads(8, 8, 1)] void resolve(uint3 g: SV_GroupID, uint3 l: SV_GroupThreadID) { uint2 t; if (tile_at(g.xy, t)) resolve_as<K_ALL>(t * 8 + l.xy); }
