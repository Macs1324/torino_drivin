// The street as a room's mirrors and polished floors see it: a small soft picture taken from before the room's front, renewed a few places at a
// time. Whatever drives or walks by is left out, so it stands still, and no single ray has to find the city out there.
#pragma once
#include "probe.slang"

static const uint2 STREET_SIZE = uint2(192, 144);
static const float STREET_LOW = -1.0471976, STREET_HIGH = 1.3089969; // the lowest and the highest look, radians
static const float WALL = 0.35; // between the inside of a front and the street

// The room's own frame: x along the front, y over the floor, z towards the street, 0 in the middle of the room.
float3 room_local(LightData* l, float3 at) { float3 d = at - l.room_floor; return float3(d.x * l.room_turn.y - d.z * l.room_turn.x, d.y, d.x * l.room_turn.x + d.z * l.room_turn.y); }
float3 room_world(LightData* l, float3 d) { return float3(d.x * l.room_turn.y + d.z * l.room_turn.x, d.y, d.z * l.room_turn.y - d.x * l.room_turn.x); }
float3 street_eye(LightData* l) { return float3(0, 1.7, l.room_half.z + WALL + 1.1); }

float3 street_ray(float2 uv) {
    float a = (uv.x - 0.5) * PI, b = lerp(STREET_LOW, STREET_HIGH, uv.y);
    return float3(sin(a) * cos(b), sin(b), cos(a) * cos(b));
}

// Is `at` out in the street before the front?
bool in_street(FrameData* f, float3 at) { return f.light.room == 2 && room_local(f.light, at).z > f.light.room_half.z + WALL + 0.05; }

// What the picture holds, by a few places spread over its middle: the mean of the logarithms, so that a piece of sun or sky does not darken the rest.
float street_mean() {
    float l = 0;
    for (uint i = 0; i < 12; i++) l += log2(max(luma(tex2d[IMG_STREET].SampleLevel(samplers[CLAMP], float2(0.2 + 0.2 * (i & 3), 0.36 + 0.14 * (i >> 2)), 0).rgb), 1e-5));
    return exp2(l / 12);
}

// Out of a room the day is many times too bright. The picture is brought to where its shapes can be told, a little over the room itself, and what is
// still bright in it is pressed together. Its colours are pale, as through a pane.
float3 through_window(float3 c, float mean) {
    c *= min(1, 4.2 / max(mean, 1e-4));
    float l = luma(c);
    return lerp(float3(l), c, 0.8) / (1 + 0.25 * l);
}

// What the picture shows towards `at`, in this frame's exposure.
float3 street_at(FrameData* f, float3 at) {
    LightData* l = f.light;
    float3 d = room_local(l, at) - street_eye(l);
    d = normalize(float3(d.xy, max(d.z, 0.02)));
    float2 uv = float2(atan2(d.x, d.z) / PI + 0.5, saturate((asin(clamp(d.y, -1, 1)) - STREET_LOW) / (STREET_HIGH - STREET_LOW))), px = 0.75 / STREET_SIZE;
    float3 c = 0;
    for (uint i = 0; i < 4; i++) c += tex2d[IMG_STREET].SampleLevel(samplers[CLAMP], uv + px * float2((i & 1) != 0 ? 1 : -1, (i & 2) != 0 ? 1 : -1), 0).rgb * 0.25;
    return through_window(c * f.exposure.now, street_mean() * f.exposure.now);
}
