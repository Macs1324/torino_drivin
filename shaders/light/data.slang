// What the light passes read besides the constants of the frame. render/light/light.blood writes LightData in this order.
#pragma once
#include "../shared/types.slang"

// By instance of the ray scene. Kind 0 is the city's shell, 1 a mesh of the raster scene.
struct RayRec { uint first; uint kind; uint material; uint tint; uint seed; uint flags; uint2 pad; };

// A probe may stand off its grid point to be clear of walls. `key` names the grid cell it was filled for.
struct Probe { float3 shift; uint count; uint key; uint moves; float open; uint seen; };

static const uint PROBE_SIDE = 16, PROBE_LEVELS = 6, PROBES = PROBE_SIDE * PROBE_SIDE * PROBE_SIDE * PROBE_LEVELS;
static const uint PROBE_SLOTS = 1024;
static const uint GRID_SIDE = 64, GRID_ROOM = 32; // a count and 31 lamps
static const float GRID_CELL = 8;
static const uint COVER_SIDE = 512;

struct LightData {
    RayRec* records;
    GpuVertex* shell_vertices;
    uint* shell_indices;
    uint* shell_info;      // material | owner << 8
    uint* prop_indices;
    uint* prop_info;       // material
    uint* grid;            // GRID_SIDE^2 cells around the eye
    Probe* probes;
    float* cover;          // 2 levels of COVER_SIDE^2: height of what a drop from the sky meets first
    uint* floods;          // cells of the city with their lights, then one for all that is beyond, then the lights
    float4* glow;          // light of the street lamps for what is far away, a cell of 4 m each: see render/light/lamps.blood
    uint row_count;
    uint probe_shift;      // round of the update, for the ray pattern
    uint truth_count;      // pictures already in the reference
    uint truth_bounces;
    uint flood_count;      // 0 by day
    uint river_count;      // lamps that the river mirrors, after the others in `lights`
    float3 room_floor;     // middle of the floor of the room the eye is in
    uint room;             // 0 for none, 1 for a room, 2 for one whose front stands in the street
    float3 room_half;      // half its width, its height, half its depth
    uint street_age;       // pictures since the eye came in
    float2 room_turn;      // sine and cosine of its turn about y
};
