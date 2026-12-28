// Visibility buffer to G-buffer and motion vectors.
#include "surface.slang"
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
// `grove`: a wood on the hill, whose crowns are lumps of one mesh. `at` is the place in the mesh.
void leaves(FrameData* f, inout Surface s, GpuInstance* it, float3 at, float deep, bool crown, bool grove) {
    float turn = crown || grove ? saturate(fx_of(f).season * 1.35 - 0.35 + 0.55 * ((it.seed & 255) / 255.0 - 0.3)) : 0;
    // Neighbouring twigs share a tone, crowns of a wood too.
    int3 q = int3(floor(at / (grove ? 7.0 : 0.8)));
    uint h = hash(uint(q.x + 57 * q.y * (grove ? 0 : 1) + 3571 * q.z) + it.seed);
    float twig = (h & 255) / 255.0, l = luma(s.base);
    s.base *= lerp(float3(0.78, 0.82, 0.9), float3(1.3, 1.22, 0.95), twig);
    float3 gold = lerp(float3(3.4, 2.1, 0.25), float3(2.6, 1.1, 0.25), saturate(turn * 1.4 - 0.6 + (h >> 8 & 255) / 255.0 * 0.4));
    s.base = saturate(lerp(s.base, l * gold, saturate(turn * 1.5 - twig * 0.6)));
    s.occlusion *= crown || grove ? lerp(0.45, 1, smoothstep(0.25, 0.9, deep)) : 1;
    if (grove) s.base *= lerp(0.45, 1, deep);
    s.rough = max(s.rough, 0.5);
}

// The river: small waves from drifting noise at four sizes, each fading where a pixel cannot hold it, over slow swells of the stream.
float water_height(float2 p, float t) { return tex3d[FX_NOISE].SampleLevel(samplers[WRAP], float3(p, t), 0).a; }
void ripple(FrameData* f, inout Surface s, float2 at, float away, float3 to_eye) {
    float2 slope = 0, stream = float2(0.28, -0.96) * 0.7;
    float lost = 0, wind = length(fx_of(f).wind), rough_up = 0.7 + saturate(wind / 8) * 0.9;
    // Calm lanes and ruffled ones.
    float lane = 0.45 + 1.1 * water_height(at / 210 - stream * f.seconds / 420, 0.4);
    for (uint i = 0; i < 4; i++) {
        float size = 26 * pow(0.38, float(i)), texel = size / 128, show = saturate(1.6 - away * 0.0011 * clamp(0.35 / max(to_eye.y, 0.01), 1, 5) / texel);
        float power = (0.042 + 0.012 * i) * rough_up * lane;
        lost += power * power * (1 - show);
        if (show <= 0) continue;
        float2 p = (at - stream * f.seconds * (1 + 0.25 * i)) / size;
        p = float2(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8) + i * 0.37;
        float t = f.seconds * 0.05 * (i + 1), h = water_height(p, t), e = 1.5 / 128;
        float2 g = float2(water_height(p + float2(e, 0), t) - h, water_height(p + float2(0, e), t) - h) / e / 6;
        slope += float2(g.x * 0.8 + g.y * 0.6, -g.x * 0.6 + g.y * 0.8) * power * 2.2 * show;
    }
    s.normal = normalize(float3(-slope.x, 1, -slope.y) + rings(f, at, away * 0.0011));
    // What a pixel cannot show as waves it shows as roughness.
    s.rough = clamp(0.09 + sqrt(lost) * 1.3, 0.09, 0.35);
    s.base = float3(0.035, 0.05, 0.04);
    s.metal = 0;
    s.coat = 0;
    s.model = 5;
    float n = dot(s.normal, to_eye);
    if (n < 0.02) s.normal = normalize(s.normal + to_eye * (0.02 - n));
}

[shader("compute")] [numthreads(8, 8, 1)]
void resolve(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= f.size)) return;
    uint vis = tex_u[IMG_VIS][id.xy];
    float2 px = 2.0 / f.size, ndc = (id.xy + 0.5) * px - 1;
    if (vis == 0xffffffff) {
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
    if (v.instance >= f.static_count) {
        uint ia = m.vertex_off + (t & 255), ib = m.vertex_off + (t >> 8 & 255), ic = m.vertex_off + (t >> 16 & 255);
        if ((it.flags & DYN_SKIN) != 0) { deform(f, v.instance, ia, true, oa, ignore); deform(f, v.instance, ib, true, ob, ignore); deform(f, v.instance, ic, true, oc, ignore); }
        deform(f, v.instance, ia, false, la, na); deform(f, v.instance, ib, false, lb, nb); deform(f, v.instance, ic, false, lc, nc);
        if ((it.flags & DYN_SKIN) == 0) { oa = la; ob = lb; oc = lc; }
    }
    if (is_wire(f, v.instance)) { thicken(f, x, la); thicken(f, x, lb); thicken(f, x, lc); oa = la; ob = lb; oc = lc; }
    float3 pa = x.point(la), pb = x.point(lb), pc_ = x.point(lc);
    Bary k = bary(mul(f.clip_from_rel, float4(pa, 1)), mul(f.clip_from_rel, float4(pb, 1)), mul(f.clip_from_rel, float4(pc_, 1)), ndc, px);
    float3 p = pa * k.at.x + pb * k.at.y + pc_ * k.at.z;

    float4 q = mul(f.prev_clip_from_rel, float4(old.point(oa * k.at.x + ob * k.at.y + oc * k.at.z), 1));
    rw_rg[IMG_MOTION][id.xy] = q.w > 0 ? (q.xy / q.w - (ndc - f.jitter * px)) * 0.5 : 0;

    float2 ua = vertex_uv(a), ub = vertex_uv(b), uc = vertex_uv(c);
    Tap s = { ua * k.at.x + ub * k.at.y + uc * k.at.z, ua * k.dx.x + ub * k.dx.y + uc * k.dx.z, ua * k.dy.x + ub * k.dy.y + uc * k.dy.z };
    if ((f.materials[material_of(f, v.instance, m)].model & 8192) != 0) {
        // Ground: world x and z in metres.
        float s0 = f.materials[material_of(f, v.instance, m)].uv_scale;
        float3 dx = pa * k.dx.x + pb * k.dx.y + pc_ * k.dx.z, dy = pa * k.dy.x + pb * k.dy.y + pc_ * k.dy.z;
        s.uv = (frac(f.eye.xz * s0) + p.xz * s0);
        s.dx = dx.xz * s0;
        s.dy = dy.xz * s0;
    }
    // Sharper by the upscale, since the temporal filter resolves output pixels.
    float sharpen = float(f.size.x) / f.out_size.x;
    s.dx *= sharpen;
    s.dy *= sharpen;
    float3 rest = ra * k.at.x + rb * k.at.y + rc * k.at.z, ln = na * k.at.x + nb * k.at.y + nc * k.at.z;
    float hurt = 0;
    if (v.instance >= f.static_count && f.extras[v.instance - f.static_count].dents >> 16 != 0) {
        ln = normalize(rna * k.at.x + rnb * k.at.y + rnc * k.at.z);
        hurt = dented(f, v.instance, rest, ln);
    }
    bool crown = v.instance < f.static_count && (it.flags & INST_SWAY) != 0;
    float deep = 0;
    if (crown) {
        // Light sees a crown, not single cards: normals lean to those of a ball, and the inside is dim.
        float3 out_ = (rest - float3(mesh.origin[0], mesh.origin[1] * 0.96, mesh.origin[2])) / (mesh.scale * 32767);
        deep = saturate(length(out_ * float3(1.25, 1.1, 1.25)));
        if ((f.materials[material_of(f, v.instance, m)].model & 255) == 3) ln = normalize(ln * (dot(ln, out_) < 0 ? -0.35 : 0.35) + normalize(out_ + float3(0, 0.12, 0)));
    }
    float3 n = x.normal(ln);
    float4 tan = vertex_tangent(a, na);
    float3 tangent = normalize(x.vector(tan.xyz * k.at.x + vertex_tangent(b, nb).xyz * k.at.y + vertex_tangent(c, nc).xyz * k.at.z));
    float3 to_eye = normalize(-p);
    GpuMaterial mat = f.materials[material_of(f, v.instance, m)];
    bool both = (mat.model & 512) != 0 || (mat.model & 255) == 3;
    // A crown's leaves have no back: both sides take the ball's normal.
    bool back = both && !(crown && (mat.model & 255) == 3) && dot(cross(pb - pa, pc_ - pa), to_eye) < 0;
    Surface face = surface(f, mat, it, s, n, float4(tangent, tan.w), to_eye, back, f.eye + p, rest, hurt);
    bool grove = (mat.model >> 16) == 9;
    if (grove) deep = smoothstep(2, 11, rest.y);
    // The side of a hole in a house wall lies behind the wall that rays know: see `inside` in light/rays.slang.
    if (face.model == 0 && v.instance < f.static_count && (it.flags & 2) != 0 && rest.z < -0.025 && rest.z > -1.05) face.model = 5;
    if (face.model == 3) leaves(f, face, it, rest, deep, crown, grove);
    if (mat.model >> 16 == 8) ripple(f, face, frac(f.eye.xz / 1024) * 1024 + p.xz, length(p), to_eye);
    Packed g = pack(face);
    rw2d[IMG_GB0][id.xy] = g.gb0;
    rw_u[IMG_GB1][id.xy] = g.gb1;
    rw2d[IMG_GB2][id.xy] = g.gb2;
}
