/* Drives ts_platform.c without a GPU: synthetic SDL events, a virtual gamepad, the audio ring on SDL's dummy driver.
   Built and run by tests/run/P/run.sh. */
#include "ts_internal.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

uint64_t ts_poll(InputEvent *ev, size_t n);
int32_t ts_audio_open(uint32_t, uint32_t, uint32_t), ts_audio_wait(uint32_t);
uint64_t ts_audio_push(const float *, size_t);
void ts_audio_close(void), ts_rumble(uint32_t, float, float, uint32_t);
uint64_t ts_last_error(uint8_t *, size_t);

#define CHECK(c) do { if (!(c)) { printf("FAILED line %d: %s\n", __LINE__, #c); exit(1); } } while (0)

static InputEvent ev[2048];
static uint16_t rumble_low, rumble_high;

static bool SDLCALL on_rumble(void *u, Uint16 low, Uint16 high) {
    (void)u;
    rumble_low = low, rumble_high = high;
    return true;
}

static const InputEvent *find(uint64_t n, uint32_t kind, int32_t code) {
    for (uint64_t i = 0; i < n; i++) if (ev[i].kind == kind && ev[i].code == code) return &ev[i];
    return NULL;
}

int main(void) {
    SDL_SetHint(SDL_HINT_VIDEO_DRIVER, "offscreen");
    SDL_SetHint(SDL_HINT_AUDIO_DRIVER, "dummy");
    SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1"); /* the offscreen window has no focus */
    OpenDesc d = {.width = 320, .height = 200, .flags = OPEN_HIDDEN};
    CHECK(tp_open("test", &d) == 0);
    ts_poll(ev, COUNT(ev));
    SDL_WindowID w = SDL_GetWindowID(tp_window());

    /* keys, repeat, mouse, wheel direction, text */
    uint64_t before = ts_now_ns();
    SDL_Event e = {.key = {.type = SDL_EVENT_KEY_DOWN, .windowID = w, .scancode = SDL_SCANCODE_W, .down = true}};
    SDL_PushEvent(&e);
    e.key.repeat = true;
    SDL_PushEvent(&e);
    SDL_PushEvent(&(SDL_Event){.key = {.type = SDL_EVENT_KEY_UP, .windowID = w, .scancode = SDL_SCANCODE_W}});
    SDL_PushEvent(&(SDL_Event){.motion = {.type = SDL_EVENT_MOUSE_MOTION, .windowID = w, .x = 10, .y = 20, .xrel = 3, .yrel = -4}});
    SDL_PushEvent(&(SDL_Event){.button = {.type = SDL_EVENT_MOUSE_BUTTON_DOWN, .windowID = w, .button = 3, .down = true}});
    SDL_PushEvent(&(SDL_Event){.wheel = {.type = SDL_EVENT_MOUSE_WHEEL, .windowID = w, .y = 2, .direction = SDL_MOUSEWHEEL_FLIPPED}});
    SDL_PushEvent(&(SDL_Event){.text = {.type = SDL_EVENT_TEXT_INPUT, .windowID = w, .text = "à€"}});
    uint64_t n = ts_poll(ev, COUNT(ev)), after = ts_now_ns();
    CHECK(n == 11);
    CHECK(ev[0].kind == TS_EV_KEY && ev[0].code == SDL_SCANCODE_W && ev[0].value == 1 && ev[1].value == 2 && ev[2].value == 0);
    CHECK(find(n, TS_EV_MOUSE_MOVE, 0)->value == 3 && find(n, TS_EV_MOUSE_MOVE, 1)->value == -4 && find(n, TS_EV_MOUSE_MOVE, 3)->value == 20);
    CHECK(find(n, TS_EV_MOUSE_BUTTON, 3)->value == 1 && find(n, TS_EV_WHEEL, 1)->value == -2);
    CHECK(find(n, TS_EV_TEXT, 0xE0) && find(n, TS_EV_TEXT, 0x20AC));
    for (uint64_t i = 0; i < n; i++) CHECK(ev[i].id == ev[0].id + i && ev[i].t_ns + 1000000 > before && ev[i].t_ns < after + 1000000);
    CHECK(tp_last_input() == ev[n - 1].id);

    /* a full queue keeps the order when it is read in small pieces */
    for (int i = 0; i < 100; i++) SDL_PushEvent(&(SDL_Event){.key = {.type = SDL_EVENT_KEY_DOWN, .windowID = w, .scancode = (SDL_Scancode)(4 + i), .down = true}});
    for (int i = 0; i < 100; i += 10) {
        CHECK(ts_poll(ev, 10) == 10);
        for (int k = 0; k < 10; k++) CHECK(ev[k].code == 4 + i + k);
    }

    /* gamepad: plug in, axis, button, rumble, unplug, plug in again */
    SDL_VirtualJoystickDesc v;
    SDL_INIT_INTERFACE(&v);
    v.type = SDL_JOYSTICK_TYPE_GAMEPAD, v.naxes = SDL_GAMEPAD_AXIS_COUNT, v.nbuttons = SDL_GAMEPAD_BUTTON_COUNT, v.Rumble = on_rumble;
    for (int round = 0; round < 2; round++) {
        SDL_JoystickID id = SDL_AttachVirtualJoystick(&v);
        CHECK(id);
        n = ts_poll(ev, COUNT(ev));
        CHECK(find(n, TS_EV_PAD_ADD, SDL_GAMEPAD_TYPE_STANDARD) && find(n, TS_EV_PAD_ADD, SDL_GAMEPAD_TYPE_STANDARD)->device == 0);
        SDL_Joystick *j = SDL_GetJoystickFromID(id);
        SDL_SetJoystickVirtualAxis(j, SDL_GAMEPAD_AXIS_LEFTX, -32768);
        SDL_SetJoystickVirtualAxis(j, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER, 32767);
        SDL_SetJoystickVirtualButton(j, SDL_GAMEPAD_BUTTON_SOUTH, true);
        SDL_UpdateJoysticks();
        n = ts_poll(ev, COUNT(ev));
        CHECK(find(n, TS_EV_PAD_AXIS, SDL_GAMEPAD_AXIS_LEFTX)->value == -1 && find(n, TS_EV_PAD_AXIS, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER)->value == 1);
        CHECK(find(n, TS_EV_PAD_BUTTON, SDL_GAMEPAD_BUTTON_SOUTH)->value == 1);
        ts_rumble(0, 0.5f, 2.0f, 100);
        CHECK(rumble_low == 32767 && rumble_high == 65535);
        SDL_DetachVirtualJoystick(id);
        n = ts_poll(ev, COUNT(ev));
        CHECK(find(n, TS_EV_PAD_REMOVE, 0));
        ts_rumble(0, 1, 1, 10); /* no pad: nothing happens */
    }

    /* audio: the writer is paced by the device, and starving it is counted */
    static float mix[512];
    CHECK(ts_audio_wait(1) < 0);
    CHECK(ts_audio_open(48000, 256, 2) == 0);
    CHECK(ts_audio_open(48000, 256, 2) < 0);
    uint64_t t = ts_now_ns(), missed = 0;
    int blocks = 0;
    while (ts_now_ns() - t < 1000000000)
        if (!ts_audio_wait(100)) missed = ts_audio_push(mix, COUNT(mix)), blocks++;
    CHECK(blocks > 170 && blocks < 200);
    SDL_Delay(100);
    uint64_t starved = ts_audio_push(mix, COUNT(mix));
    CHECK(starved > missed);
    ts_audio_close();
    ts_audio_close();

    ts_fail(-9, "text %d", 7);
    uint8_t text[64];
    CHECK(ts_last_error(text, sizeof text) == 6 && !memcmp(text, "text 7", 6) && ts_last_error(text, 3) == 3);
    tp_close();
    printf("platform: ok, %d audio blocks in 1 s, %llu underruns while fed\n", blocks, (unsigned long long)missed);
    return 0;
}
