// The grid of local exposure: 32 x 32 pixels of the output by brightness (Chen, Paris, Durand 2007).
#pragma once
static const uint LOCAL_TILE = 32, LOCAL_BINS = 24;
static const float LOCAL_LOW = -11, LOCAL_SPAN = 20; // log2 of the exposed luminance
uint2 local_size(FrameData* f) { return (f.out_size + LOCAL_TILE - 1) / LOCAL_TILE; }
float local_at(float l) { return (saturate((l - LOCAL_LOW) / LOCAL_SPAN) * (LOCAL_BINS - 1) + 0.5) / LOCAL_BINS; }
