// Lacquer, glass, wheels and lamps of vehicles.
#pragma once
#include "common.slang"

// `GpuInstance.flags` of vehicles, as in actors/scene.blood.
static const uint CAR_LEFT = 0x1000, CAR_RIGHT = 0x2000, CAR_BRAKE = 0x8000, CAR_HIGH = 0x20000;

// Width of a pixel at a moving thing, in metres of its model.
float3 ddx_local(FrameData* f, GpuInstance* it, float3 local) {
    float3 at = float3(it.transform[3], it.transform[7], it.transform[11]) + local - f.eye;
    return length(at) * 2 / (f.focal_y * f.size.y);
}

// Base colour with aluminium flakes under clear lacquer. White, red and yellow paints have less metal in them or none.
void paint(FrameData* f, inout Surface r, GpuInstance* it, float3 local, float hurt, float3 t, float3 b, float nv) {
    r.coat = 1;
    float bright = luma(r.base), most = max(r.base.r, max(r.base.g, r.base.b)), least = min(r.base.r, min(r.base.g, r.base.b));
    float vivid = saturate((most - least) / max(most, 1e-3));
    float metal = 0.75 * smoothstep(0.62, 0.40, bright) * lerp(1, 0.55, vivid * smoothstep(0.05, 0.2, bright));
    r.metal = max(r.metal, metal);
    r.rough = lerp(0.5, 0.33, metal);
    // Pigment under lacquer is deep: colours lose their milk, and flakes show dark when seen from the side.
    float grey = luma(r.base);
    r.base = max(lerp(grey, r.base, 1.12), 0.002);
    r.base = pow(r.base, 1.12) * lerp(1, lerp(0.62, 1.32, nv * nv), metal);
    float near = ddx_local(f, it, local).x;
    float show = saturate(1.6 - near / 0.0016) * metal;
    // Their tilt shows in how bright they are: the lacquer over them is smooth, and there is one normal for both.
    if (show > 0) {
        int3 c = int3(floor(local / 0.0011));
        uint h = hash(uint(c.x) * 7919 ^ hash(uint(c.y) * 104729 ^ hash(uint(c.z))));
        float2 tilt = float2(h & 1023, h >> 10 & 1023) / 1023 - 0.5;
        r.normal = normalize(r.normal + (t * tilt.x + b * tilt.y) * 0.012 * show);
        r.base *= 1 + (float(h >> 20 & 255) / 255 - 0.5) * 0.5 * show;
    }
    // Sprayed lacquer dries with the skin of an orange: slopes of a few thousandths. More would tear the edges of all that it mirrors.
    float peel = saturate(1.5 - near / 0.004);
    if (peel > 0) {
        float2 q = float2(local.z + local.x * 0.37, local.y + local.x * 0.61) / 0.012;
        float h = blobs(q);
        r.normal = normalize(r.normal + (t * (blobs(q + float2(0.3, 0)) - h) + b * (blobs(q + float2(0, 0.3)) - h)) * 0.006 * peel);
    }
    // Where metal folded, the lacquer broke and primer shows.
    if (hurt > 0.05) {
        float2 q = local.xz * 9 + local.y * 7;
        float torn = smoothstep(0.80, 0.86, blobs(q * float2(1, 7)) * 0.45 + blobs(q * float2(9, 4)) * 0.3 + hurt * 0.38);
        r.base = lerp(r.base, float3(0.09, 0.088, 0.085), torn);
        r.coat *= 1 - torn * 0.9;
        r.metal *= 1 - torn * 0.6;
        r.rough = lerp(r.rough, 0.6, torn);
    }
}
// How much of the rain the wipers of the player's car leave on the glass at a place: little behind the blade, more the longer it is
// ago. The numbers are those of game/fittings.blood; the tint of the glass holds how far the sweep is and how long they have run.
float wiped(GpuInstance* it, float3 local) {
    if ((it.flags & 0x80000) == 0 || (it.tint >> 16 & 255) != 1 || local.z > -0.2) return 1;
    float3 q = local - float3(0, 0.889, -0.828);
    float up = dot(q, float3(0, 0.611, 0.792)), sweep = (it.tint & 1023) / 1023.0, clean = (it.tint >> 10 & 63) / 63.0, left = 1;
    for (uint k = 0; k < 2; k++) {
        float2 o = float2(q.x - (k == 0 ? -0.527 : 0.101), up);
        float r = length(o), share = (atan2(o.y, o.x) - 0.05) / 1.38;
        if (r < 0.057 || r > 0.523 || share < 0 || share > 1) continue;
        // The blade passes every place twice, on its way up and on its way down.
        float pass = acos(clamp(1 - 2 * share, -1, 1)) / 6.2832;
        left = min(left, lerp(0.04, 0.55, min(frac(sweep - pass), frac(sweep + pass))));
    }
    return lerp(1, left, clean);
}

// Beads of rain on lacquer and glass: the slope of small lenses, in the plane given by t and b.
float3 beads(FrameData* f, float3 local, float3 n, float3 t, float3 b, float texel, float left = 1) {
    float much = saturate(max(fx_of(f).rain * 1.4, f.wet - 0.5)) * left;
    if (much <= 0 || texel > 0.006) return 0;
    float2 slope = 0, p = float2(local.x + local.y * 0.31, local.z + local.y * 0.77);
    for (uint layer = 0; layer < 2; layer++) {
        float side = layer == 0 ? 0.021 : 0.0093;
        float2 q = p / side, c = floor(q);
        uint h = hash(uint(int(c.x)) * 7919 ^ hash(uint(int(c.y)) + layer * 977));
        if ((h & 255) / 255.0 > much * 0.6) continue;
        float2 o = q - c - 0.5 - (float2(h >> 8 & 255, h >> 16 & 255) / 255 - 0.5) * 0.4;
        float r = length(o) / (0.14 + 0.2 * (h >> 24) / 255.0);
        // A drop of few pixels shows as a dark grain, not as a lens: it goes flat before that.
        if (r < 1) slope += o * 4.5 * smoothstep(1, 0.7, r) * saturate(side * 0.11 / texel - 0.4);
    }
    return (t * slope.x + b * slope.y) * saturate(2 - texel / 0.003);
}

// Road dirt climbs from the sills and the tail; bits 20 to 23 of the flags say how much.
void dirt(FrameData* f, inout Surface r, GpuInstance* it, float3 local) {
    float much = (it.flags >> 20 & 15) / 15.0;
    if (much <= 0 || (it.flags & 0x40000) != 0) return;
    float2 q = local.zx + local.y;
    float low = saturate(1.15 - local.y * 1.15), veil = low * low * 0.8 + 0.25;
    float spots = blobs(q * 7) * 0.62 + blobs(q * 23) * 0.38;
    float k = saturate(much * veil * (0.35 + 1.5 * spots)) * (1 - 0.5 * f.wet);
    r.base = lerp(r.base, float3(0.13, 0.112, 0.09), k * 0.85);
    r.rough = lerp(r.rough, 0.85, k);
    r.metal *= 1 - k;
    // The film dulls the lacquer but never as far as the limit under which nothing is mirrored: its patches would have hard edges.
    r.coat *= 1 - 0.3 * k;
}

// Tyres, rims and brakes: a wheel's mesh turns about its own x axis. Plastic, trim and cabin get a grain.
void parts(FrameData* f, inout Surface r, GpuInstance* it, float3 local, float3 n, float3 t, float3 b) {
    GpuMesh* mesh = f.meshes + it.mesh;
    float size = mesh.scale * 32767, near = ddx_local(f, it, local).x;
    if (size > 0.24 && size < 0.52) {
        float3 mid = float3(mesh.origin[0], mesh.origin[1], mesh.origin[2]);
        float3 q = local - mid;
        float far = length(q.yz), turn = atan2(q.z, q.y), grey = luma(r.base);
        // The rubber of a picture is paler beside the rim.
        bool tyre = r.metal < 0.5 && (grey < 0.035 && far > size * 0.55 || grey < 0.10 && far > size * 0.60);
        if (tyre) {
            // Ribs on the wall, a band of letters worn grey, dust where it rolls.
            float side = saturate(1.6 - near / 0.004), x = far / size;
            float rib = sin(far * 900) * 0.5 + 0.5, blocks = step(0.35, frac(turn * 11)) * step(0.80, x) ;
            r.base = float3(0.018, 0.0175, 0.017) * (0.8 + 0.4 * rib * side);
            float dust = saturate(0.25 + 0.9 * smoothstep(0.80, 0.98, x) + 0.3 * blobs(float2(turn * 3, far * 40)));
            r.base = lerp(r.base, float3(0.075, 0.068, 0.058), dust * 0.38);
            r.normal = normalize(r.normal + t * cos(far * 900) * 0.10 * side);
            r.occlusion *= lerp(1, 0.6, blocks * step(0.93, x) * side);
            r.rough = 0.82 - 0.12 * rib * side;
            return;
        }
        if (grey > 0.02) {
            // Brake dust sits in the middle and in the corners; the lathe left fine rings on bare metal.
            float soot = saturate(0.30 + 0.45 * blobs(q.yz * 23) - 0.5 * smoothstep(size * 0.45, size * 0.7, far));
            r.base = lerp(r.base * 0.86, float3(0.060, 0.050, 0.042), soot * 0.55);
            r.rough = lerp(r.rough, 0.7, soot * 0.6);
            r.coat = max(r.coat, r.metal < 0.5 ? 0.5 * (1 - soot) * smoothstep(0.08, 0.25, grey) : 0);
            r.normal = normalize(r.normal + normalize(cross(n, float3(0.01, 1, 0.02))) * sin(far * 2600) * 0.05 * r.metal * saturate(1.5 - near / 0.0015));
        }
        return;
    }
    if (r.metal < 0.5 && r.rough > 0.3 && luma(r.base) < 0.12) {
        float g = saturate(1.4 - near / 0.0025);
        float2 q = float2(local.z + local.x, local.y - local.x * 0.7) / 0.0032;
        float h = blobs(q);
        r.normal = normalize(r.normal + (t * (blobs(q + float2(0.5, 0)) - h) + b * (blobs(q + float2(0, 0.5)) - h)) * 0.25 * g);
    }
}

// A lamp unit has a clear cover over bowls of silver, which the eye sees at their depth.
void lens(FrameData* f, inout Surface r, GpuInstance* it, float3 local, float3 t, float3 b, float3 to_eye) {
    float near = ddx_local(f, it, local).x, show = saturate(1.7 - near / 0.008);
    float3 v = normalize(float3(dot(to_eye, t), dot(to_eye, b), max(dot(to_eye, r.normal), 0.25)));
    float2 q = float2(local.x, local.y) - v.xy / v.z * 0.022 * float2(1, 1);
    float2 c = frac(q / 0.024) - 0.5;
    r.coat = 1;
    r.metal = max(r.metal, 0.55);
    r.rough = 0.22;
    r.base = saturate(r.base * lerp(1, 0.55 + 1.6 * dot(c, c) * 2 + 0.35 * step(0.42, max(abs(c.x), abs(c.y))), show * 0.8) * 1.25);
    r.normal = normalize(r.normal - (t * c.x + b * c.y) * 0.9 * show);
    // Lit, each facet of the bowl shows the filament once, with the seams dark between them.
    if (r.emission > 0) r.emission *= lerp(1, 0.02 + 2.8 * exp(-dot(c, c) * 26), show);
}
