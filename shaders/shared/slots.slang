// Image slots and constants that both languages know. tools/shaders_pack.py compares this file with render/slots.blood.
#pragma once

// An image's slot is also its element in the descriptor arrays. 1 to 4 belong to the front end.
static const uint IMG_VIS = 10;
static const uint IMG_DEPTH = 11;
static const uint IMG_GB0 = 12;
static const uint IMG_GB1 = 13;
static const uint IMG_GB2 = 14;
static const uint IMG_MOTION = 15;
static const uint IMG_LIT = 16;
static const uint IMG_HISTORY = 17;
static const uint IMG_FINAL = 19;
static const uint IMG_SHADOW = 20;
static const uint IMG_TRANSMIT = 21;
static const uint IMG_MULTI = 22;
static const uint IMG_SKYVIEW = 23;
static const uint IMG_AERIAL = 24;
static const uint IMG_TONE = 25;
static const uint IMG_AO = 26;
static const uint IMG_AO_RAW = 27;
static const uint IMG_NEAR = 28;
static const uint IMG_PROBE_LIGHT = 30;
static const uint IMG_PROBE_DEPTH = 31;
static const uint IMG_GI_RAW = 32;
static const uint IMG_GI_RAW2 = 33;
static const uint IMG_GI_A = 34;
static const uint IMG_GI_A2 = 35;
static const uint IMG_GI_B = 36;
static const uint IMG_GI_B2 = 37;
static const uint IMG_GI_OLD = 38;
static const uint IMG_GI_OLD2 = 39;
static const uint IMG_MIRROR_RAW = 46;
static const uint IMG_MIRROR_AT = 47;
static const uint IMG_MIRROR = 70;
static const uint IMG_MIRROR_OLD = 71;
static const uint IMG_KEEP = 72;
static const uint IMG_KEEP_OLD = 73;
static const uint IMG_TRUTH = 74;
static const uint IMG_MIRROR_OUT = 75;
static const uint IMG_STREET = 76;
static const uint IMG_SKYSPEC = 40;
static const uint IMG_BLOOM = 50;
static const uint IMG_PYRAMID = 60;
static const uint TEX_FIRST = 512;

// `debug_view`.
static const uint DBG_FINAL = 0;
static const uint DBG_DEPTH = 1;
static const uint DBG_NORMAL = 2;
static const uint DBG_ALBEDO = 3;
static const uint DBG_ROUGH = 4;
static const uint DBG_METAL = 5;
static const uint DBG_AO = 6;
static const uint DBG_MOTION = 7;
static const uint DBG_MESHLET = 8;
static const uint DBG_INSTANCE = 9;
static const uint DBG_LOD = 10;
static const uint DBG_LATE = 11;
static const uint DBG_CASCADE = 12;
static const uint DBG_SHADOW = 13;
static const uint DBG_SKY = 14;
static const uint DBG_LIT = 15;
static const uint DBG_PYRAMID = 16;
static const uint DBG_AERIAL = 17;
static const uint DBG_EXPOSURE = 18;
static const uint DBG_BLOOM = 19;
static const uint DBG_EMISSION = 20;
static const uint DBG_GI = 21;
static const uint DBG_MIRROR = 22;
static const uint DBG_LAMPS = 23;
static const uint DBG_WET = 24;
static const uint DBG_TRUTH = 25;
static const uint DBG_CLOUDS = 26;

static const uint FLAG_PYRAMID = 1;
static const uint FLAG_HISTORY = 2;
static const uint FLAG_NO_CULL = 4;
static const uint FLAG_FURNACE = 8;
static const uint FLAG_NO_AO = 16;
static const uint FLAG_TRUTH = 32;
// The two tests that FLAG_NO_CULL turns off, one by one.
static const uint FLAG_NO_CONE = 64;
static const uint FLAG_NO_HIDE = 128;
static const uint FLAG_HOLD_SIZE = 256; // no dynamic resolution
static const uint FLAG_SHAKE_SIZE = 512; // a new picture size every third frame
