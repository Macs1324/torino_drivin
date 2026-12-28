// Three loads of a known size, for docs/spikes/S1.md. They touch real data but make no picture.
#include "../geom/mesh.slang"
//# pipe spike_rays compute=rays
//# pipe spike_bounce compute=bounce
//# pipe spike_mesh mesh=mesh_load frag=frag_load color=R32U depth=D32F test=GREATER_EQUAL write=1 cull=BACK
//# pipe spike_fill compute=fill

float shoot(float3 from, float3 dir, float reach, out uint hit) {
    RayQuery<RAY_FLAG_NONE> q;
    RayDesc r = { from, 0.01, dir, reach };
    q.TraceRayInline(tlas[0], RAY_FLAG_FORCE_OPAQUE, 0xff, r);
    while (q.Proceed()) {}
    bool found = q.CommittedStatus() == COMMITTED_TRIANGLE_HIT;
    hit = found ? q.CommittedPrimitiveIndex() + q.CommittedInstanceID() * 65536 : 0;
    return found ? q.CommittedRayT() : reach;
}

[shader("compute")] [numthreads(8, 8, 1)]
void rays(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= f.size)) return;
    uint hit;
    float t = shoot(f.eye, ray_at(f, (id.xy + 0.5) / f.size), 2000, hit);
    // The first round counts how often the ray meets what the raster pass drew.
    if (pc.a.x != 0) {
        uint* count = (uint*)pc.pass;
        float d = tex2d[IMG_DEPTH][id.xy].r, away = length(rel_at(f, (id.xy + 0.5) / f.size, max(d, 1e-7)));
        if (d > 0) InterlockedAdd(count[0], 1);
        if (d > 0 && abs(t - away) < 0.5 + away * 0.01) InterlockedAdd(count[1], 1);
    }
    rw2d[IMG_LIT][id.xy] = float4(t / 100, (hit & 255) / 255.0, (hit >> 8 & 255) / 255.0, 1);
}

// A random direction from each visible point: no two neighbours agree.
[shader("compute")] [numthreads(8, 8, 1)]
void bounce(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= f.size)) return;
    float d = tex2d[IMG_DEPTH][id.xy].r;
    if (d == 0) { rw2d[IMG_LIT][id.xy] = 0; return; }
    float3 p = rel_at(f, (id.xy + 0.5) / f.size, d), n = oct_decode(float2(tex_u[IMG_GB1][id.xy] & 4095, tex_u[IMG_GB1][id.xy] >> 12 & 4095) / 4095.0 * 2 - 1);
    uint h = hash(id.x + hash(id.y + hash(f.frame)));
    float z = (h & 0xffff) / 32768.0 - 1, a = (h >> 16) / 65536.0 * 2 * PI, k = sqrt(1 - z * z);
    uint hit;
    float t = shoot(f.eye + p + n * 0.05, normalize(n + float3(k * cos(a), k * sin(a), z) * 0.999), 200, hit);
    rw2d[IMG_LIT][id.xy] = float4(t / 100, 0, 0, 1);
}

struct V { float4 pos: SV_Position; };
struct P { nointerpolation uint id: ID; };
[shader("mesh")] [numthreads(64, 1, 1)] [outputtopology("triangle")]
void mesh_load(uint3 g: SV_GroupID, uint i: SV_GroupIndex, OutputVertices<V, 64> v, OutputIndices<uint3, 64> t, OutputPrimitives<P, 64> p) {
    FrameData* f = pc.f;
    uint at = g.x + g.y * 64;
    GpuMeshlet* m = f.meshlets + pc.a.x + at;
    uint verts = at < pc.a.y ? m.counts & 255 : 0, tris = at < pc.a.y ? m.counts >> 8 & 255 : 0;
    SetMeshOutputCounts(verts, tris);
    GpuMesh* mesh = f.meshes + m.mesh;
    if (i < verts) v[i].pos = mul(f.clip_from_rel, float4(vertex_pos(mesh, f.vertices[m.vertex_off + i]) - f.eye, 1));
    if (i < tris) { uint k = f.triangles[m.tri_off + i]; t[i] = uint3(k, k >> 8, k >> 16) & 255; p[i].id = at << 6 | i; }
}
[shader("fragment")]
uint frag_load(P p): SV_Target { return p.id; }

[shader("compute")] [numthreads(8, 8, 1)]
void fill(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= f.out_size)) return;
    rw2d[pc.a.y][id.xy] = tex2d[pc.a.x].SampleLevel(samplers[CLAMP], (id.xy + 0.5) / f.out_size, 0) * 0.99;
}
