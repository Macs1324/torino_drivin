// Raster passes. A pixel of the visibility buffer is `visible entry << 6 | triangle`; all ones means sky.
#include "mesh.slang"
//# pipe vis mesh=mesh_vis frag=frag_vis color=R32U depth=D32F test=GREATER_EQUAL write=1 cull=BACK
//# pipe vis_both mesh=mesh_vis frag=frag_vis color=R32U depth=D32F test=GREATER_EQUAL write=1
//# pipe vis_cut mesh=mesh_cut frag=frag_cut color=R32U depth=D32F test=GREATER_EQUAL write=1
//# pipe shadow mesh=mesh_shadow depth=D16 test=GREATER_EQUAL write=1 clamp=1
//# pipe shadow_cut mesh=mesh_shadow_cut frag=frag_shadow_cut depth=D16 test=GREATER_EQUAL write=1 clamp=1

struct V { float4 pos: SV_Position; };
struct P { nointerpolation uint id: ID; };
struct VCut { float4 pos: SV_Position; float2 uv: UV; };
struct PCut { nointerpolation uint id: ID; nointerpolation uint material: MATERIAL; nointerpolation uint thin: THIN; nointerpolation float fade: FADE; nointerpolation float lot: LOT; };

struct Meshlet { FrameData* f; uint instance; GpuMeshlet* m; uint entry; uint verts; uint tris; uint thin; };

// a.x region, a.y phase.
Meshlet meshlet_of(uint3 g) {
    FrameData* f = pc.f;
    uint region = pc.a.x, phase = pc.a.y, from = phase == 1 && region != 3 ? f.cull.first[region] : 0;
    uint at = from + g.x + g.y * 64;
    Meshlet r;
    r.f = f;
    r.entry = region_base(region) + at;
    r.verts = r.tris = 0;
    r.instance = 0;
    r.thin = 0;
    r.m = f.meshlets;
    if (at < min(f.cull.visible[region], region_cap(region))) {
        Visible v = f.visible[r.entry];
        r.instance = v.instance;
        r.thin = v.meshlet;
        r.m = f.meshlets + (v.meshlet & MESHLET_MASK);
        r.verts = r.m.counts & 255;
        r.tris = r.m.counts >> 8 & 255;
    }
    return r;
}
uint3 corners(Meshlet k, uint i) { uint t = k.f.triangles[k.m.tri_off + i]; return uint3(t, t >> 8, t >> 16) & 255; }
float4 clip(Meshlet k, uint view, uint i, out GpuVertex v) {
    v = k.f.vertices[k.m.vertex_off + i];
    float3 l = vertex_pos(k.f.meshes + k.f.instances[k.instance].mesh, v), n = 0;
    deform(k.f, k.instance, k.m.vertex_off + i, false, l, n);
    Xform x = now_xform(k.f, k.instance);
    if (view == 0 && is_wire(k.f, k.instance)) thicken(k.f, x, l);
    float4 c = mul(k.f.views[view].clip_from_rel, float4(x.point(l), 1));
    // Paint wins over the road it lies on, and iron over paint.
    GpuMaterial* m = k.f.materials + (k.m.counts >> 16);
    if (view == 0 && (m.model & 32768) != 0) c.z *= 1.0004 + 0.0008 * m.params[3];
    return c;
}

[shader("mesh")] [numthreads(64, 1, 1)] [outputtopology("triangle")]
void mesh_vis(uint3 g: SV_GroupID, uint i: SV_GroupIndex, OutputVertices<V, 64> v, OutputIndices<uint3, 64> t, OutputPrimitives<P, 64> p) {
    Meshlet k = meshlet_of(g);
    SetMeshOutputCounts(k.verts, k.tris);
    GpuVertex raw;
    if (i < k.verts) v[i].pos = clip(k, 0, i, raw);
    if (i < k.tris) { t[i] = corners(k, i); p[i].id = k.entry << 6 | i; }
}
[shader("fragment")]
uint frag_vis(P p): SV_Target { return p.id; }

uint kind_of(Meshlet k) {
    uint bits = k.instance < k.f.static_count ? k.f.instances[k.instance].flags : 0;
    return ((bits & 2) != 0 ? MODULE_BIT : 0) | ((bits & 8) != 0 ? WALL_BIT : 0);
}
// A number of its own for every triangle, the same in every picture. With one dice for all, ten layers of leaves in a pixel would hide no
// more than one, and the sky would shine through a whole crown.
float lot_of(Meshlet k, uint i) { return (((k.instance * 977 + (k.thin & MESHLET_MASK)) * 64 + i) * 2654435769u >> 8) / 16777216.0; }
[shader("mesh")] [numthreads(64, 1, 1)] [outputtopology("triangle")]
void mesh_cut(uint3 g: SV_GroupID, uint i: SV_GroupIndex, OutputVertices<VCut, 64> v, OutputIndices<uint3, 64> t, OutputPrimitives<PCut, 64> p) {
    Meshlet k = meshlet_of(g);
    SetMeshOutputCounts(k.verts, k.tris);
    GpuVertex raw;
    if (i < k.verts) { v[i].pos = clip(k, 0, i, raw); v[i].uv = vertex_uv(raw); }
    if (i < k.tris) { t[i] = corners(k, i); p[i].id = k.entry << 6 | i; p[i].material = k.m.counts >> 16; p[i].thin = (k.thin & ~MESHLET_MASK) | (is_wire(k.f, k.instance) ? WIRE_BIT : k.instance < k.f.static_count && (kind_of(k) & MODULE_BIT) == 0 ? POST_BIT : 0) | (k.instance < k.f.static_count && (k.f.instances[k.instance].flags & INST_SWAY) != 0 ? TREE_BIT : 0) | kind_of(k); p[i].fade = fade_of(k.f, k.instance); p[i].lot = lot_of(k, i); }
}
// This pipeline draws both faces, for leaves and grilles. Whole things pass through it while they change their level: their backs stay hidden.
bool one_sided(uint material) { uint m = pc.f.materials[material].model; return (m & (512 | 1024)) == 0 && (m & 255) != 3; }
// `dice` 0 to 1 is another number in every picture. From far a texel of a railing or a twig holds bars and gaps at once: a fixed limit
// would show solid patches or nothing there, so such a pixel is drawn as often as it is full.
void cut(uint material, float2 uv, float dice) {
    GpuMaterial* m = pc.f.materials + material;
    if ((m.model & 4096) != 0) uv *= m.uv_scale;
    if ((m.model & 1024) == 0 || m.albedo == 0) return;
    Texture2D<float4> t = tex2d[NonUniformResourceIndex(m.albedo)];
    float2 size;
    t.GetDimensions(size.x, size.y);
    float2 dx = ddx(uv) * size, dy = ddy(uv) * size;
    float far = saturate(sqrt(max(dot(dx, dx), dot(dy, dy))) - 0.5);
    // Far away one plain look is enough: a wood fills the picture many times over.
    float a = far < 1 ? t.Sample(samplers[WRAP_ANISO], uv).a : t.SampleGrad(samplers[WRAP], uv, ddx(uv), ddy(uv)).a;
    if (a < ((m.model & 32768) != 0 ? 0.03 : lerp(0.5, 0.04 + 0.92 * dice, far))) discard;
}
[shader("fragment")]
uint frag_cut(VCut v, PCut p, bool front: SV_IsFrontFace): SV_Target { if (!front && one_sided(p.material) || gives_way(pc.f, v.pos, p.thin)) discard; if ((p.thin & WIRE_BIT) != 0) p.fade = wire_share(pc.f, pc.f.near / max(v.pos.z, 1e-7)) > 0 ? 1 : 0; if ((p.thin & POST_BIT) != 0) p.fade = saturate((pc.f.near / max(v.pos.z, 1e-7) - 0.5) / (POST_FAR - 0.5)); if ((p.thin & TREE_BIT) != 0 && (pc.f.materials[p.material].model & 255) == 3) p.fade = saturate((pc.f.near / max(v.pos.z, 1e-7) - LEAVES_NEAR) / (LEAVES_FAR - LEAVES_NEAR)); if (thinned(v.pos.xy, pc.f.frame, p.thin, p.fade)) discard; cut(p.material, v.uv, frac(ign(v.pos.xy + 31, pc.f.frame) + p.lot)); return p.id; }

[shader("mesh")] [numthreads(64, 1, 1)] [outputtopology("triangle")]
void mesh_shadow(uint3 g: SV_GroupID, uint i: SV_GroupIndex, OutputVertices<V, 64> v, OutputIndices<uint3, 64> t) {
    Meshlet k = meshlet_of(g);
    SetMeshOutputCounts(k.verts, k.tris);
    GpuVertex raw;
    if (i < k.verts) v[i].pos = clip(k, pc.a.x / BUCKETS, i, raw);
    if (i < k.tris) t[i] = corners(k, i);
}

[shader("mesh")] [numthreads(64, 1, 1)] [outputtopology("triangle")]
void mesh_shadow_cut(uint3 g: SV_GroupID, uint i: SV_GroupIndex, OutputVertices<VCut, 64> v, OutputIndices<uint3, 64> t, OutputPrimitives<PCut, 64> p) {
    Meshlet k = meshlet_of(g);
    SetMeshOutputCounts(k.verts, k.tris);
    GpuVertex raw;
    if (i < k.verts) { v[i].pos = clip(k, pc.a.x / BUCKETS, i, raw); v[i].uv = vertex_uv(raw); }
    if (i < k.tris) { t[i] = corners(k, i); p[i].id = 0; p[i].material = k.m.counts >> 16; p[i].thin = k.thin; p[i].fade = fade_of(k.f, k.instance); p[i].lot = 0; }
}
[shader("fragment")]
void frag_shadow_cut(VCut v, PCut p) {
    if (thinned(v.pos.xy, 0, 0, p.fade)) discard;
    GpuMaterial m = pc.f.materials[p.material];
    // One plain look: a crown lies over itself many times in a near map, and every layer of it asks.
    if ((m.model & 4096) != 0) v.uv *= m.uv_scale;
    if ((m.model & 1024) != 0 && m.albedo != 0 && tex2d[NonUniformResourceIndex(m.albedo)].Sample(samplers[WRAP], v.uv).a < ((m.model & 32768) != 0 ? 0.03 : 0.5)) discard;
}
