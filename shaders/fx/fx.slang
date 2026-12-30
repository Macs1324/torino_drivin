// R3's own constants, which stand right behind FrameData in the ring. render/fx/fx.blood writes them in this order.
#pragma once
#include "../shared/frame.slang"

// Share of the rain that falls on a place in the world: 0 under arcades, bridges and trees' trunks, 1 in the open.
static const float UNDER_GLASS = 5000;

float open_sky(FrameData* f, float3 at, bool light = false) {
    float2 d = abs(at.xz - f.eye.xz);
    uint level = max(d.x, d.y) < 60 ? 0 : 1;
    if (max(d.x, d.y) > 500) return 1;
    float2 p = at.xz / (level == 0 ? 0.25 : 2.0) - 0.5, low = floor(p), t = p - low;
    float open = 0;
    for (uint k = 0; k < 4; k++) {
        uint2 c = uint2(int2(low) + int2(k & 1, k >> 1)) & (COVER_SIDE - 1);
        float top = f.light.cover[level * COVER_SIDE * COVER_SIDE + c.y * COVER_SIDE + c.x];
        if (light && top > UNDER_GLASS * 0.5) top = -UNDER_GLASS;
        // For light the limit is soft: close under a slope the squares of the map would draw their stairs on the wall.
        float up = top - at.y, clear = light && level == 0 ? saturate((0.5 - up) / 0.4) : up < 0.6 ? 1 : 0;
        open += clear * ((k & 1) != 0 ? t.x : 1 - t.x) * ((k >> 1) != 0 ? t.y : 1 - t.y);
    }
    return open;
}

static const uint FX_CLOUD = 100;       // 100 to 102: finished or growing pictures of the cloud dome
static const uint FX_NOISE = 103;
static const uint FX_CLOUD_SHADOW = 104;
static const uint FX_SPECKS = 113;      // plain dice, for `blobs`
static const uint FX_FOG = 105;         // 105 and 106 take turns
static const uint FX_FOG_SUM = 107;
static const uint FX_BLUR = 108;
static const uint FX_TILES = 109, FX_WIDE = 115;
static const uint FX_LENS = 110;
static const uint FX_LOCAL = 111;       // and 112

// Alpha of the filtered picture: how many samples a place has had, 1 to 32, between two whole numbers how much of its sun something that
// moves is hiding, and half of the range up whether what it shows moves by itself.
float keep_age(float age, float shade, bool moves) { return (floor(age + 0.5) + 0.9 * saturate(shade)) / 80 + (moves ? 0.5 : 0); }
bool moves_of(float a) { return a > 0.49; }
float age_of(float a) { return floor((moves_of(a) ? a - 0.5 : a) * 80 + 0.02); }
float shade_of(float a) { return saturate(((moves_of(a) ? a - 0.5 : a) * 80 - age_of(a)) / 0.9); }

struct Weight { uint joints, weights; };
struct DentRec { float3 pos; float radius; float3 dir; float depth; };
struct TrailRec { float3 pos; float strength; float3 side; uint trail; };
struct Spawn { float3 pos; uint kind; float3 vel; float size; uint first; uint count; };
struct Particle { float3 pos; float age; float3 vel; float life; float size; uint kind; uint seed; float spin; };
struct Hill { float height; uint normal; };

struct Fx {
    float* bones;                 // 3 rows of 4 a matrix
    Weight* weights;
    DentRec* dents;
    TrailRec* trails;
    Spawn* spawns;
    Particle* particles;
    Hill* hills;
    float* rings;                 // radii of the horizon's rings
    float2 wind;                  // m/s, x and z
    float rain;
    float fog;
    float3 cloud_at;              // how far the clouds have drifted, m
    float cloud_mix;
    uint cloud_a, cloud_b;        // the two pictures shown
    uint cloud_new;               // the one that grows
    uint cloud_row;               // its next row
    float cover;
    float storm;
    float season;                 // 0 summer, 1 late autumn
    float snow_line;              // m above the world's origin
    float shutter;
    uint spawn_count;
    uint trail_count;
    uint particle_first;
    float haze_km;
    float temperature;
    float prev_seconds;
    uint wire;                    // mesh of a metre of wire, all ones when there is none
    float3 cloud_step;            // drift between the last finished picture and the growing one, m
    uint cloud_turn;              // number of the growing picture
    uint2 prev_size;              // of the render targets one picture ago
    uint win_walls, win_cards, win_glow; // what stands behind windows (docs/formats-tex.md), 0 = none
    float hour;                   // of the day, 0 to 24
    uint levels;                  // quality 0 to 3, four bits each: bounce light, mirrors, shadows, clouds
    float lens;                   // glow, 0 to 1
    float sharp;
    float wet_lens;               // rain on the glass before the eye
    float focus_m;
    float coc;                    // blur disc of what is infinitely far, share of the picture's height; 0 = all sharp
    uint grade;
    float grade_share;
    float since;                  // pictures since the time of day or the weather last jumped
    uint wear, street;            // masks of wear and the map of the streets, see tools/tex/faces.py; 0 = none
    float dusk;                   // 0 by day, 1 when every lamp burns: by how dark it is, not by the clock
    uint fall;                    // where leaves fall, on the map of the streets; 0 = none
};

// How Slang pads FrameData, then the ring's alignment.
Fx* fx_of(FrameData* f) { return (Fx*)((uint64_t)f + (sizeof(FrameData) + 255) / 256 * 256); }
// Quality 0 to 3 of part k: 0 bounce light, 1 mirrors, 2 shadows, 3 clouds.
uint level_of(FrameData* f, uint k) { return fx_of(f).levels >> (k * 4) & 15; }
