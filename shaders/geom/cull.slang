// Culling for all views at once: cells, instances, then meshlets. Phase 1 tests the camera against the last frame's
// depth pyramid with the last frame's transforms; what fails is tested again in phase 2 against this frame's pyramid.
#include "mesh.slang"
//# pipe cull_cells compute=cull_cells
//# pipe cull_seen compute=cull_seen
//# pipe cull_late compute=cull_late
//# pipe cull_meshlets compute=cull_meshlets
//# pipe cull_late_meshlets compute=cull_late_meshlets
//# pipe cull_args compute=cull_args

bool in_view(View* v, float3 c, float r) {
    for (uint i = 0; i < 5; i++) if (dot(v.planes[i].xyz, c) + v.planes[i].w < -r) return false;
    return true;
}

// True unless the pyramid proves that the sphere is behind something.
bool unhidden(FrameData* f, float3 c, float r, bool last) {
    if ((f.flags & FLAG_NO_HIDE) != 0) return true;
    float3 v = last ? float3(dot(f.prev_right, c), dot(f.prev_up, c), dot(f.prev_ahead, c)) : float3(dot(f.right, c), dot(f.up, c), dot(f.ahead, c));
    float2 focal = last ? float2(f.prev_focal_x, f.prev_focal_y) : float2(f.focal_x, f.focal_y);
    if (v.z < r + f.near) return true;
    float3 cr = v * r;
    float z2 = v.z * v.z - r * r;
    float vx = sqrt(v.x * v.x + z2), vy = sqrt(v.y * v.y + z2);
    float2 lo = float2((vx * v.x - cr.z) / (vx * v.z + cr.x), (vy * v.y - cr.z) / (vy * v.z + cr.y)) * focal;
    float2 hi = float2((vx * v.x + cr.z) / (vx * v.z - cr.x), (vy * v.y + cr.z) / (vy * v.z - cr.y)) * focal;
    // One pixel of slack covers the jitter. The last pyramid had the last picture's size.
    uint2 size = last ? fx_of(f).prev_size : f.size;
    float2 a = (float2(lo.x, -hi.y) * 0.5 + 0.5) * size - 1, b = (float2(hi.x, -lo.y) * 0.5 + 0.5) * size + 1;
    a = clamp(a, 0, size - 1);
    b = clamp(b, 0, size - 1);
    float side = max(b.x - a.x, b.y - a.y);
    uint level = uint(clamp(ceil(log2(max(side, 1))) - 1, 0, 9));
    uint2 p = uint2(a) >> (level + 1), q = uint2(b) >> (level + 1);
    if (any(q > p + 1)) { level = min(level + 1, 9); p = uint2(a) >> (level + 1); q = uint2(b) >> (level + 1); }
    // Wider than two texels of the coarsest level, as a stretch of road is on a large screen: four looks would miss its middle.
    if (any(q > p + 1)) return true;
    RWTexture2D<float> t = rw_r[NonUniformResourceIndex(IMG_PYRAMID + level)];
    float far = min(min(t[p], t[uint2(q.x, p.y)]), min(t[uint2(p.x, q.y)], t[q]));
    return f.near / (v.z - r) >= far;
}

// Metres. What the first picture of a place draws before it has any depth to test against, see test_instance.
static const float FIRST_NEAR = 60, FIRST_LARGE = 10;

// The coarsest level is cooked to stay within 4 times the error of the one before, but on average it is out by half of that,
// and its change is dithered. What a wood far away wins by it is a third of the picture's triangles.
static const float LAST = 2.2;
// A crown is all edge: a little more error shows nowhere, and a wooded hill across the river costs a third less.
static const float CROWN = 2.1;
static const float FACES = 0.5;
static const uint HANDFUL = 8;
// Pixels a metre between which the blades of a lawn thin out until only the lawn is left.
static const float TURF_ALL = 24, TURF_NONE = 15;

// Texels by which the sun, half a degree wide, blurs the shadow of a thing at `c` on the ground near the camera. The filter does the
// same (sun_shadow). A low sun reaches far: without this, whole avenues would be drawn leaf by leaf for the street at the car.
float blur(FrameData* f, uint view, float3 c) {
    return 0.0047 * dot(c, f.sun_dir.y < -0.12 ? f.moon_dir : f.sun_dir) * f.views[view].lod_scale;
}
// A detail level by its error in pixels, then its meshlets in handfuls of 8: most things have few, and a group of threads takes 8 handfuls.
void emit(FrameData* f, uint view, uint phase, uint instance, Xform x, float3 c, float r) {
    GpuMesh* m = f.meshes + f.instances[instance].mesh;
    View* v = f.views + view;
    float s = x.scale(), away = v.ortho != 0 ? 1 : max(length(c) - r, f.near);
    float px = s * v.lod_scale / away;
    float most = view == 0 ? ((f.instances[instance].flags & INST_SWAY) != 0 && instance < f.static_count ? CROWN : 1) : max(2.5, 0.6 * blur(f, view, c));
    // An error that shows on no wall takes the eyes and the mouth out of a face. Below 30 pixels a metre there is none to see.
    if (view == 0 && instance >= f.static_count && (f.instances[instance].flags & DYN_SKIN) != 0) most = lerp(1, FACES, saturate(px / 30 - 1));
    uint level = 0, last = 4;
    if (view == 0 && instance < f.static_count && (f.instances[instance].flags & INST_TURF) != 0) {
        if (px <= TURF_NONE) return;
        most = CROWN;
        last = 3;
        if (px < TURF_ALL) { emit_level(f, view, phase, instance, m, 2, min(uint((TURF_ALL - px) / (TURF_ALL - TURF_NONE) * 16), 15) << 24); return; }
    }
    for (uint l = 1; l < last; l++) {
        float error = l == 3 ? LAST * m.lod_error[1] : m.lod_error[l - 1];
        uint n = m.meshlet_count[l / 2] >> (l % 2 * 16) & 0xffff;
        if (n != 0 && error * px < most) level = l;
    }
    // Everything changes its level through a dither: the finer level leaves while the coarser one comes.
    if (view == 0 && level != 0) {
        bool wide = instance >= f.static_count || (f.instances[instance].flags & INST_SWAY) != 0;
        float error = (level == 3 ? LAST * m.lod_error[1] : m.lod_error[level - 1]) * px;
        if (error > most * (wide ? 0.75 : 0.9)) {
            uint k = uint(clamp((1 - error / most) * (wide ? 64 : 160), 1, 15)), come = 16 - k, stay = 16 - k;
            // Two crowns of half their leaves each let the sky through: the coarser one is all there before the finer one goes.
            if (wide && instance < f.static_count) { come = k < 8 ? 16 - 2 * k : 0; stay = k > 8 ? 2 * (16 - k) : 0; }
            emit_level(f, view, phase, instance, m, level, come << 24);
            uint finer = level - 1;
            while (finer > 0 && (m.meshlet_count[finer / 2] >> (finer % 2 * 16) & 0xffff) == 0) finer--;
            emit_level(f, view, phase, instance, m, finer, stay == 0 ? 0 : stay << 24 | 1u << 28);
            return;
        }
    }
    emit_level(f, view, phase, instance, m, level, 0);
}
void emit_level(FrameData* f, uint view, uint phase, uint instance, GpuMesh* m, uint level, uint thin) {
    uint n = m.meshlet_count[level / 2] >> (level % 2 * 16) & 0xffff, first = m.first_meshlet[level];
    uint items = (n + HANDFUL - 1) / HANDFUL, at;
    if (items == 0) return;
    InterlockedAdd(f.cull.work_count[phase], items, at);
    for (uint i = 0; i < items; i++) {
        if (at + i >= MAX_WORK / 2) return;
        Work w = { instance, first + i * HANDFUL | thin, min(n - i * HANDFUL, HANDFUL) | view << 8 | level << 12 };
        f.work[phase * (MAX_WORK / 2) + at + i] = w;
    }
}

void test_instance(FrameData* f, uint view, uint phase, uint instance) {
    GpuInstance* it = f.instances + instance;
    if (view != 0 && (it.flags & 1) != 0) return;
    Xform x = now_xform(f, instance);
    GpuMesh* m = f.meshes + it.mesh;
    float3 origin = float3(m.origin[0], m.origin[1], m.origin[2]), c = x.point(origin);
    float r = m.scale * 32767 * x.scale();
    // Limbs reach out of the body at rest.
    if (instance >= f.static_count && (it.flags & DYN_SKIN) != 0) r = r * 1.15 + 0.2;
    if (!in_view(f.views + view, c, r)) return;
    uint role = f.views[view].role;
    // Facade modules give way to the plain walls of their tile. For the camera each pixel of the band shows one or the other
    // (frag_cut), so what reaches into the band is drawn. Far cascades take the walls only.
    if ((it.flags & 2) != 0 && (role >= 4 || length(c) - r > WALLS_LAST)) return;
    if ((it.flags & 8) != 0 && role < 4 && length(c) + r < WALLS_FIRST) return;
    // Blades too thin to be drawn need no depth from before.
    if (view == 0 && (it.flags & INST_TURF) != 0 && instance < f.static_count && x.scale() * f.views[view].lod_scale <= TURF_NONE * max(length(c) - r, f.near)) return;
    // Too small for one shadow texel, or for the blur.
    if (view != 0 && r * f.views[view].lod_scale < max(1.5, 0.25 * blur(f, view, c))) return;
    if (view == 0 && (f.flags & FLAG_NO_CULL) == 0) {
        if (phase == 0) {
            Xform p = prev_xform(f, instance);
            // The first picture of a place has no depth from before: what is near or large goes first, the rest is tested against that.
            bool first = (f.flags & FLAG_PYRAMID) != 0 ? unhidden(f, p.point(origin), m.scale * 32767 * p.scale(), true) : length(c) - r < FIRST_NEAR || r > FIRST_LARGE;
            if (!first) {
                uint at;
                InterlockedAdd(f.cull.late_count, 1, at);
                // Where the list is full it is drawn untested: that costs a little, and nothing goes missing.
                if (at < MAX_LATE) { f.late[at] = instance; return; }
            }
        }
        if (phase == 1 && !unhidden(f, c, r, false)) return;
    }
    emit(f, view, phase, instance, x, c, r);
}

void see(FrameData* f, uint view, uint cell) {
    uint at;
    InterlockedAdd(f.cull.seen_count, 1, at);
    if (at < MAX_SEEN) f.seen[at] = cell | view << 27;
}

// A thread takes a cell, or beyond them a group of 64 moving instances, and asks every view.
[shader("compute")] [numthreads(64, 1, 1)]
void cull_cells(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (id.x >= f.cell_count) {
        // The two far cascades show only what stands. Bit 0 is set while the camera draws nothing.
        if ((id.x - f.cell_count) * 64 < f.dyn_count) for (uint v = f.kept_views & 1; v < 4; v++) see(f, v, id.x);
        return;
    }
    GpuCell c = f.cells[id.x];
    float3 at = float3(c.centre[0], c.centre[1], c.centre[2]) - f.eye;
    bool far = (c.flags & 2) != 0 && length(at) - c.radius > WALLS_LAST;
    if (c.count == 0 || far) return;
    for (uint v = 0; v < VIEWS; v++) {
        if ((f.kept_views >> v & 1) != 0 || (c.flags & 2) != 0 && f.views[v].role >= 4) continue;
        if (in_view(f.views + v, at, c.radius)) see(f, v, id.x);
    }
}

[shader("compute")] [numthreads(64, 1, 1)]
void cull_seen(uint3 g: SV_GroupID, uint i: SV_GroupIndex) {
    FrameData* f = pc.f;
    uint n = g.x + g.y * 64;
    if (n >= min(f.cull.seen_count, MAX_SEEN)) return;
    uint code = f.seen[n], view = code >> 27, cell = code & 0x7ffffff;
    if (cell >= f.cell_count) {
        uint d = (cell - f.cell_count) * 64 + i;
        if (d < f.dyn_count) test_instance(f, view, 0, f.static_count + d);
        return;
    }
    uint first = f.cells[cell].first_instance, part = f.views[view].part;
    if (i < f.cells[cell].count && (first + i) % max(part >> 8, 1) == (part & 255)) test_instance(f, view, 0, first + i);
}

[shader("compute")] [numthreads(64, 1, 1)]
void cull_late(uint3 g: SV_GroupID, uint i: SV_GroupIndex) {
    FrameData* f = pc.f;
    uint at = (g.x + g.y * 64) * 64 + i;
    if (at < min(f.cull.late_count, MAX_LATE)) test_instance(f, 0, 1, f.late[at]);
}

static const uint LATE = 254, NOWHERE = 255;
// The region to draw a meshlet from, LATE to ask again with this picture's depth, or NOWHERE.
uint region_of(FrameData* f, uint view, uint phase, uint instance, uint meshlet) {
    GpuMeshlet* m = f.meshlets + (meshlet & MESHLET_MASK);
    GpuMesh* mesh = f.meshes + f.instances[instance].mesh;
    uint model = f.materials[material_of(f, instance, m)].model;
    float3 local = float3(mesh.origin[0], mesh.origin[1], mesh.origin[2]) + mesh.scale * float3(i16(m.centre_xy), i16(m.centre_xy >> 16), i16(m.centre_z_radius));
    float radius = mesh.scale * (m.centre_z_radius >> 16);
    // Bounds and cones hold at rest only.
    bool skin = instance >= f.static_count && (f.instances[instance].flags & DYN_SKIN) != 0;
    bool bent = skin || instance >= f.static_count && f.extras[instance - f.static_count].dents >> 16 != 0;
    if (skin) { local = float3(mesh.origin[0], mesh.origin[1], mesh.origin[2]); radius = mesh.scale * 32767 * 1.15 + 0.2; }
    Xform x = now_xform(f, instance);
    float3 c = x.point(local);
    float r = radius * x.scale();
    if (!in_view(f.views + view, c, r)) return NOWHERE;
    uint kind = f.instances[instance].flags;
    bool module = (kind & 2) != 0, wall = (kind & 8) != 0;
    if (wall && f.views[view].role < 4 && length(c) + r < WALLS_FIRST) return NOWHERE;
    if (module && length(c) - r > WALLS_LAST) return NOWHERE;
    bool both_sides = (model & 512) != 0 || (model & 255) == 3;
    uint bucket = (model & 255) == 4 ? 3 : (model & 1024) != 0 ? 2 : both_sides ? 1 : 0;
    if (bucket < 2 && view == 0 && instance < f.static_count && !module && r < 1.5 && length(c) < POST_FAR + r) bucket = 2;
    if (bucket < 2 && view == 0 && (module || wall) && length(c) + r > WALLS_FIRST && length(c) - r < WALLS_LAST) bucket = 2;
    if (bucket < 2 && ((meshlet & ~MESHLET_MASK) != 0 || fade_of(f, instance) < 1 || view == 0 && is_wire(f, instance))) bucket = 2;
    if (view != 0) { if (bucket == 3 || (model & 32768) != 0) return NOWHERE; if (bucket == 1) bucket = 0; if (instance >= f.static_count) bucket++; }
    if (view == 0 && (f.flags & FLAG_NO_CULL) == 0) {
        if (!both_sides && (model & 1024) == 0 && !bent && (f.flags & FLAG_NO_CONE) == 0) {
            int4 k = int4(m.cone << 24, m.cone << 16, m.cone << 8, m.cone) >> 24;
            float cutoff = k.w / 127.0;
            float3 axis = x.normal(float3(k.xyz) / 127);
            if (cutoff < 1 && dot(c, axis) >= cutoff * length(c) + r) return NOWHERE;
        }
        if (phase == 0 && (f.flags & FLAG_PYRAMID) != 0) {
            Xform p = prev_xform(f, instance);
            if (!unhidden(f, p.point(local), radius * p.scale(), true)) return LATE;
        }
        if (phase == 1 && !unhidden(f, c, r, false)) return NOWHERE;
    }
    return view * BUCKETS + bucket;
}
// Threads that go to the same list ask for their places together: one by one they would stand in a queue at a few counters.
void put(FrameData* f, uint region, uint instance, uint meshlet) {
    uint tris = region < LATE ? f.meshlets[meshlet & MESHLET_MASK].counts >> 8 & 255 : 0, sum = WaveActiveSum(tris), was;
    if (WaveIsFirstLane() && sum != 0) InterlockedAdd(f.cull.triangles, sum, was);
    for (uint turn = 0; turn < 64 && region != NOWHERE; turn++) {
        if (region != WaveReadLaneFirst(region)) continue;
        uint n = WaveActiveCountBits(true), at = 0;
        if (WaveIsFirstLane()) { if (region == LATE) InterlockedAdd(f.cull.late_meshlets, n, at); else InterlockedAdd(f.cull.visible[region], n, at); }
        at = WaveReadLaneFirst(at) + WavePrefixCountBits(true);
        Visible v = { instance, meshlet };
        if (region == LATE) { if (at < MAX_LATE_MESHLETS) f.late_small[at] = v; }
        else if (at < region_cap(region)) f.visible[region_base(region) + at] = v;
        break;
    }
}

[shader("compute")] [numthreads(64, 1, 1)]
void cull_meshlets(uint3 g: SV_GroupID, uint i: SV_GroupIndex) {
    FrameData* f = pc.f;
    uint phase = pc.a.x, at = (g.x + g.y * 64) * (64 / HANDFUL) + i / HANDFUL;
    Work w = {};
    if (at < min(f.cull.work_count[phase], MAX_WORK / 2)) w = f.work[phase * (MAX_WORK / 2) + at];
    i %= HANDFUL;
    put(f, i < (w.count_view & 255) ? region_of(f, w.count_view >> 8 & 15, phase, w.instance, w.meshlet + i) : NOWHERE, w.instance, w.meshlet + i);
}

[shader("compute")] [numthreads(64, 1, 1)]
void cull_late_meshlets(uint3 g: SV_GroupID, uint i: SV_GroupIndex) {
    FrameData* f = pc.f;
    uint at = (g.x + g.y * 64) * 64 + i;
    Visible v = {};
    uint region = NOWHERE;
    if (at < min(f.cull.late_meshlets, MAX_LATE_MESHLETS)) { v = f.late_small[at]; region = region_of(f, 0, 1, v.instance, v.meshlet); }
    put(f, region, v.instance, v.meshlet);
}

// 64 groups wide, since one dimension holds only 65535.
Groups groups(uint n) { Groups g = { min(n, 64), (n + 63) / 64, 1 }; if (n == 0) g.y = 0; return g; }

[shader("compute")] [numthreads(1, 1, 1)]
void cull_args() {
    CullState* c = pc.f.cull;
    CullArgs* o = pc.f.args;
    uint step = pc.a.x;
    if (step == 0) o.work[0] = groups((min(c.work_count[0], MAX_WORK / 2) * HANDFUL + 63) / 64);
    if (step == 1) for (uint r = 0; r < REGIONS; r++) {
        uint n = min(c.visible[r], region_cap(r));
        c.first[r] = n;
        o.draw[r] = groups(n);
    }
    if (step == 2) {
        o.late = groups((min(c.late_count, MAX_LATE) + 63) / 64);
        o.late_small = groups((min(c.late_meshlets, MAX_LATE_MESHLETS) + 63) / 64);
    }
    if (step == 3) o.work[1] = groups((min(c.work_count[1], MAX_WORK / 2) * HANDFUL + 63) / 64);
    if (step == 5) o.seen = groups(min(c.seen_count, MAX_SEEN));
    // Glass is drawn once, after the light.
    if (step == 4) for (uint r = 0; r < 4; r++) {
        uint n = min(c.visible[r], region_cap(r));
        o.draw[REGIONS + r] = groups(r == 3 ? n : n - c.first[r]);
    }
}
