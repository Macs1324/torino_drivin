// The bindings, the constants of a frame and the buffers of the renderer.
#pragma once
#include "types.slang"
#include "slots.slang"
#include "../light/data.slang"

[[vk::binding(0, 0)]] Texture2D<float4> tex2d[];
[[vk::binding(0, 0)]] Texture2D<uint> tex_u[];
[[vk::binding(0, 0)]] Texture2DArray<float> tex_layers[];
[[vk::binding(0, 0)]] TextureCube<float4> tex_cube[];
[[vk::binding(0, 0)]] Texture3D<float4> tex3d[];
[[vk::binding(1, 0)]] RWTexture2D<float4> rw2d[];
[[vk::binding(1, 0)]] RWTexture2D<float2> rw_rg[];
[[vk::binding(1, 0)]] RWTexture2D<float> rw_r[];
[[vk::binding(1, 0)]] RWTexture2D<uint> rw_u[];
[[vk::binding(1, 0)]] RWTexture2DArray<float4> rw_layers[];
[[vk::binding(1, 0)]] RWTexture3D<float4> rw3d[];
[[vk::binding(2, 0)]] SamplerState samplers[16];
[[vk::binding(2, 0)]] SamplerComparisonState compare[16];
[[vk::binding(3, 0)]] RaytracingAccelerationStructure tlas[2];

static const uint WRAP_ANISO = 0, CLAMP = 1, POINT_CLAMP = 2, WRAP = 5, SHADOW_BORDER = 15, WRAP_U = 13, WRAP_SOFT = 14;
static const float PI = 3.14159265;

// View 0 is the camera, 1 to 5 are the shadow cascades as they are read, 6 is the cascade whose next picture is being drawn, in
// parts over some frames. All are relative to the camera's eye.
static const uint VIEWS = 8;
static const uint CASCADES = 5;
struct View {
    float4x4 clip_from_rel;
    float4 planes[5];  // dot(xyz, p) + w >= -radius is inside
    float lod_scale;   // pixels a metre, at 1 m for a perspective view
    uint ortho;
    uint role;         // the cascade's view, 1 to 5, also for view 6; 0 for the camera
    uint part;         // only every (part >> 8)th thing, from number part & 255 on
};

// Buckets of a view: opaque, two-sided, alpha-tested, glass.
static const uint BUCKETS = 4;
static const uint REGIONS = VIEWS * BUCKETS;
static const uint MAX_WORK = 786432;
static const uint MAX_LATE = 2097152; // all that stands: from within a tram everything may be hidden at once
static const uint MAX_LATE_MESHLETS = 262144;
static const uint MAX_SEEN = 131072;

// Of a shadow view: 0 whole and 2 cut-out triangles of what stands, 1 and 3 the same of what moves.
// What stands goes through view 6, or 7 for the two near cascades, or into those two at once. The same numbers are in render/frame.blood.
uint region_cap(uint r) {
    uint v = r / 4, k = r % 4;
    if (v == 0) return k == 0 ? 589824 : k == 1 ? 131072 : k == 2 ? 393216 : 32768;
    if (v == 6) return k == 0 ? 327680 : k == 2 ? 131072 : 0;
    if (v == 7) return k == 0 ? 131072 : k == 2 ? 32768 : 0;
    if (k == 1 || k == 3) return v > 3 ? 0 : v == 3 ? 65536 : k == 3 ? 32768 : 49152;
    return v > 2 ? 0 : k == 0 ? 131072 : 32768;
}
uint region_base(uint r) {
    uint v = r / 4, k = r % 4;
    if (v == 0) return k == 0 ? 0 : k == 1 ? 589824 : k == 2 ? 720896 : 1114112;
    if (v == 6) return k == 0 ? 1769472 : 2097152;
    if (v == 7) return k == 0 ? 2228224 : 2359296;
    // Each view: 131072 whole, 32768 cut out, 49152 and 32768 that move; the third sees a whole crowded square.
    if (v < 3) return 1146880 + (v - 1) * 245760 + (k == 0 ? 0 : k == 2 ? 131072 : k == 1 ? 163840 : 212992);
    return 1638400 + (k == 3 ? 65536 : 0);
}

struct Work { uint instance; uint meshlet; uint count_view; };
struct Visible { uint instance; uint meshlet; };
struct Groups { uint x, y, z; };

struct CullState {
    uint work_count[2];
    uint late_count;
    uint late_meshlets;
    uint visible[REGIONS]; // also beyond what fits, so that the CPU sees what is lost
    uint first[REGIONS];   // of phase 2: what phase 1 had drawn
    uint triangles;
    uint seen_count;
};
// Indirect arguments, apart from the counters because a buffer has one state at a time.
struct CullArgs {
    Groups work[2];
    Groups late;
    Groups late_small;
    Groups draw[2 * REGIONS]; // phase * REGIONS + region
    Groups seen;
};

// `material` is the first bone of a skinned body. `dents`: first and, from bit 16, count.
struct DynExtra { float prev[12]; uint material; float fade; uint weight_shift; uint dents; };

struct Exposure {
    float now;   // what lit values are multiplied by
    float ratio; // now / the last frame's
    float ev;
    float grey;  // metered luminance, cd/m2
    uint bins[128];
    float4 white; // what makes the light under this roof white, and how much of a roof there is
};

struct SkyState {
    float4 sh[9];  // sky and ground radiance, cosine-weighted, irradiance / pi
    float3 sun;    // illuminance at the ground, lux, on a plane facing the sun
    float shade;   // sky irradiance on level ground, lux
};

struct LightRec { float3 pos; float lumens; float3 dir; float kelvin; float range; float cone; uint kind; uint tint; }; // tint: 3 x 10 bits, a quarter of the colour at luminance 1

struct FrameData {
    GpuVertex* vertices;
    uint* triangles;
    GpuMeshlet* meshlets;
    GpuMesh* meshes;
    GpuInstance* instances;
    GpuCell* cells;
    GpuMaterial* materials;
    DynExtra* extras;
    Work* work;
    uint* late;
    Visible* late_small;
    Visible* visible;
    CullState* cull;
    CullArgs* args;
    Exposure* exposure;
    SkyState* sky;
    LightRec* lights;
    View* views;
    uint* signals;                // contract.SIG_*, one a group
    float4x4 clip_from_rel;       // jittered
    float4x4 rel_from_clip;       // jittered
    float4x4 clip_from_rel_flat;  // no jitter
    float4x4 prev_clip_from_rel;  // no jitter, relative to the previous eye
    float3 eye;
    float near;
    float3 prev_eye;
    float seconds;
    float3 eye_step;              // eye - prev_eye
    float dt;
    float3 right;
    float focal_x;
    float3 up;
    float focal_y;
    float3 ahead;
    float aspect;
    float3 prev_right;
    float prev_focal_x;
    float3 prev_up;
    float prev_focal_y;
    float3 prev_ahead;
    uint frame;
    float3 sun_dir;
    float cos_sun;                // of the disc's radius
    float3 moon_dir;
    float haze;
    float3 sun_colour;            // illuminance above the air, lux
    float cloud;
    uint2 size;                   // of the render targets
    uint2 out_size;
    float2 jitter;                // pixels
    float2 prev_jitter;
    uint2 pyramid;                // size of level 0
    uint static_count;
    uint dyn_count;
    uint cell_count;
    uint light_count;
    uint flags;
    uint debug_view;
    float exposure_scale;         // 2^bias
    float exposure_fixed;         // 0 means automatic
    float wet;
    float puddle;
    float cascade_far[5];
    float cascade_texel[5];       // metres
    float grain;
    uint signal_count;
    uint kept_views;              // bit i: shadow view i holds what stands from an earlier frame, only what moves is drawn
    uint shadow_layers;           // 4 bits a cascade: the layer of IMG_SHADOW that holds what stands
    float lamps_far;              // metres to which street lamps are lights of their own; 0 by day
    float ease;                   // of detail: 1, less while the card is behind and the picture cannot get smaller
    float fill;                   // of whoever stands before the lens at night: Camera.fill
    float spare;
    LightData* light;
    uint* seen;                   // cell | view << 27
};

// The layer of IMG_SHADOW with what stands in cascade `k`. Layers 5 to 7 hold what moves in the three near ones.
uint still_layer(FrameData* f, uint k) { return f.shadow_layers >> (k * 4) & 15; }

struct Push { FrameData* f; uint64_t pass; uint4 a; };
[[vk::push_constant]] ConstantBuffer<Push, ScalarDataLayout> pc;

// ---- Small tools ----

float2 oct_encode(float3 n) {
    n /= abs(n.x) + abs(n.y) + abs(n.z);
    return n.z >= 0 ? n.xy : (1 - abs(n.yx)) * select(n.xy >= 0, 1.0, -1.0);
}
float3 oct_decode(float2 e) {
    float3 n = float3(e, 1 - abs(e.x) - abs(e.y));
    float t = max(-n.z, 0);
    n.xy -= t * select(n.xy >= 0, 1.0, -1.0);
    return normalize(n);
}
float sn16(uint v) { return max(int(v << 16) >> 16, -32767) / 32767.0; }
int i16(uint v) { return int(v << 16) >> 16; }
float3 rgb8(uint v) { return float3(v & 255, v >> 8 & 255, v >> 16 & 255) / 255; }
uint hash(uint x) { x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu; return x ^ x >> 16; }
float3 hash_colour(uint x) { x = hash(x); return 0.25 + 0.75 * rgb8(x); }
float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }
// Gradient noise that a temporal filter removes well (Jimenez).
float ign(float2 p, uint frame) {
    p += 5.588238 * (frame % 64);
    return frac(52.9829189 * frac(dot(p, float2(0.06711056, 0.00583715))));
}

float3 rel_at(FrameData* f, float2 uv, float depth) {
    float4 p = mul(f.rel_from_clip, float4(uv * 2 - 1, depth, 1));
    return p.xyz / p.w;
}
float3 ray_at(FrameData* f, float2 uv) {
    float4 a = mul(f.rel_from_clip, float4(uv * 2 - 1, 1, 1));
    return normalize(a.xyz / a.w);
}
