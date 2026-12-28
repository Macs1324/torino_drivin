/* Shared by ts_platform.c and ts_gpu.c. The Blood side sees only the ts_* functions listed in native.blood. */
#pragma once
#include "ts_types.h"
#include <SDL3/SDL.h>

#define COUNT(a) (sizeof(a) / sizeof((a)[0]))

/* OpenDesc.flags, mirrored in native.blood */
enum { OPEN_HEADLESS = 1, OPEN_VALIDATE = 2, OPEN_NO_ASYNC = 4, OPEN_HIDDEN = 8, OPEN_FULLSCREEN = 16, OPEN_NO_VSYNC = 32, OPEN_SYNC_VALIDATE = 64 };
/* Return codes, mirrored in native.blood */
enum { ST_OK = 0, ST_SKIP = 1, ST_RESIZED = 2, ST_LOST = 3, ERR = -1, ERR_ARG = -2, ERR_UNSUPPORTED = -3, ERR_MEMORY = -4, ERR_STREAM = -5, ERR_IN_USE = -6 };

/* platform */
int32_t ts_fail(int32_t code, const char *fmt, ...) __attribute__((format(printf, 2, 3)));
void ts_say(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
uint64_t ts_now_ns(void);
int32_t tp_open(const char *title, const OpenDesc *d);
void tp_close(void);
SDL_Window *tp_window(void);
void *tp_vulkan(void); /* vkGetInstanceProcAddr */
const char *tp_cache_dir(void);
uint64_t tp_last_input(void);
bool tp_take_resized(void);
/* Remembers the stream so a crash can write it out. */
void tp_crash_stream(uint64_t frame, const GpuCmd *cmds, size_t n, const uint8_t *data, size_t bytes);
void tp_crash_write(const char *why);
/* Blood text is a pointer and a length. This makes a C string of it, cut to fit. */
const char *tp_text(char *to, size_t cap, const uint8_t *s, size_t n);
