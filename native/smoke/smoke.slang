// Shaders of native.smoke. Each pipeline is one SPIR-V module; see build.sh.
#include "../../shaders/shared/types.slang"

[[vk::binding(0, 0)]] Texture2D<float4> tex[];
[[vk::binding(1, 0)]] RWTexture2D<float4> rw[];
[[vk::binding(2, 0)]] SamplerState samplers[16];
[[vk::binding(3, 0)]] RaytracingAccelerationStructure tlas[2];

// What the frame's ring region starts with.
struct Frame {
    float4 eye;
    float4 sun;
    float4 corner[3]; // of the mesh triangle, clip space
    float4 colour[3];
};
struct Push {
    Frame* frame;
    GpuInstance* unused;
    uint image;
    uint source;
};
[[vk::push_constant]] ConstantBuffer<Push, ScalarDataLayout> pc;

// 1. A sky gradient with a dot grid, written on the async queue.
[shader("compute")] [numthreads(8, 8, 1)]
void sky(uint3 id: SV_DispatchThreadID) {
    uint w, h;
    rw[pc.image].GetDimensions(w, h);
    float2 uv = (id.xy + 0.5) / float2(w, h);
    float3 c = lerp(float3(0.10, 0.25, 0.55), float3(0.85, 0.70, 0.50), uv.y);
    if (all(id.xy % 32 < 2)) c *= 0.6;
    rw[pc.image][id.xy] = float4(c, 1);
}

// 2. One primary ray and one shadow ray per pixel against the instanced cubes and the ground.
[shader("compute")] [numthreads(8, 8, 1)]
void trace(uint3 id: SV_DispatchThreadID) {
    uint w, h;
    rw[pc.image].GetDimensions(w, h);
    float2 uv = (id.xy + 0.5) / float2(w, h);
    float2 p = float2(uv.x * 2 - 1, 1 - uv.y * 2);
    float3 eye = pc.frame.eye.xyz;
    float3 f = normalize(-eye), r = normalize(cross(f, float3(0, 1, 0))), u = cross(r, f);
    RayDesc ray = { eye, 0.01, normalize(f * 1.6 + r * p.x + u * p.y), 100 };
    RayQuery<RAY_FLAG_FORCE_OPAQUE> q;
    q.TraceRayInline(tlas[0], RAY_FLAG_NONE, 0xFF, ray);
    q.Proceed();
    float3 c = tex[pc.source].SampleLevel(samplers[1], uv, 0).rgb;
    if (q.CommittedStatus() == COMMITTED_TRIANGLE_HIT) {
        uint inst = q.CommittedInstanceID(), prim = q.CommittedPrimitiveIndex();
        float3 hit = ray.Origin + ray.Direction * q.CommittedRayT();
        // Box faces come in pairs of triangles: -x +x -y +y -z +z.
        float3 n = 0;
        n[prim / 4] = (prim / 2) % 2 == 0 ? -1 : 1;
        n = normalize(mul(q.CommittedObjectToWorld3x4(), float4(n, 0)));
        float3 base = inst == 0 ? float3(0.55, 0.53, 0.50) : inst == 1 ? float3(0.80, 0.62, 0.30) : float3(0.55, 0.20, 0.14);
        RayDesc s = { hit + n * 0.002, 0.001, normalize(pc.frame.sun.xyz), 100 };
        RayQuery<RAY_FLAG_FORCE_OPAQUE | RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH> sq;
        sq.TraceRayInline(tlas[0], RAY_FLAG_NONE, 0xFF, s);
        sq.Proceed();
        float lit = sq.CommittedStatus() == COMMITTED_TRIANGLE_HIT ? 0 : max(0, dot(n, s.Direction));
        c = base * (0.25 + 0.9 * lit);
    }
    rw[pc.image][id.xy] = float4(c, 1);
}

// 3. One triangle out of a mesh shader.
struct V {
    float4 pos: SV_Position;
    float3 colour: COLOR;
};
[shader("mesh")] [numthreads(1, 1, 1)] [outputtopology("triangle")]
void tri_mesh(OutputVertices<V, 3> v, OutputIndices<uint3, 1> t) {
    SetMeshOutputCounts(3, 1);
    for (uint i = 0; i < 3; i++) v[i] = { pc.frame.corner[i], pc.frame.colour[i].rgb };
    t[0] = uint3(0, 1, 2);
}
[shader("fragment")]
float4 tri_frag(V v): SV_Target { return float4(v.colour, 1); }

// 4. A blended full-screen triangle, cut to a strip by the scissor.
[shader("vertex")]
float4 bar_vert(uint i: SV_VertexID): SV_Position { return float4(i == 1 ? 3.0 : -1.0, i == 2 ? 3.0 : -1.0, 0.5, 1); }
[shader("fragment")]
float4 bar_frag(): SV_Target { return float4(0, 0, 0, 0.5); }
