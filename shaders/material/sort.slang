// Puts the tiles of the picture on lists by what they show: see kinds.slang.
#include "kinds.slang"
//# pipe sort compute=sort

struct Rows { uint x, y, z; };
groupshared uint found;

// pass: the lists, a.xy: the address of their indirect arguments, a.z: room of a list.
[shader("compute")] [numthreads(8, 8, 1)]
void sort(uint3 g: SV_GroupID, uint3 id: SV_DispatchThreadID, uint i: SV_GroupIndex) {
    FrameData* f = pc.f;
    if (i == 0) found = 0;
    GroupMemoryBarrierWithGroupSync();
    if (all(id.xy < f.size)) {
        // Often a whole wave sees one meshlet: then one lane asks for all.
        uint vis = tex_u[IMG_VIS][id.xy], one = WaveReadLaneFirst(vis >> 6), k;
        if (WaveActiveAllTrue(one == vis >> 6)) k = kinds_of(f, one << 6); else k = WaveActiveBitOr(kinds_of(f, vis));
        if (WaveIsFirstLane()) InterlockedOr(found, k);
    }
    GroupMemoryBarrierWithGroupSync();
    if (i != 0 || found == 0) return;
    uint list = 0;
    while (list < LISTS - 1 && (found & ~HOLDS[list]) != 0) list++;
    Tiles* t = (Tiles*)pc.pass;
    Rows* rows = (Rows*)((uint64_t)pc.a.y << 32 | pc.a.x);
    uint at;
    InterlockedAdd(t.count[list], 1, at);
    if (at >= pc.a.z) return;
    tiles_of(t, list)[at] = g.x | g.y << 16;
    if (at % ROW == 0) { InterlockedMax(rows[list].y, at / ROW + 1); rows[list].x = ROW; rows[list].z = 1; }
}
