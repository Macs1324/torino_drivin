// Depth of field for photographs: a disc of light as wide as the lens throws it, before the temporal filter, which takes the grain out.
#include "fx.slang"
//# pipe dof compute=dof

static const uint TAPS = 64;

// Radius of the blur disc in pixels of the render size.
float disc(FrameData* f, float z) { return min(fx_of(f).coc * abs(z - fx_of(f).focus_m) / z, 0.05) * 0.5 * f.size.y; }

// a.x: picture to write.
[shader("compute")] [numthreads(8, 8, 1)]
void dof(uint3 id: SV_DispatchThreadID) {
    FrameData* f = pc.f;
    if (any(id.xy >= f.size)) return;
    Texture2D<float4> lit = tex2d[IMG_LIT], depth = tex2d[IMG_DEPTH];
    int2 last = int2(f.size) - 1;
    float z0 = f.near / max(depth[id.xy].r, 1e-6), c0 = disc(f, z0), turn = ign(id.xy, f.frame) * 2 * PI, most = 0.025 * f.size.y;
    // How far a blurred thing in front of this place may reach.
    float reach = c0;
    for (uint i = 0; i < 16; i++) {
        float r = sqrt((i + 0.5) / 16) * most, a = i * 2.399963 + turn;
        float z = f.near / max(depth[clamp(int2(id.xy) + int2(round(float2(cos(a), sin(a)) * r)), 0, last)].r, 1e-6);
        if (z < z0) reach = max(reach, disc(f, z));
    }
    float3 sum = lit[id.xy].rgb;
    float n = 1;
    if (reach > 0.6) for (uint i = 0; i < TAPS; i++) {
        float r = sqrt((i + 0.5) / TAPS) * reach, a = i * 2.399963 + turn;
        int2 q = clamp(int2(id.xy) + int2(round(float2(cos(a), sin(a)) * r)), 0, last);
        float z = f.near / max(depth[q].r, 1e-6), c = disc(f, z);
        // What stands behind may not spill over what is sharp here.
        if (z > z0) c = min(c, c0 * 1.5);
        sum += lerp(sum / n, min(lit[q].rgb, 400), smoothstep(r - 0.7, r + 0.7, c));
        n++;
    }
    rw2d[pc.a.x][id.xy] = float4(sum / n, lit[id.xy].a);
}
