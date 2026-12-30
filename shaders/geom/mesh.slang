// Vertex work shared by the raster passes and the resolve, so that both see the same triangle.
#pragma once
#include "../fx/fx.slang"

struct Xform {
    float3 r0, r1, r2;
    float3 at;  // relative to an eye
    float3 point(float3 p) { return float3(dot(r0, p), dot(r1, p), dot(r2, p)) + at; }
    float3 vector(float3 v) { return float3(dot(r0, v), dot(r1, v), dot(r2, v)); }
    // By the cofactors: right for non-uniform scales.
    float3 normal(float3 n) {
        return normalize(float3(dot(cross(r1, r2), n), dot(cross(r2, r0), n), dot(cross(r0, r1), n)));
    }
    float scale() {
        float3 x = float3(r0.x, r1.x, r2.x), y = float3(r0.y, r1.y, r2.y), z = float3(r0.z, r1.z, r2.z);
        return sqrt(max(dot(x, x), max(dot(y, y), dot(z, z))));
    }
};

Xform xform(float t[12], float3 eye) {
    Xform x;
    x.r0 = float3(t[0], t[1], t[2]);
    x.r1 = float3(t[4], t[5], t[6]);
    x.r2 = float3(t[8], t[9], t[10]);
    x.at = float3(t[3], t[7], t[11]) - eye;
    return x;
}
// `GpuInstance.flags` of moving things, as in actors/scene.blood.
static const uint INST_SWAY = 4, INST_TURF = 1024, DYN_SKIN = 0x40000, DYN_OWN = 0x80000;

// Trees lean with the wind: a shear that grows with height, with gusts that run over the city.
void sway(FrameData* f, inout Xform x, GpuInstance* it, float seconds) {
    Fx* q = fx_of(f);
    float speed = length(q.wind);
    if (speed < 0.05) return;
    float2 at = float2(it.transform[3], it.transform[11]), dir = q.wind / speed;
    float phase = (it.seed & 255) * 0.0245;
    float gust = 0.55 + 0.45 * sin(seconds * 0.7 - dot(at, dir) * 0.06 + phase * 0.3);
    float lean = min(speed * speed * 0.00018, 0.03) * gust, swing = min(speed * 0.0011, 0.014);
    float2 k = dir * (lean + swing * gust * sin(seconds * 1.9 + phase)) + float2(-dir.y, dir.x) * swing * 0.6 * sin(seconds * 1.37 + phase * 1.7);
    x.r0 += k.x * x.r1;
    x.r2 += k.y * x.r1;
}
Xform now_xform(FrameData* f, uint i) {
    Xform x = xform(f.instances[i].transform, f.eye);
    if (i < f.static_count && (f.instances[i].flags & INST_SWAY) != 0) sway(f, x, f.instances + i, f.seconds);
    return x;
}
Xform prev_xform(FrameData* f, uint i) {
    if (i >= f.static_count) return xform(f.extras[i - f.static_count].prev, f.prev_eye);
    Xform x = xform(f.instances[i].transform, f.prev_eye);
    if ((f.instances[i].flags & INST_SWAY) != 0) sway(f, x, f.instances + i, fx_of(f).prev_seconds);
    return x;
}

float3 vertex_pos(GpuMesh* m, GpuVertex v) {
    return float3(m.origin[0], m.origin[1], m.origin[2]) + m.scale * float3(i16(v.pos_xy), i16(v.pos_xy >> 16), i16(v.pos_z_tangent));
}
float2 vertex_uv(GpuVertex v) { return float2(f16tof32(v.uv & 0xffff), f16tof32(v.uv >> 16)); }
float3 vertex_normal(GpuVertex v) { return oct_decode(float2(sn16(v.normal), sn16(v.normal >> 16))); }
float4 vertex_tangent(GpuVertex v, float3 n) {
    uint bits = v.pos_z_tangent >> 16;
    float s = n.z < 0 ? -1 : 1, a = -1 / (s + n.z), b = n.x * n.y * a, w = (bits & 0x7fff) * (2 * PI / 32768);
    float3 b1 = float3(1 + s * n.x * n.x * a, s * b, -s * n.x), b2 = float3(b, s + n.y * n.y * a, -n.y);
    return float4(b1 * cos(w) + b2 * sin(w), (bits & 0x8000) != 0 ? -1 : 1);
}

// A bowl with folds in it. `slope` is the gradient of the depth.
static const float3 FOLD_A = float3(19, 11, 14), FOLD_B = float3(-8, 18, 12);
float dent_depth(DentRec d, float3 p, out float3 slope) {
    float3 o = p - d.pos;
    float k = 1 - dot(o, o) / (d.radius * d.radius);
    slope = 0;
    if (k <= 0) return 0;
    float a = dot(o, FOLD_A), b = dot(o, FOLD_B), fold = 1 + 0.16 * sin(a) * sin(b), h = d.depth * k * k;
    slope = h * 0.16 * (FOLD_A * cos(a) * sin(b) + FOLD_B * sin(a) * cos(b)) - o * (4 * d.depth * k * fold / (d.radius * d.radius));
    return h * fold;
}
// The normal of a dented surface from its place and normal at rest, for one pixel. Returns how badly it is hurt, 0 to 1.
float dented(FrameData* f, uint instance, float3 p, inout float3 n) {
    DynExtra* e = f.extras + (instance - f.static_count);
    float hurt = 0;
    float3 rest = n;
    for (uint i = e.dents & 0xffff, last = i + (e.dents >> 16); i < last; i++) {
        DentRec d = fx_of(f).dents[i];
        float3 slope;
        hurt = max(hurt, dent_depth(d, p, slope) / max(d.depth, 0.01) * saturate(d.depth * 6));
        n -= slope * dot(rest, d.dir);
    }
    n = normalize(n);
    return hurt;
}

// Bends a vertex of moving things: skinned people, dented cars. Every pass that places a vertex calls this.
// `index` is the vertex's number in the buffer, `old` asks for the last picture's pose.
void deform(FrameData* f, uint instance, uint index, bool old, inout float3 p, inout float3 n) {
    if (instance < f.static_count) return;
    DynExtra* e = f.extras + (instance - f.static_count);
    Fx* q = fx_of(f);
    if ((f.instances[instance].flags & DYN_SKIN) != 0) {
        Weight w = q.weights[index + e.weight_shift];
        float3 a = 0, b = 0;
        for (uint k = 0; k < 4; k++) {
            float g = (w.weights >> (k * 8) & 255) / 255.0;
            if (g == 0) continue;
            float* m = q.bones + ((e.material & 0x3fffffff) + (w.joints >> (k * 8) & 255) + (old && (e.material >> 30 & 1) != 0 ? 52 : 0)) * 12;
            for (uint r = 0; r < 3; r++) { float3 row = float3(m[r * 4], m[r * 4 + 1], m[r * 4 + 2]); a[r] += g * (dot(row, p) + m[r * 4 + 3]); b[r] += g * dot(row, n); }
        }
        p = a;
        n = normalize(b);
        return;
    }
    for (uint i = e.dents & 0xffff, last = i + (e.dents >> 16); i < last; i++) {
        DentRec d = q.dents[i];
        float3 slope, from = p;
        p += d.dir * dent_depth(d, from, slope);
        n = normalize(n - slope * dot(n, d.dir));
    }
}

// A wire never gets thinner than a pixel, or it would break into dots; `wire_share` says how much of that width it fills.
static const float WIRE = 0.008;
static const uint WIRE_BIT = 1u << 29;
// What stands still and is slender gives way close before the lens, as people and cars do: the camera passes through posts.
// Parts of a wall never do: no camera goes through them, and plates and bells are there to be read.
static const uint POST_BIT = 1u << 30;
static const float POST_FAR = 0.95;
// Leaves are gone altogether that close: a branch before the lens would fill the picture with dots.
static const uint TREE_BIT = 1u << 31;
static const float LEAVES_NEAR = 2.4, LEAVES_FAR = 2.8;
float wire_width(FrameData* f, float away) { return max(WIRE, 1.2 * away / (f.focal_y * f.size.y)); }
float wire_share(FrameData* f, float away) { float k = WIRE / wire_width(f, away); return k < 0.08 ? 0 : k; }
bool is_wire(FrameData* f, uint instance) { return instance < f.static_count && f.instances[instance].mesh == fx_of(f).wire; }
void thicken(FrameData* f, Xform x, inout float3 l) { l.yz *= wire_width(f, length(x.point(float3(l.x, 0, 0)))) / WIRE; }

// The low bits of `Visible.meshlet` are the meshlet. Above them stand 4 bits that thin out a tree changing its level,
// and one that takes the other half of the pattern.
static const uint MESHLET_MASK = 0xffffff;
// Between these distances facade modules (flag 2 of an instance) give way to the drawn wall (flag 8) in the same plane. Both follow
// one pattern, so that a pixel never has to choose between two equal depths.
static const float WALLS_FIRST = 244, WALLS_LAST = 256;
static const uint MODULE_BIT = 1, WALL_BIT = 2; // in the place of the meshlet, once that is known
bool gives_way(FrameData* f, float4 pos, uint code) {
    if ((code & (MODULE_BIT | WALL_BIT)) == 0) return false;
    float2 ray = (pos.xy / f.size * 2 - 1) / float2(f.focal_x, f.focal_y);
    float away = f.near / max(pos.z, 1e-7) * sqrt(1 + dot(ray, ray));
    bool far = ign(pos.xy, f.frame) < (away - WALLS_FIRST) / (WALLS_LAST - WALLS_FIRST);
    return far == ((code & MODULE_BIT) != 0);
}
bool thinned(float2 pixel, uint frame, uint code, float fade) {
    float n = ign(pixel, frame);
    uint k = code >> 24 & 15;
    if (k != 0) { bool out = n < k / 16.0; if (((code >> 28) & 1) != 0 ? !out : out) return true; }
    return fade < 1 && n >= fade;
}
float fade_of(FrameData* f, uint instance) { return instance < f.static_count ? 1 : f.extras[instance - f.static_count].fade; }

uint material_of(FrameData* f, uint instance, GpuMeshlet* m) {
    uint id = m.counts >> 16;
    // Moving things may bring their own paint.
    if (instance >= f.static_count) {
        uint own = (f.instances[instance].flags & DYN_SKIN) != 0 ? 0 : f.extras[instance - f.static_count].material;
        if (own != 0 && (f.materials[id].model & 255) == 1) return own;
    }
    return id;
}
