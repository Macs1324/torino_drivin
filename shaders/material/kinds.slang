// What kinds of surface an 8 x 8 tile of the picture shows. The resolve knows some thirty materials, and a program that holds them all
// has 30000 instructions, spills its registers and falls out of the card's instruction cache. So `sort` puts every tile on a list by what is
// in it, and each list gets a program that knows no more than that.
#pragma once
#include "../geom/mesh.slang"

static const uint K_SKY = 1;
static const uint K_THING = 2;    // moves, wears a coat of its own or glows
static const uint K_GROUND = 4;   // paved by its place in the world
static const uint K_WINDOW = 8;
static const uint K_GREEN = 16;   // crowns, woods, lawns
static const uint K_WATER = 32;
static const uint K_RARE = 64;    // wires, and paint and iron that lie on some ground
static const uint K_WALL = 128;   // what stands and is none of these
static const uint K_ALL = 255;

// What each list may hold, the small programs first. The last one takes everything. As many as TILE_LISTS in render/frame.blood.
static const uint LISTS = 8;
static const uint K_PLAIN = K_SKY | K_WALL;
static const uint HOLDS[LISTS] = { K_SKY, K_PLAIN, K_PLAIN | K_GROUND, K_PLAIN | K_WINDOW, K_PLAIN | K_GREEN, K_PLAIN | K_WATER, K_PLAIN | K_GROUND | K_THING, K_ALL };

// `sort` counts tiles here; behind come LISTS times a.z tiles, x | y << 16.
struct Tiles { uint count[LISTS]; };
uint* tiles_of(Tiles* t, uint list) { return (uint*)(t + 1) + list * pc.a.z; }
// Groups stand in rows, since one row holds no more than 65535 and a large picture has more tiles.
static const uint ROW = 64;
// The tile of a group; a.w: the list.
bool tile_at(uint2 group, out uint2 tile) {
    Tiles* t = (Tiles*)pc.pass;
    uint i = group.y * ROW + group.x;
    tile = 0;
    if (i >= min(t.count[pc.a.w], pc.a.z)) return false;
    uint k = tiles_of(t, pc.a.w)[i];
    tile = uint2(k & 0xffff, k >> 16);
    return true;
}

// `vis` as in the visibility picture; which triangle it is does not matter.
uint kinds_of(FrameData* f, uint vis) {
    if (vis >> 6 == 0xffffffff >> 6) return K_SKY;
    Visible v = f.visible[vis >> 6];
    GpuInstance* it = f.instances + v.instance;
    uint model = f.materials[material_of(f, v.instance, f.meshlets + (v.meshlet & MESHLET_MASK))].model, face = model & 255, class_ = model >> 16, k = K_WALL;
    if (v.instance >= f.static_count || face == 1 || face >= 8 && face <= 11 || face != 2 && (model & 2048) != 0) k |= K_THING;
    if ((model & 8192) != 0) k |= K_GROUND;
    if (face == 2) k |= K_WINDOW;
    if (face == 3 || class_ >= 9 && class_ <= 11 || v.instance < f.static_count && (it.flags & INST_SWAY) != 0) k |= K_GREEN;
    if (class_ == 8) k |= K_WATER;
    if (is_wire(f, v.instance) || (model & (32768 | 8192)) == 32768) k |= K_RARE;
    return k;
}
