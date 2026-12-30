/* SDL window, input, audio ring, log, clock and crash files. Main thread only unless a comment says otherwise. */
#define _GNU_SOURCE
#include "ts_internal.h"
#include <SDL3/SDL_vulkan.h>
#include <fcntl.h>
#include <signal.h>
#include <stdarg.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <sys/syscall.h>
#include <unistd.h>
#endif

/* ---- clock: the same clock Vulkan calibrates against ---- */

uint64_t ts_now_ns(void) {
#ifdef _WIN32
    static LARGE_INTEGER f;
    LARGE_INTEGER c;
    if (!f.QuadPart) QueryPerformanceFrequency(&f);
    QueryPerformanceCounter(&c);
    uint64_t t = (uint64_t)c.QuadPart, hz = (uint64_t)f.QuadPart;
    return t / hz * 1000000000ull + t % hz * 1000000000ull / hz;
#else
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec * 1000000000ull + (uint64_t)t.tv_nsec;
#endif
}

const char *tp_text(char *to, size_t cap, const uint8_t *s, size_t n) {
    if (n >= cap) n = cap - 1;
    if (n) memcpy(to, s, n);
    to[n] = 0;
    return to;
}

/* ---- log ring: any thread writes, the main thread and the crash handler read ---- */

#define LINES 256
#define LINE 512
static char log_line[LINES][LINE];
static atomic_uint log_at;
static uint32_t log_read_at;
static SDL_Mutex *error_lock;
static char error_text[1024];

static void say(const char *fmt, va_list va) {
    char *l = log_line[atomic_fetch_add(&log_at, 1) % LINES];
    int n = snprintf(l, LINE, "%.3f ", (double)ts_now_ns() * 1e-9);
    vsnprintf(l + n, LINE - (size_t)n, fmt, va);
    fprintf(stderr, "native: %s\n", l + n);
}

void ts_say(const char *fmt, ...) {
    va_list va;
    va_start(va, fmt);
    say(fmt, va);
    va_end(va);
}

int32_t ts_fail(int32_t code, const char *fmt, ...) {
    char s[sizeof error_text];
    va_list va;
    va_start(va, fmt);
    vsnprintf(s, sizeof s, fmt, va);
    va_end(va);
    SDL_LockMutex(error_lock);
    memcpy(error_text, s, sizeof s);
    SDL_UnlockMutex(error_lock);
    ts_say("error %d: %s", code, s);
    return code;
}

/* Any thread. Copies text without a NUL and returns the byte count. */
uint64_t ts_last_error(uint8_t *out, size_t n) {
    SDL_LockMutex(error_lock);
    size_t len = strlen(error_text);
    if (len > n) len = n;
    if (len) memcpy(out, error_text, len);
    SDL_UnlockMutex(error_lock);
    return len;
}

/* Lines since the last call, newline separated. */
uint64_t ts_log(uint8_t *out, size_t n) {
    uint32_t end = atomic_load(&log_at);
    if (end - log_read_at > LINES) log_read_at = end - LINES;
    size_t at = 0;
    for (; log_read_at != end; log_read_at++) {
        const char *l = log_line[log_read_at % LINES];
        size_t len = strlen(l);
        if (at + len + 1 > n) break;
        memcpy(out + at, l, len);
        out[at + len] = '\n';
        at += len + 1;
    }
    return at;
}

/* ---- crash files ---- */

#define KEEP_CMDS 4096
#define KEEP_DATA (256u << 10)
static struct {
    uint32_t magic, cmds, bytes, pad;
    uint64_t frame;
} crash_head = {.magic = 0x52435354}; /* "TSCR" */
static GpuCmd crash_cmds[KEEP_CMDS];
static uint8_t crash_data[KEEP_DATA];
static char crash_txt[1024], crash_bin[1024], cache_dir[1024];
static atomic_bool crash_done;
static bool is_open;

void tp_crash_stream(uint64_t frame, const GpuCmd *cmds, size_t n, const uint8_t *data, size_t bytes) {
    if (n > KEEP_CMDS) n = KEEP_CMDS;
    if (bytes > KEEP_DATA) bytes = KEEP_DATA;
    crash_head.frame = frame;
    crash_head.cmds = (uint32_t)n;
    crash_head.bytes = (uint32_t)bytes;
    if (n) memcpy(crash_cmds, cmds, n * sizeof *cmds);
    if (bytes) memcpy(crash_data, data, bytes);
}

/* Signal safe: only raw file calls below. */
#ifdef _WIN32
typedef HANDLE File;
static File file_new(const char *path) {
    wchar_t w[1024];
    if (!MultiByteToWideChar(CP_UTF8, 0, path, -1, w, 1024)) return INVALID_HANDLE_VALUE;
    return CreateFileW(w, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
}
static bool file_ok(File f) { return f != INVALID_HANDLE_VALUE; }
static void file_put(File f, const void *p, size_t n) {
    DWORD done;
    WriteFile(f, p, (DWORD)n, &done, NULL);
}
static void file_end(File f) { CloseHandle(f); }
#else
typedef int File;
static File file_new(const char *path) { return open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644); }
static bool file_ok(File f) { return f >= 0; }
static void file_put(File f, const void *p, size_t n) {
    const char *c = p;
    while (n) {
        ssize_t k = write(f, c, n);
        if (k <= 0) return;
        c += k;
        n -= (size_t)k;
    }
}
static void file_end(File f) { close(f); }
#endif

#ifndef _WIN32
/* The last words on stderr, for the crash file: a trap says what went wrong there and nowhere else, and whoever started the
 * program may have thrown that away. The runtime writes through one of these two. */
static char said[2048];
static _Atomic uint32_t said_at;
ssize_t write(int fd, const void *p, size_t n) {
    if (fd == 2) {
        uint32_t at = atomic_fetch_add(&said_at, (uint32_t)n);
        for (size_t i = 0; i < n; i++) said[(at + i) % sizeof said] = ((const char *)p)[i];
    }
    return syscall(SYS_write, fd, p, n);
}
int dprintf(int fd, const char *form, ...) {
    char s[1024];
    va_list a, b;
    va_start(a, form);
    va_copy(b, a);
    int n = vsnprintf(s, sizeof s, form, a);
    if (n >= (int)sizeof s) n = vdprintf(fd, form, b);
    else if (n > 0) n = (int)write(fd, s, (size_t)n);
    va_end(b);
    va_end(a);
    return n;
}
#endif

void tp_crash_write(const char *why) {
    if (!crash_txt[0] || atomic_exchange(&crash_done, true)) return;
    File f = file_new(crash_txt);
    if (file_ok(f)) {
        file_put(f, why, strlen(why));
        file_put(f, "\n", 1);
#ifndef _WIN32
        uint32_t last = atomic_load(&said_at), from = last > sizeof said ? last - (uint32_t)sizeof said : 0;
        for (uint32_t i = from; i != last; i++) file_put(f, &said[i % sizeof said], 1);
#endif
        uint32_t end = atomic_load(&log_at);
        for (uint32_t i = end > LINES ? end - LINES : 0; i != end; i++) {
            const char *l = log_line[i % LINES];
            file_put(f, l, strnlen(l, LINE));
            file_put(f, "\n", 1);
        }
        file_end(f);
    }
    f = file_new(crash_bin);
    if (file_ok(f)) {
        file_put(f, &crash_head, sizeof crash_head);
        file_put(f, crash_cmds, crash_head.cmds * sizeof *crash_cmds);
        file_put(f, crash_data, crash_head.bytes);
        file_end(f);
    }
}

/* A Blood trap prints its message and calls _exit(101): no signal, no atexit. Taking over the symbol is the only hook. */
void _exit(int code) {
    if (code == 101 && is_open) tp_crash_write("a Blood trap ended the program; the end of stderr:");
#ifdef _WIN32
    TerminateProcess(GetCurrentProcess(), (UINT)code);
#else
    syscall(SYS_exit_group, code);
#endif
    __builtin_unreachable();
}

#ifdef _WIN32
static LONG WINAPI on_exception(EXCEPTION_POINTERS *e) {
    char s[96];
    snprintf(s, sizeof s, "exception %08lx at %p", e->ExceptionRecord->ExceptionCode, e->ExceptionRecord->ExceptionAddress);
    tp_crash_write(s);
    return EXCEPTION_CONTINUE_SEARCH;
}
static void crash_install(void) { SetUnhandledExceptionFilter(on_exception); }
#else
static const int crash_sig[] = {SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGABRT, SIGTRAP};
static struct sigaction crash_old[COUNT(crash_sig)];
static void on_signal(int sig) {
    char s[] = "signal 00";
    s[7] = (char)('0' + sig / 10);
    s[8] = (char)('0' + sig % 10);
    tp_crash_write(s);
    /* Hand over to whoever was there before, usually Blood's own trace printer. */
    for (size_t i = 0; i < COUNT(crash_sig); i++)
        if (crash_sig[i] == sig) sigaction(sig, &crash_old[i], NULL);
    raise(sig);
}
static void crash_install(void) {
    static bool done;
    if (done) return;
    done = true;
    struct sigaction a = {.sa_handler = on_signal, .sa_flags = SA_ONSTACK};
    sigemptyset(&a.sa_mask);
    for (size_t i = 0; i < COUNT(crash_sig); i++) sigaction(crash_sig[i], &a, &crash_old[i]);
}
#endif

/* Before open. Empty strings turn the pipeline cache or the crash files off. */
int32_t ts_paths(const uint8_t *cache_text, size_t cache_len, const uint8_t *crash_text, size_t crash_len) {
    char crash[1000];
    const char *cache = tp_text(cache_dir, sizeof cache_dir, cache_text, cache_len);
    tp_text(crash, sizeof crash, crash_text, crash_len);
    crash_txt[0] = crash_bin[0] = 0;
    if (*cache && !SDL_CreateDirectory(cache)) return ts_fail(ERR, "%s: %s", cache, SDL_GetError());
    if (*crash) {
        if (!SDL_CreateDirectory(crash)) return ts_fail(ERR, "%s: %s", crash, SDL_GetError());
        snprintf(crash_txt, sizeof crash_txt, "%s/crash.txt", crash);
        snprintf(crash_bin, sizeof crash_bin, "%s/stream.bin", crash);
    }
    return ST_OK;
}
const char *tp_cache_dir(void) { return cache_dir; }

/* ---- window ---- */

static SDL_Window *window;
static SDL_SharedObject *vulkan_lib;
static bool sdl_vulkan, resized;

SDL_Window *tp_window(void) { return window; }
bool tp_take_resized(void) {
    bool r = resized;
    resized = false;
    return r;
}

void *tp_vulkan(void) {
    if (sdl_vulkan) return (void *)SDL_Vulkan_GetVkGetInstanceProcAddr();
    return vulkan_lib ? (void *)SDL_LoadFunction(vulkan_lib, "vkGetInstanceProcAddr") : NULL;
}

/* Headless takes the loader directly, so no display and no SDL video driver is involved. */
static bool load_loader(void) {
#ifdef _WIN32
    const char *names[] = {"vulkan-1.dll"};
#else
    const char *names[] = {"libvulkan.so.1", "libvulkan.so"};
#endif
    for (size_t i = 0; i < COUNT(names) && !vulkan_lib; i++) vulkan_lib = SDL_LoadObject(names[i]);
    return vulkan_lib != NULL;
}

int32_t tp_open(const char *title, const OpenDesc *d) {
    if (!error_lock) error_lock = SDL_CreateMutex();
    crash_install();
    atomic_store(&crash_done, false);
    bool headless = d->flags & OPEN_HEADLESS;
    if (!headless || !load_loader()) {
        if (headless) ts_say("no Vulkan loader by name (%s); using a hidden window", SDL_GetError());
        SDL_SetHint(SDL_HINT_APP_ID, "torino");
        SDL_SetHint(SDL_HINT_VIDEO_WAYLAND_SCALE_TO_DISPLAY, "1");
        if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_GAMEPAD)) return ts_fail(ERR, "SDL_Init: %s", SDL_GetError());
        if (!SDL_Vulkan_LoadLibrary(NULL)) return ts_fail(ERR_UNSUPPORTED, "no Vulkan driver found: %s", SDL_GetError());
        sdl_vulkan = true;
        SDL_WindowFlags f = SDL_WINDOW_VULKAN | SDL_WINDOW_HIGH_PIXEL_DENSITY | SDL_WINDOW_RESIZABLE;
        if (headless || d->flags & OPEN_HIDDEN) f |= SDL_WINDOW_HIDDEN;
        if (d->flags & OPEN_FULLSCREEN) f |= SDL_WINDOW_FULLSCREEN;
        window = SDL_CreateWindow(title, (int)d->width, (int)d->height, f);
        if (!window) return ts_fail(ERR, "SDL_CreateWindow: %s", SDL_GetError());
        SDL_SyncWindow(window);
        SDL_StopTextInput(window);
        resized = false;
    }
    is_open = true;
    return ST_OK;
}

void ts_audio_close(void);

static SDL_Gamepad *pads[8];

void tp_close(void) {
    ts_audio_close();
    for (size_t i = 0; i < COUNT(pads); i++) {
        if (pads[i]) SDL_CloseGamepad(pads[i]);
        pads[i] = NULL;
    }
    if (window) SDL_DestroyWindow(window);
    window = NULL;
    if (sdl_vulkan) SDL_Vulkan_UnloadLibrary();
    sdl_vulkan = false;
    if (vulkan_lib) SDL_UnloadObject(vulkan_lib);
    vulkan_lib = NULL;
    SDL_Quit();
    is_open = false;
}

/* bits 0-1: 0 window, 1 borderless full screen. A zero size keeps the current one. */
int32_t ts_window(uint32_t mode, uint32_t w, uint32_t h) {
    if (!window) return ST_OK;
    if (!SDL_SetWindowFullscreen(window, mode & 1)) return ts_fail(ERR, "full screen: %s", SDL_GetError());
    if (!(mode & 1) && w && h) SDL_SetWindowSize(window, (int)w, (int)h);
    SDL_SyncWindow(window);
    resized = true;
    return ST_OK;
}

/* 0 normal, 1 hidden, 2 captured: hidden and reporting relative motion only */
void ts_cursor(uint32_t mode) {
    if (!window) return;
    SDL_SetWindowRelativeMouseMode(window, mode == 2);
    if (mode) SDL_HideCursor();
    else SDL_ShowCursor();
}

/* TEXT events arrive only while this is on. */
void ts_text_input(uint32_t on) {
    if (!window) return;
    if (on) SDL_StartTextInput(window);
    else SDL_StopTextInput(window);
}

void ts_message_box(const uint8_t *title_text, size_t title_len, const uint8_t *body, size_t body_len) {
    char title[256], text[4096];
    tp_text(title, sizeof title, title_text, title_len);
    tp_text(text, sizeof text, body, body_len);
    ts_say("%s: %s", title, text);
    /* Without a window there may be nobody to press the button. */
    if (window && !(SDL_GetWindowFlags(window) & SDL_WINDOW_HIDDEN)) SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, title, text, window);
}

/* A box before a window exists, for "this GPU is not supported". */
void ts_fatal_box(const uint8_t *title_text, size_t title_len, const uint8_t *body, size_t body_len) {
    char title[256], text[4096];
    tp_text(title, sizeof title, title_text, title_len);
    tp_text(text, sizeof text, body, body_len);
    ts_say("%s: %s", title, text);
    SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, title, text, NULL);
}

/* ---- input ---- */

#define EVENTS 1024
static InputEvent queue[EVENTS];
static uint32_t q_in, q_out;
static uint64_t next_id, seen_id;
static int64_t sdl_offset;

uint64_t tp_last_input(void) { return seen_id; }

static void put(uint64_t t, uint32_t kind, uint32_t device, int32_t code, float value) {
    if (q_in - q_out == EVENTS) return; /* the caller has stopped polling */
    queue[q_in++ % EVENTS] = (InputEvent){kind, device, code, value, (uint64_t)((int64_t)t + sdl_offset), ++next_id};
}

static int32_t pad_of(SDL_JoystickID id) {
    for (size_t i = 0; i < COUNT(pads); i++)
        if (pads[i] && SDL_GetGamepadID(pads[i]) == id) return (int32_t)i;
    return -1;
}

static void translate(const SDL_Event *e) {
    uint64_t t = e->common.timestamp;
    int32_t p;
    switch (e->type) {
    case SDL_EVENT_QUIT: put(t, TS_EV_QUIT, 0, 0, 1); break;
    case SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED:
        resized = true;
        put(t, TS_EV_RESIZE, 0, e->window.data1, (float)e->window.data2);
        break;
    case SDL_EVENT_WINDOW_FOCUS_GAINED: put(t, TS_EV_FOCUS, 0, 0, 1); break;
    case SDL_EVENT_WINDOW_FOCUS_LOST: put(t, TS_EV_FOCUS, 0, 0, 0); break;
    case SDL_EVENT_KEY_DOWN: put(t, TS_EV_KEY, 0, (int32_t)e->key.scancode, e->key.repeat ? 2 : 1); break;
    case SDL_EVENT_KEY_UP: put(t, TS_EV_KEY, 0, (int32_t)e->key.scancode, 0); break;
    case SDL_EVENT_MOUSE_MOTION: {
        float d = SDL_GetWindowPixelDensity(window);
        put(t, TS_EV_MOUSE_MOVE, 0, 0, e->motion.xrel);
        put(t, TS_EV_MOUSE_MOVE, 0, 1, e->motion.yrel);
        put(t, TS_EV_MOUSE_MOVE, 0, 2, e->motion.x * d);
        put(t, TS_EV_MOUSE_MOVE, 0, 3, e->motion.y * d);
        break;
    }
    case SDL_EVENT_MOUSE_BUTTON_DOWN:
    case SDL_EVENT_MOUSE_BUTTON_UP: put(t, TS_EV_MOUSE_BUTTON, 0, e->button.button, e->button.down); break;
    case SDL_EVENT_MOUSE_WHEEL: {
        float s = e->wheel.direction == SDL_MOUSEWHEEL_FLIPPED ? -1 : 1;
        if (e->wheel.x != 0) put(t, TS_EV_WHEEL, 0, 0, s * e->wheel.x);
        if (e->wheel.y != 0) put(t, TS_EV_WHEEL, 0, 1, s * e->wheel.y);
        break;
    }
    case SDL_EVENT_TEXT_INPUT:
        for (const char *s = e->text.text; *s;) {
            uint32_t c = SDL_StepUTF8(&s, NULL);
            if (c) put(t, TS_EV_TEXT, 0, (int32_t)c, 1);
        }
        break;
    case SDL_EVENT_GAMEPAD_ADDED:
        if (pad_of(e->gdevice.which) >= 0) break;
        for (size_t i = 0; i < COUNT(pads); i++) {
            if (pads[i]) continue;
            pads[i] = SDL_OpenGamepad(e->gdevice.which);
            if (pads[i]) put(t, TS_EV_PAD_ADD, (uint32_t)i, (int32_t)SDL_GetGamepadType(pads[i]), 1);
            else ts_say("gamepad: %s", SDL_GetError());
            break;
        }
        break;
    case SDL_EVENT_GAMEPAD_REMOVED:
        p = pad_of(e->gdevice.which);
        if (p < 0) break;
        SDL_CloseGamepad(pads[p]);
        pads[p] = NULL;
        put(t, TS_EV_PAD_REMOVE, (uint32_t)p, 0, 0);
        break;
    case SDL_EVENT_GAMEPAD_BUTTON_DOWN:
    case SDL_EVENT_GAMEPAD_BUTTON_UP:
        p = pad_of(e->gbutton.which);
        if (p >= 0) put(t, TS_EV_PAD_BUTTON, (uint32_t)p, e->gbutton.button, e->gbutton.down);
        break;
    case SDL_EVENT_GAMEPAD_AXIS_MOTION:
        p = pad_of(e->gaxis.which);
        if (p >= 0) put(t, TS_EV_PAD_AXIS, (uint32_t)p, e->gaxis.axis, e->gaxis.value < 0 ? (float)e->gaxis.value / 32768.0f : (float)e->gaxis.value / 32767.0f);
        break;
    default: break;
    }
}

uint64_t ts_poll(InputEvent *ev, size_t n) {
    if (window) {
        sdl_offset = (int64_t)ts_now_ns() - (int64_t)SDL_GetTicksNS();
        SDL_Event e;
        /* One SDL event makes at most 32 of ours. */
        while (q_in - q_out + 32 <= EVENTS && SDL_PollEvent(&e)) translate(&e);
    }
    uint64_t k = 0;
    while (k < n && q_out != q_in) ev[k++] = queue[q_out++ % EVENTS];
    if (k) seen_id = ev[k - 1].id;
    return k;
}

void ts_rumble(uint32_t pad, float low, float high, uint32_t ms) {
    if (pad >= COUNT(pads) || !pads[pad]) return;
    SDL_RumbleGamepad(pads[pad], (Uint16)(SDL_clamp(low, 0, 1) * 65535), (Uint16)(SDL_clamp(high, 0, 1) * 65535), ms);
}

/* ---- audio: one Blood job writes, the SDL thread reads ---- */

static SDL_AudioStream *audio;
static SDL_Semaphore *audio_space;
static float *ring;
static uint32_t ring_len, block_len; /* floats; ring_len is a power of two */
static atomic_uint ring_in, ring_out;
static atomic_ullong underruns;
static uint64_t pull_ns, pull_span; /* of the last callback: when, and how long its samples last */
static uint32_t audio_rate, audio_channels;

static void SDLCALL audio_pull(void *user, SDL_AudioStream *s, int need, int total) {
    (void)user, (void)total;
    float tmp[1024];
    uint32_t want = (uint32_t)need / sizeof(float);
    uint32_t in = atomic_load_explicit(&ring_in, memory_order_acquire), out = atomic_load_explicit(&ring_out, memory_order_relaxed);
    /* SDL's PipeWire backend leaves this thread at normal priority. It only copies, so real time is safe. */
    static thread_local bool raised;
    if (!raised) raised = true, SDL_SetCurrentThreadPriority(SDL_THREAD_PRIORITY_TIME_CRITICAL);
    /* A dropout is an empty ring, or a device thread that the system woke too late. */
    uint64_t now = ts_now_ns();
    bool late = pull_ns && now - pull_ns > pull_span * 2 + 2000000;
    pull_ns = now;
    pull_span = (uint64_t)want / audio_channels * 1000000000ull / audio_rate;
    if (in && (late || want > in - out)) atomic_fetch_add_explicit(&underruns, 1, memory_order_relaxed);
    while (want) {
        uint32_t n = want < COUNT(tmp) ? want : COUNT(tmp), have = in - out;
        for (uint32_t i = 0; i < n; i++) tmp[i] = i < have ? ring[(out + i) & (ring_len - 1)] : 0;
        out += have < n ? have : n;
        SDL_PutAudioStreamData(s, tmp, (int)(n * sizeof(float)));
        want -= n;
    }
    atomic_store_explicit(&ring_out, out, memory_order_release);
    SDL_SignalSemaphore(audio_space);
}

/* frames is one mix block. The ring holds four, and the writer waits for room for one. */
int32_t ts_audio_open(uint32_t rate, uint32_t frames, uint32_t channels) {
    if (audio) return ts_fail(ERR_ARG, "audio is already open");
    if (rate < 8000 || rate > 192000 || frames < 32 || frames > 8192 || channels < 1 || channels > 8) return ts_fail(ERR_ARG, "audio_open: bad format");
    if (!SDL_InitSubSystem(SDL_INIT_AUDIO)) return ts_fail(ERR, "audio: %s", SDL_GetError());
    char text[16];
    snprintf(text, sizeof text, "%u", frames);
    SDL_SetHint(SDL_HINT_AUDIO_DEVICE_SAMPLE_FRAMES, text);
    block_len = frames * channels;
    audio_rate = rate;
    audio_channels = channels;
    pull_ns = 0;
    for (ring_len = 1; ring_len < block_len * 4;) ring_len *= 2;
    ring = calloc(ring_len, sizeof *ring);
    SDL_SetHint(SDL_HINT_THREAD_FORCE_REALTIME_TIME_CRITICAL, "1");
    audio_space = SDL_CreateSemaphore(0);
    atomic_store(&ring_in, 0);
    atomic_store(&ring_out, 0);
    atomic_store(&underruns, 0);
    SDL_AudioSpec spec = {SDL_AUDIO_F32, (int)channels, (int)rate};
    audio = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, audio_pull, NULL);
    if (!audio || !SDL_ResumeAudioStreamDevice(audio)) {
        int32_t r = ts_fail(ERR, "audio device: %s", SDL_GetError());
        ts_audio_close();
        return r;
    }
    return ST_OK;
}

/* Blocks its caller until one block fits: 0 room, 1 timed out. The audio job only: its thread gets a high priority for good. */
int32_t ts_audio_wait(uint32_t max_ms) {
    if (!audio) return ts_fail(ERR_ARG, "audio is not open");
    static thread_local bool raised;
    if (!raised) raised = true, SDL_SetCurrentThreadPriority(SDL_THREAD_PRIORITY_HIGH);
    uint64_t end = ts_now_ns() + (uint64_t)max_ms * 1000000;
    for (;;) {
        /* Four blocks of latency would be too much, so the writer keeps three. */
        uint32_t used = atomic_load_explicit(&ring_in, memory_order_relaxed) - atomic_load_explicit(&ring_out, memory_order_acquire);
        if (used + block_len <= block_len * 3) return ST_OK;
        uint64_t now = ts_now_ns();
        if (now >= end || !SDL_WaitSemaphoreTimeout(audio_space, (Sint32)((end - now) / 1000000 + 1))) return ST_SKIP;
    }
}

/* Samples that do not fit are dropped. Returns the underruns since audio_open. */
uint64_t ts_audio_push(const float *xs, size_t n) {
    if (audio) {
        uint32_t in = atomic_load_explicit(&ring_in, memory_order_relaxed);
        uint32_t room = ring_len - (in - atomic_load_explicit(&ring_out, memory_order_acquire));
        if (n > room) n = room;
        for (size_t i = 0; i < n; i++) ring[(in + i) & (ring_len - 1)] = xs[i];
        atomic_store_explicit(&ring_in, in + (uint32_t)n, memory_order_release);
    }
    return atomic_load_explicit(&underruns, memory_order_relaxed);
}

void ts_audio_close(void) {
    if (audio) SDL_DestroyAudioStream(audio); /* joins the callback */
    audio = NULL;
    if (audio_space) SDL_DestroySemaphore(audio_space);
    audio_space = NULL;
    free(ring);
    ring = NULL;
}
